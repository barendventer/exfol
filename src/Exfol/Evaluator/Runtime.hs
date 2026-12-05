{-# LANGUAGE GADTs #-}

-- | Single owner of logical allocation, nominal effects, and final
-- checkpoints. Internal state has named fields; other layers use operations that
-- preserve every unrelated component. No operation executes recursive definitions.
module Exfol.Evaluator.Runtime
  ( Evaluation, runEvaluation, withEvaluationState
  , rememberCheckpoint, allocateVariables, scopedVariables, constraintFailure
  , instantiateOutput, tryInstantiateOutput, failure, checkpoints
  , beginDeclaration, expressionRoot, restoreTag, freshValue, freshImportedValue, recordElimination, diagnostics ) where

import Exfol.Evaluator.Types
import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.Except as Except
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.UUID.Types as UUID
import qualified Exfol.Constraint as Constraint
import qualified Exfol.Core as Core
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Syntax as Syntax

-- | One allocation/effect/checkpoint session. All updates pass through this
-- module, so expression and binding layers cannot reset another component.
data EvaluationState where
  EvaluationState ::
    { issuedTags :: Set.Set UUID.UUID
    , ownedTags :: Set.Set UUID.UUID
    , variableSupply :: Constraint.Supply
    , resolvedEffects :: Map.Map [Int] Value
    , variableScopes :: Map.Map [Int] [Int]
    , eliminatedBranches :: [BranchDiagnostic]
    , savedCheckpoints :: [Checkpoint]
    } -> EvaluationState

type Evaluation m = State.StateT EvaluationState (Except.ExceptT EvaluationError m)

-- | Seed a session and return its allocation state; effect caches/checkpoints
-- are local implementation state and cannot leak into a subsequent query.
runEvaluation :: Monad m => (Set.Set UUID.UUID, Constraint.Supply, Set.Set UUID.UUID) -> Evaluation m a
              -> m (Either EvaluationError (a, (Set.Set UUID.UUID, Constraint.Supply, Set.Set UUID.UUID)))
runEvaluation (issued,supply,owned) action = fmap (fmap discardLocalState)
  (Except.runExceptT (State.runStateT action (EvaluationState issued owned supply Map.empty Map.empty [] [])))
  where
    discardLocalState (value, next) = (value, (issuedTags next, variableSupply next, ownedTags next))

withEvaluationState :: (Set.Set UUID.UUID, Constraint.Supply, Set.Set UUID.UUID) -> Environment -> Environment
withEvaluationState (issued, nextVariable, owned) (Environment bindings declared _ _ contexts _) = Environment bindings declared issued nextVariable contexts owned

rememberCheckpoint :: Monad m => Checkpoint -> Evaluation m ()
rememberCheckpoint checkpoint = State.modify $ \state ->
  state { savedCheckpoints = checkpoint : savedCheckpoints state }

-- | Source-order checkpoints, saved without executing any source again.
checkpoints :: Monad m => Evaluation m [Checkpoint]
checkpoints = reverse . savedCheckpoints <$> State.get

-- | Clear only the per-declaration occurrence cache; preserve IDs and checks.
beginDeclaration :: Monad m => Evaluation m ()
beginDeclaration = State.modify (\state -> state { resolvedEffects = Map.empty, variableScopes = Map.empty })

-- | Reserve a disjoint root path for each expression operand that has allocated
-- effects. All alternative contexts of the same expression reuse its root.
expressionRoot :: Monad m => Evaluation m [Int]
expressionRoot = do
  state <- State.get
  let paths = Map.keys (resolvedEffects state) ++ Map.keys (variableScopes state)
  pure [1 + maximum (-1 : [n | n:_ <- paths])]

-- | Allocate logical IDs without changing the effect cache or saved checks.
allocateVariables :: Monad m => Int -> Evaluation m [Int]
allocateVariables count = do
  state <- State.get
  let (ids,updated) = Constraint.allocate count (variableSupply state)
  State.put state { variableSupply = updated }
  pure ids

-- | A nested lexical expression allocates its parameter scope once per source
-- occurrence, even when several ambient alternatives visit that expression.
-- The cache is declaration/query-local and uses structural paths, never spans.
scopedVariables :: Monad m => [Int] -> Int -> Evaluation m [Int]
scopedVariables path count = do
  state <- State.get
  case Map.lookup path (variableScopes state) of
    Just ids | length ids == count -> pure ids
             | otherwise -> constraintFailure "Inconsistent lexical scope allocation"
    Nothing -> do
      ids <- allocateVariables count
      State.modify (\current -> current { variableScopes = Map.insert path ids (variableScopes current) })
      pure ids

constraintFailure :: Monad m => String -> Evaluation m a
constraintFailure message = Trans.lift (Except.throwE (EvaluationError
  (Syntax.Span "<constraints>" (Syntax.Position 1 1) (Syntax.Position 1 1)) message))

-- Preserve caller variables embedded in atoms; freshen only remaining local
-- output parameters. Repeated occurrences of either kind retain their identity.
instantiateOutput :: Monad m => Pattern.Term Value -> Evaluation m Value
instantiateOutput term = do
  (_,result) <- tryInstantiateOutput term
  case result of
    Right value -> pure value
    Left (Guards.RefutedConstruction reason) -> constraintFailure reason
    Left (Guards.InvalidConstruction reason) -> constraintFailure reason
    Left (Guards.IncompleteConstruction reason) -> constraintFailure reason

-- | Allocate output locals once, then specialize finite construction templates.
-- Incompleteness is a residual obligation, not failure or a guessed result.
tryInstantiateOutput :: Monad m => Pattern.Term Value -> Evaluation m (Pattern.Term Value, Either Guards.MaterializationFailure Value)
tryInstantiateOutput term = do
  let ids = Pattern.variableIds term
  allocated <- allocateVariables (length ids)
  let replacements = Map.fromList (zip ids (map Logical allocated))
  let specialized = Pattern.substitute (Map.map Values.groundTerm replacements) term
  pure (specialized,Guards.materialize Map.empty specialized)


failure :: Monad m => Syntax.Located a -> String -> Evaluation m b
failure node = Trans.lift . Except.throwE . EvaluationError (Syntax.location node)

-- | Restoring a tag does not allocate it. Remember the identity so a faulty
-- injected generator cannot subsequently claim it as fresh in this session.
restoreTag :: Monad m => Syntax.Located a -> String -> Evaluation m Value
restoreTag node text = case UUID.fromString text of
  Nothing -> failure node "Invalid tag identity: expected a UUID"
  Just uuid -> do
    State.modify (\state -> state { issuedTags = Set.insert uuid (issuedTags state) })
    pure (Tag (Core.TagId uuid))

-- | A source occurrence allocates once per declaration/query even when it is
-- evaluated in several module alternatives. Paths are structural, not diagnostic
-- spans. Provider errors/collisions fail without retry or rollback of its state.
freshValue :: Monad m => Fresh.Source m -> [Int] -> Syntax.Located a -> Evaluation m Value
freshValue = allocateTag True

-- | Generative-import identities belong to the imported instance, not to the
-- importing module's own declarations. Later generation of the importer must
-- preserve these dependency-owned identities.
freshImportedValue :: Monad m => Fresh.Source m -> [Int] -> Syntax.Located a -> Evaluation m Value
freshImportedValue = allocateTag False

allocateTag :: Monad m => Bool -> Fresh.Source m -> [Int] -> Syntax.Located a -> Evaluation m Value
allocateTag owned source path node = do
  state <- State.get
  case Map.lookup path (resolvedEffects state) of
    Just value -> pure value
    Nothing -> do
      candidate <- Trans.lift (Trans.lift source)
      case candidate of
        Left problem -> failure node ("Fresh allocation failed: " ++ problem)
        Right uuid
          | Set.member uuid (issuedTags state) ->
              failure node "Fresh allocation failed: UUID source returned a previously allocated identity"
          | otherwise -> do
              let value = Tag (Core.TagId uuid)
              State.put state
                { issuedTags = Set.insert uuid (issuedTags state)
                , ownedTags = if owned then Set.insert uuid (ownedTags state) else ownedTags state
                , resolvedEffects = Map.insert path value (resolvedEffects state)
                }
              pure value

-- | Nonsemantic audit records. Neither solving nor allocation reads this field.
recordElimination :: Monad m => ComputationView -> String -> Evaluation m ()
recordElimination work reason = State.modify $ \state -> state
  { eliminatedBranches = EliminatedBranch work reason : eliminatedBranches state }

diagnostics :: Monad m => Evaluation m [BranchDiagnostic]
diagnostics = reverse . eliminatedBranches <$> State.get

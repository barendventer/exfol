{-# LANGUAGE GADTs #-}

-- | Eager evaluation of finite/cofinite tables and first-order symbolic rules.
-- Structural unification is supported; residual exclusions remain unsupported.
-- All recursion descends through finite source/data or folds finite tables;
-- names resolve to already evaluated values, never recursive definition thunks.
module Exfol.Evaluator
  ( Value, ValueView (..), TermView (..), inspectValue, Environment, EvaluationError (..)
  , evaluateProgram, evaluateProgramWith, evaluateExpression, evaluateExpressionWith
  , evaluateExpressionOutcome, evaluateExpressionOutcomeWith
  , EvaluationOutcome, OutcomeView (..), OutcomeExistence (..), inspectOutcome, outcomeExistence
  , Residual, ResidualView (..), ResidualContextView (..), ComputationView (..), StopDiagnostic (..)
  , inspectResidual, residualEnvironment, stripOutcomeDiagnostics, renderOutcome
  , equalResidualRepresentations, equalOutcomeRepresentations
  , equalRepresentations, equalResultSets
  , EqualityResult (..), EqualityPolicy (..), applyEqualityPolicy
  , compareValues, compareResults
  , lookupName, renderValue, renderError
  ) where

import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.Except as Except
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.Functor.Identity as Identity
import qualified Data.UUID.Types as UUID
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Core as Core
import qualified Exfol.Constraint as Constraint
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Exfol.Syntax as Syntax
import qualified Exfol.Pattern as Pattern
import qualified Data.Maybe as Maybe
import qualified Data.List.NonEmpty as NonEmpty

-- | Values of the supported evaluator fragment. Constructors are private.
-- Eq/Ord compare representations for storage and deduplication. This is exact
-- extensional equality for ground finite/cofinite tables only; symbolic rule
-- equality is alpha-normalized syntax, not general semantic equality. Logical
-- IDs identify shared unknowns, rather than deciding equality of their solutions.
data Value where
  Boolean :: Bool -> Value
  Integer :: Integer -> Value
  Text :: String -> Value
  Tag :: Core.TagId -> Value
  Tuple :: [Value] -> Value
  Logical :: Int -> Value
  RelationValue :: Relation -> Value
  deriving (Eq, Ord, Show)

-- | Read-only structural inspection without exposing unchecked constructors.
-- In 'RelationTable', True denotes an identity background. Each exception gives
-- the complete outputs at that input, including [] for an excluded input.
data ValueView where
  BooleanValue :: Bool -> ValueView
  IntegerValue :: Integer -> ValueView
  TextValue :: String -> ValueView
  TagValue :: Core.TagId -> ValueView
  TupleValues :: [Value] -> ValueView
  LogicalVariable :: Int -> ValueView
  SymbolicRules :: [(TermView, TermView)] -> ValueView
  RelationTable :: Bool -> [(Value, [Value])] -> ValueView
  deriving (Eq, Show)

-- | Structural rule inspection. Parameter IDs are local to each association;
-- all occurrences with the same ID share its binder, including output-only IDs.
data TermView where
  ParameterTerm :: Int -> TermView
  GroundTerm :: Value -> TermView
  TupleTerms :: [TermView] -> TermView
  deriving (Eq, Show)

inspectTerm :: Pattern.Term Value -> TermView
inspectTerm term = case term of
  Pattern.Variable v -> ParameterTerm v
  Pattern.Atom value -> GroundTerm value
  Pattern.Product xs -> TupleTerms (map inspectTerm xs)

-- | Inspect evaluated data. Symbolic rules retain their finite patterns and
-- locally bound parameters; they contain no suspended composition operators.
inspectValue :: Value -> ValueView
inspectValue value = case value of
  Boolean boolean -> BooleanValue boolean
  Integer number -> IntegerValue number
  Text text -> TextValue text
  Tag uuid -> TagValue uuid
  Tuple elements -> TupleValues elements
  Logical identifier -> LogicalVariable identifier
  RelationValue (Rules rules) -> SymbolicRules [(inspectTerm x, inspectTerm y) | r <- rules, let (x, y) = Pattern.sides r]
  RelationValue (Relation diagonal table) -> RelationTable diagonal (Map.toAscList table)

-- The default is either no associations or x=>x. Exceptions store the complete
-- finite output set at that input, including [] to remove a default association.
-- This is association data, not a deferred composition/evaluation graph.
data Relation where
  Relation :: Bool -> Map.Map Value [Value] -> Relation
  Rules :: [Pattern.Rule Value] -> Relation
  deriving (Eq, Ord, Show)

-- | Already evaluated lexical bindings, each with a set of possible values.
data Environment = Environment (Map.Map [String] [Value]) (Set.Set [String]) (Set.Set UUID.UUID) Constraint.Supply
  deriving (Show)

-- | A located diagnostic. Unsupported is reported explicitly, not as no match.
data EvaluationError where
  EvaluationError :: Syntax.Span -> String -> EvaluationError
  deriving (Eq, Show)

-- | A finite description of work whose result has not been determined. Operands
-- are already evaluated values or nested work, never source names or thunks.
-- This is a stopped computation, not a constructed relation with deferred then.
data ComputationView where
  ValueOperand :: Value -> ComputationView
  LookupComputation :: ComputationView -> ComputationView -> ComputationView
  TupleComputation :: [ComputationView] -> ComputationView
  UnaryComputation :: Syntax.Unary -> ComputationView -> ComputationView
  BinaryComputation :: Syntax.Binary -> ComputationView -> ComputationView -> ComputationView
  deriving (Eq, Show)

-- | Current session variables have unrestricted assignments. Variable sharing in
-- the computation preserves correlations. General formulas have a separate scoped
-- representation; installing and solving them during lookup remains future work.
data ResidualContextView where
  UnrestrictedVariables :: [Int] -> ResidualContextView
  deriving (Eq, Show)

-- | Explanations are separate from semantic work and never determine equality.
data StopDiagnostic = StopDiagnostic Syntax.Span String
  deriving (Eq, Show)

-- The snapshot retains lexical values and allocation contexts without replaying
-- effects. Every free logical ID was allocated in this environment's session.
data Residual = Residual ComputationView Environment [StopDiagnostic]
  deriving (Show)

data ResidualView = ResidualView
  { residualComputation :: ComputationView
  , residualContext :: ResidualContextView
  , residualDiagnostics :: [StopDiagnostic]
  } deriving (Eq, Show)

-- | Results can be known even when further branches are still undetermined.
-- Construction is private, so empty completed successes cannot be fabricated.
data EvaluationOutcome = EvaluationOutcome [Value] [Residual]
  deriving (Show)

data OutcomeView where
  ProvedFailure :: OutcomeView
  CompleteResults :: NonEmpty.NonEmpty Value -> OutcomeView
  IncompleteResults :: [Value] -> NonEmpty.NonEmpty Residual -> OutcomeView
  deriving (Show)

-- | Existence and completion are separate: an incomplete result with one known
-- successful branch is certainly nonempty, but not its complete output set.
data OutcomeExistence = CertainlyEmpty | CertainlyNonempty | ExistenceUndetermined
  deriving (Eq, Show)

inspectOutcome :: EvaluationOutcome -> OutcomeView
inspectOutcome (EvaluationOutcome values residuals) = case NonEmpty.nonEmpty residuals of
  Just pending -> IncompleteResults values pending
  Nothing -> case NonEmpty.nonEmpty values of
    Just known -> CompleteResults known
    Nothing -> ProvedFailure

outcomeExistence :: EvaluationOutcome -> OutcomeExistence
outcomeExistence (EvaluationOutcome values residuals)
  | not (null values) = CertainlyNonempty
  | null residuals = CertainlyEmpty
  | otherwise = ExistenceUndetermined

inspectResidual :: Residual -> ResidualView
inspectResidual (Residual work _ diagnostics) =
  ResidualView work (UnrestrictedVariables (workVariables work)) diagnostics

-- | The original lexical bindings and latest UUID/logical allocation context.
-- This is not a solver or automatic resumption; retain the provider's state too.
residualEnvironment :: Residual -> Environment
residualEnvironment (Residual _ environment _) = environment

stripOutcomeDiagnostics :: EvaluationOutcome -> EvaluationOutcome
stripOutcomeDiagnostics (EvaluationOutcome values residuals) =
  EvaluationOutcome values [Residual work environment [] | Residual work environment _ <- residuals]

-- | Representation comparisons require a shared session for logical IDs.
-- Source locations, stopping reasons, and unused lexical bindings are not values.
equalResidualRepresentations :: Residual -> Residual -> Bool
equalResidualRepresentations first second =
  let a = inspectResidual first
      b = inspectResidual second
  in residualComputation a == residualComputation b && residualContext a == residualContext b

equalOutcomeRepresentations :: EvaluationOutcome -> EvaluationOutcome -> Bool
equalOutcomeRepresentations (EvaluationOutcome xs as) (EvaluationOutcome ys bs) =
  equalResultSets xs ys && all (\a -> any (equalResidualRepresentations a) bs) as
    && all (\b -> any (equalResidualRepresentations b) as) bs

-- Internal branches separate successful values from conditional computations.
data Alternative = Ready Value | Pending ComputationView [StopDiagnostic]

alternativeWork :: Alternative -> ComputationView
alternativeWork (Ready value) = ValueOperand value
alternativeWork (Pending work _) = work

alternativeDiagnostics :: Alternative -> [StopDiagnostic]
alternativeDiagnostics (Ready _) = []
alternativeDiagnostics (Pending _ diagnostics) = diagnostics

-- Deduplicate representation, merging only nonsemantic explanations. All folds
-- traverse finite branches; no stopped computation is automatically retried.
uniqueAlternatives :: [Alternative] -> [Alternative]
uniqueAlternatives branches = map Ready (unique [value | Ready value <- branches])
  ++ foldl insert [] [branch | branch@(Pending _ _) <- branches]
  where
    insert accumulated (Pending work diagnostics) = case break (sameWork work) accumulated of
      (before, Pending old prior:after) -> before ++ Pending old (List.nub (prior ++ diagnostics)) : after
      _ -> accumulated ++ [Pending work diagnostics]
    insert accumulated (Ready _) = accumulated
    sameWork work (Pending other _) = work == other
    sameWork _ _ = False

workVariables :: ComputationView -> [Int]
workVariables = unique . walk
  where
    walk work = case work of
      ValueOperand value -> valueVariables value
      LookupComputation target input -> walk target ++ walk input
      TupleComputation xs -> concatMap walk xs
      UnaryComputation _ operand -> walk operand
      BinaryComputation _ left right -> walk left ++ walk right
    valueVariables value = case value of
      Logical identifier -> [identifier]
      Tuple xs -> concatMap valueVariables xs
      RelationValue (Relation _ table) -> concatMap valueVariables (Map.keys table ++ concat (Map.elems table))
      RelationValue (Rules rules) -> concatMap ruleVariables rules
      _ -> []
    ruleVariables rule = let (x, y) = Pattern.sides rule in patternVariables x ++ patternVariables y
    patternVariables term = case term of
      Pattern.Variable _ -> [] -- association-local binders are not session variables
      Pattern.Atom value -> valueVariables value
      Pattern.Product xs -> concatMap patternVariables xs

-- | Evaluate every declaration eagerly. There is no implicit prelude: source
-- programs can define @yes = { ?x => ?x }@ and @empty no@ themselves.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> let Right program = Parser.parseProgram "demo" "not = { true => false; false => true }\nmain = not(true)"
-- >>> fmap (map renderValue) (evaluateProgram program >>= \env -> lookupName env ["main"])
-- Right ["false"]
--
-- >>> let Right variables = Parser.parseProgram "demo" "dup = { ?x => [?x, ?x] } main = dup(5)"
-- >>> fmap (map renderValue) (evaluateProgram variables >>= \env -> lookupName env ["main"])
-- Right ["[5, 5]"]
evaluateProgram :: Syntax.Program -> Either EvaluationError Environment
evaluateProgram program = Identity.runIdentity (evaluateProgramWith Fresh.unavailable program)

-- | Evaluate with an explicit UUID effect. Each executed @new@ requests one
-- candidate, and duplicate candidates fail without retrying. Aliases allocate
-- nothing. All UUIDs allocated in the program are retained in the environment.
evaluateProgramWith :: Monad m => Fresh.Source m -> Syntax.Program
                    -> m (Either EvaluationError Environment)
evaluateProgramWith source (Syntax.Program declarations) = do
  result <- runEvaluation (Set.empty, Constraint.emptySupply)
    (declarationsIn source [] (Environment Map.empty Set.empty Set.empty Constraint.emptySupply) declarations)
  pure (fmap (\(environment, issued) -> withEvaluationState issued environment) result)

-- | Pure inspection/evaluation with allocation disabled. Failed lookup returns
-- []; a returned false or empty relation is a successful value. No AST is mutated.
evaluateExpression :: Environment -> Syntax.Located Syntax.Expression -> Either EvaluationError [Value]
evaluateExpression environment expression = fmap fst $ Identity.runIdentity
  (evaluateExpressionWith Fresh.unavailable environment expression)

-- | Evaluate an expression with allocation. Return the updated environment too:
-- thread it into subsequent calls to retain collision detection and fresh logical
-- IDs across calls.
-- The injected source likewise owns and threads its own supply state.
evaluateExpressionWith :: Monad m => Fresh.Source m -> Environment
                       -> Syntax.Located Syntax.Expression
                       -> m (Either EvaluationError ([Value], Environment))
evaluateExpressionWith source environment@(Environment _ _ issued nextVariable) expression = do
  result <- runEvaluation (issued, nextVariable) (expressionIn source [] environment expression)
  pure (fmap (\(values, nextIssued) -> (values, withEvaluationState nextIssued environment)) result)

-- | Inspect completed and stopped expression results without interpreting an
-- unresolved operation as success or failure. Invalid names/syntax still error.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> let Right p = Parser.parseProgram "demo" "free = { 0 => ?x } x = free(0) accept = { 1 => true }"
-- >>> let Right env = evaluateProgram p
-- >>> let Right query = Parser.parseExpression "query" "accept(x)"
-- >>> fmap outcomeExistence (evaluateExpressionOutcome env query)
-- Right ExistenceUndetermined
evaluateExpressionOutcome :: Environment -> Syntax.Located Syntax.Expression
                          -> Either EvaluationError EvaluationOutcome
evaluateExpressionOutcome environment expression = fmap fst $ Identity.runIdentity
  (evaluateExpressionOutcomeWith Fresh.unavailable environment expression)

-- | Residual-aware evaluation, returning the updated allocation session. Effects
-- in resolved operands run once; residuals retain their resulting values and the
-- shared environment. This pass does not solve or automatically resume residuals.
evaluateExpressionOutcomeWith :: Monad m => Fresh.Source m -> Environment
                              -> Syntax.Located Syntax.Expression
                              -> m (Either EvaluationError (EvaluationOutcome, Environment))
evaluateExpressionOutcomeWith source environment@(Environment _ _ issued nextVariable) expression = do
  result <- runEvaluation (issued, nextVariable) (expressionAlternativesIn PreserveResiduals source [] environment expression)
  pure $ fmap (\(branches, state) ->
    let updated = withEvaluationState state environment
        values = unique [value | Ready value <- branches]
        residuals = [Residual work updated diagnostics | Pending work diagnostics <- branches]
    in (EvaluationOutcome values residuals, updated)) result

type Evaluation m = State.StateT (Set.Set UUID.UUID, Constraint.Supply) (Except.ExceptT EvaluationError m)

runEvaluation :: Monad m => (Set.Set UUID.UUID, Constraint.Supply) -> Evaluation m a
              -> m (Either EvaluationError (a, (Set.Set UUID.UUID, Constraint.Supply)))
runEvaluation issued action = Except.runExceptT (State.runStateT action issued)

withEvaluationState :: (Set.Set UUID.UUID, Constraint.Supply) -> Environment -> Environment
withEvaluationState (issued, nextVariable) (Environment bindings declared _ _) = Environment bindings declared issued nextVariable

-- | Read an exit binding or another evaluated definition by qualified name.
lookupName :: Environment -> [String] -> Either EvaluationError [Value]
lookupName (Environment environment _ _ _) name = case Map.lookup name environment of
  Just values -> Right values
  Nothing -> Left (EvaluationError (Syntax.Span "<exit>" (Syntax.Position 1 1) (Syntax.Position 1 1))
    ("Unknown exit binding: " ++ List.intercalate "." name))

declarationsIn :: Monad m => Fresh.Source m -> [String] -> Environment -> [Syntax.Located Syntax.Declaration]
               -> Evaluation m Environment
declarationsIn source scope = foldDeclarations
  where
    foldDeclarations environment [] = pure environment
    foldDeclarations environment (node:rest) = do
      next <- case Syntax.contents node of
        Syntax.AssertEmpty body -> do
          values <- expressionIn source scope environment body
          if null values then pure environment
          else failure node ("Emptiness assertion failed: expected no outputs; a returned empty relation is still a value"
            ++ "\n  outputs: " ++ rendered values)
        Syntax.AssertEqual left right -> do
          first <- expressionIn source scope environment left
          if null first then failure left "Equality assertion has no left result; failed lookup is not a value"
          else do
            second <- expressionIn source scope environment right
            if null second then failure right "Equality assertion has no right result; failed lookup is not a value"
            else if equalResultSets first second then pure environment
            else failure node ("Equality assertion failed: representations differ" ++ operands first second)
        Syntax.Module name children -> declare environment node name $ \marked ->
          declarationsIn source (scope ++ [name]) marked children
        Syntax.Empty name Nothing -> declare environment node name $ \marked ->
          pure (insertBinding name [RelationValue empty] marked)
        Syntax.Empty name (Just body) -> declare environment node name $ \marked -> do
          values <- expressionIn source scope environment body
          if values == [RelationValue empty]
            then pure (insertBinding name values marked)
            else failure body "An empty assertion requires an empty relation value; failed lookup is not that value"
        Syntax.Define name body -> declare environment node name $ \marked -> do
          values <- expressionIn source scope environment body
          if null values then failure body "Definition has no result (lookup outside the domain)"
          else if all (== RelationValue empty) values
            then failure body "Empty relation definition requires an explicit empty declaration"
            else pure (insertBinding name values marked)
      foldDeclarations next rest
    declare environment node name action =
      let key = scope ++ [name]
          Environment bindings declared issued nextVariable = environment
      in if Set.member key declared
        then failure node ("Duplicate declaration: " ++ List.intercalate "." key)
        else action (Environment bindings (Set.insert key declared) issued nextVariable)
    insertBinding name values (Environment bindings declared issued nextVariable) =
      Environment (Map.insert (scope ++ [name]) values bindings) declared issued nextVariable
    operands first second = "\n  left outputs: " ++ rendered first ++ "\n  right outputs: " ++ rendered second
    rendered values = "[" ++ List.intercalate ", " (map renderValue values) ++ "]"

-- | Equality of the stored value representations, without interpreting symbolic
-- expressions or invoking a semantic prover. Rules already have canonical local
-- parameter names, and tables are already normalized by construction. Logical
-- IDs must belong to the same evaluation session; they are not nominal tags.
-- Diagnostic provenance and source spelling are not part of a value.
equalRepresentations :: Value -> Value -> Bool
equalRepresentations = (==)

-- | Representation equality of complete result sets, ignoring ordering and
-- duplicate representations. This is the comparison used by bare @assert@.
-- A mismatch does not claim the represented computations are semantically unequal.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> let Right p = Parser.parseProgram "assertions" "assert { 1 => 2; 1 => 2 } == { 1 => 2 }"
-- >>> fmap (const "checked") (evaluateProgram p)
-- Right "checked"
--
-- Output-emptiness assertions instead test absence of outputs:
--
-- >>> let Right q = Parser.parseProgram "empty" "assert empty { 1 => 2 }(3)"
-- >>> fmap (const "checked") (evaluateProgram q)
-- Right "checked"
equalResultSets :: [Value] -> [Value] -> Bool
equalResultSets first second = unique first == unique second

-- | A proof result, not an equality constraint. Undetermined never means unequal.
-- Logical IDs are meaningful only within a single evaluation session; comparisons
-- involving unknowns quantify over all assignments admitted by that session.
data EqualityResult where
  ProvenEqual :: EqualityResult
  ProvenDifferent :: EqualityResult
  Undetermined :: String -> EqualityResult
  deriving (Eq, Show)

-- | Policies for diagnostic partial equalities. These are not the comparison
-- semantics of bare assert. Permissive acceptance retains the unprovable result.
data EqualityPolicy = RequireProof | PermitUnprovable
  deriving (Eq, Show)

-- | Left rejects and Right accepts, preserving the original proof status and
-- reason on either path. In particular Right (Undetermined reason) is not true.
applyEqualityPolicy :: EqualityPolicy -> EqualityResult -> Either EqualityResult EqualityResult
applyEqualityPolicy policy result = case result of
  ProvenEqual -> Right result
  ProvenDifferent -> Left result
  Undetermined _ -> case policy of
    RequireProof -> Left result
    PermitUnprovable -> Right result

-- | Diagnostic partial semantic equality for the implemented fragment. This is
-- separate from the representation comparison used by bare assertions. Ground
-- canonical tables have exact extensional equality. Identical normalized symbolic rules
-- prove equality, but differing rules need not denote different relations.
-- Unknowns are never unified or instantiated by comparison.
compareValues :: Value -> Value -> EqualityResult
compareValues left right = case (left, right) of
  (Logical x, Logical y) | x == y -> ProvenEqual
  (Logical _, _) -> unknownVariable
  (_, Logical _) -> unknownVariable
  (Boolean x, Boolean y) -> concrete (x == y)
  (Integer x, Integer y) -> concrete (x == y)
  (Text x, Text y) -> concrete (x == y)
  (Tag x, Tag y) -> concrete (x == y)
  (Tuple xs, Tuple ys)
    | length xs /= length ys -> ProvenDifferent
    | otherwise -> allComparisons (zipWith compareValues xs ys)
  (RelationValue (Relation a xs), RelationValue (Relation b ys)) -> concrete (a == b && xs == ys)
  (RelationValue (Rules xs), RelationValue (Rules ys))
    | xs == ys -> ProvenEqual
    | otherwise -> Undetermined "semantic equality of differing symbolic rule sets is not implemented"
  (RelationValue (Rules _), RelationValue (Relation False table)) | Map.null table -> ProvenDifferent
  (RelationValue (Relation False table), RelationValue (Rules _)) | Map.null table -> ProvenDifferent
  (RelationValue _, RelationValue _) -> Undetermined "semantic equality across symbolic and table representations is not implemented"
  _ -> ProvenDifferent
  where
    concrete True = ProvenEqual
    concrete False = ProvenDifferent
    unknownVariable = Undetermined "equality depends on unresolved logical variables"

-- | Compare complete alternative sets, without choosing one favorable pair.
-- A provably unmatched member disproves equality; otherwise every member on both
-- sides needs a proven equal counterpart. Uncertain membership remains unproved.
-- Equality assertions separately require each operand to have a successful result.
compareResults :: [Value] -> [Value] -> EqualityResult
compareResults first second = allComparisons
  (map (coveredBy second) first ++ map (coveredBy first) second)
  where
    coveredBy candidates value =
      let comparisons = map (compareValues value) candidates
      in if ProvenEqual `elem` comparisons then ProvenEqual
         else case [reason | Undetermined reason <- comparisons] of
           reason:_ -> Undetermined reason
           [] -> ProvenDifferent

-- A definite disagreement takes precedence over uncertainty in another field.
allComparisons :: [EqualityResult] -> EqualityResult
allComparisons comparisons
  | ProvenDifferent `elem` comparisons = ProvenDifferent
  | otherwise = case [reason | Undetermined reason <- comparisons] of
      reason:_ -> Undetermined reason
      [] -> ProvenEqual

-- Strict source bindings and assertions require the complete result set. The
-- residual-aware API below exposes unknown work without silently accepting it.
expressionIn :: Monad m => Fresh.Source m -> [String] -> Environment -> Syntax.Located Syntax.Expression
             -> Evaluation m [Value]
expressionIn source scope environment node = do
  branches <- expressionAlternativesIn StrictEvaluation source scope environment node
  completeValues node branches

completeValues :: Monad m => Syntax.Located a -> [Alternative] -> Evaluation m [Value]
completeValues node branches = do
  case [diagnostics | Pending _ diagnostics <- branches] of
    [] -> pure [value | Ready value <- branches]
    diagnostics:_ -> case diagnostics of
      StopDiagnostic spanOfStop reason:_ -> Trans.lift (Except.throwE (EvaluationError spanOfStop reason))
      [] -> failure node "Undetermined computation requires residual solving"

data EvaluationMode = StrictEvaluation | PreserveResiduals

expressionAlternativesIn :: Monad m => EvaluationMode -> Fresh.Source m -> [String] -> Environment
                         -> Syntax.Located Syntax.Expression -> Evaluation m [Alternative]
expressionAlternativesIn mode source scope environment node = finish =<< case Syntax.contents node of
  Syntax.Boolean value -> pure [Ready (Boolean value)]
  Syntax.Integer value -> pure [Ready (Integer value)]
  Syntax.Text value -> pure [Ready (Text value)]
  Syntax.Name parts -> map Ready <$> resolve parts
  Syntax.Parameter _ -> failure node "Unsupported: unresolved symbolic parameter outside an association"
  Syntax.Fresh -> do
    candidate <- Trans.lift (Trans.lift source)
    case candidate of
      Left problem -> failure node ("Fresh allocation failed: " ++ problem)
      Right uuid -> do
        (issued, nextVariable) <- State.get
        if Set.member uuid issued
          then failure node "Fresh allocation failed: UUID source returned a previously allocated identity"
          else State.put (Set.insert uuid issued, nextVariable) >> pure [Ready (Tag (Core.TagId uuid))]
  Syntax.Tuple elements -> do
    choices <- traverse evaluate elements
    pure [case traverse ready combination of
      Just values -> Ready (Tuple values)
      Nothing -> pending (TupleComputation (map alternativeWork combination)) combination
      | combination <- sequence choices]
  Syntax.Relation rows -> do
    pieces <- traverse association rows
    pure [Ready (RelationValue (case traverse asRules pieces of
      Just rules | any isSymbolic pieces -> fromRules (concat rules)
      _ -> foldl union empty pieces))]
  Syntax.Apply target argument -> do
    targets <- evaluate target
    inputs <- evaluate argument
    mapM_ validateRelation targets
    concat <$> traverse (uncurry apply) [(r, x) | r <- targets, x <- inputs]
  Syntax.Unary operator operand -> do
    values <- evaluate operand
    mapM_ validateRelation values
    traverse (unaryAlternative operator) values
  Syntax.Binary operator left right -> do
    first <- evaluate left
    second <- evaluate right
    mapM_ validateRelation (first ++ second)
    traverse (uncurry (binaryAlternative operator)) [(f, g) | f <- first, g <- second]
  where
    finish branches = do
      let normalized = uniqueAlternatives branches
      case mode of
        StrictEvaluation -> completeValues node normalized >> pure normalized
        PreserveResiduals -> pure normalized
    evaluate = expressionAlternativesIn mode source scope environment
    strictEvaluate = expressionIn source scope environment
    ready (Ready value) = Just value
    ready _ = Nothing
    pending work operands = Pending work (concatMap alternativeDiagnostics operands)
    stopped work reason = Pending work [StopDiagnostic (Syntax.location node) reason]
    resolve parts =
      let Environment bindings _ _ _ = environment
          candidates = [take depth scope ++ parts | depth <- reverse [0 .. length scope]]
      in case [values | key <- candidates, Just values <- [Map.lookup key bindings]] of
        values:_ -> pure values
        [] -> failure node ("Unbound name (forward/recursive definitions are not supported): " ++ List.intercalate "." parts)
    validateRelation (Ready (RelationValue _)) = pure ()
    validateRelation (Ready (Logical _)) = pure () -- its category is not determined
    validateRelation (Pending _ _) = pure ()
    validateRelation _ = failure node "Expected a relation"
    apply target input =
      let work = LookupComputation (alternativeWork target) (alternativeWork input)
      in case (target, input) of
        (Ready (RelationValue relation), Ready value)
          | hasLogical value -> lookupUnrestricted relation value
          | hasSymbolicRelation value -> pure [stopped work "Unsupported: equality of symbolic relations as inputs"]
          | otherwise -> map Ready <$> lookupConcrete relation value
        (Ready (Logical _), Ready _) -> pure [stopped work "Unsupported: lookup on a symbolic target needs residual constraints"]
        _ -> pure [pending work [target, input]]
    lookupUnrestricted relation input =
      let unresolved target = stopped
            (LookupComputation (ValueOperand (RelationValue target)) (ValueOperand input))
            "Unsupported: lookup on a symbolic input needs residual constraints"
      in if hasSymbolicRelation input then pure [unresolved relation]
         else case asRules relation of
           Nothing -> pure [unresolved relation]
           Just rules -> do
             let classified = [(rule, feasibleMatch rule input) | rule <- rules]
                 uncertain = [rule | (rule, MayMatch) <- classified]
             known <- traverse instantiateOutput [term | (_, Matches term) <- classified]
             pure (map Ready known ++ [unresolved (fromRules uncertain) | not (null uncertain)])
    unaryAlternative operator operand =
      let work = UnaryComputation operator (alternativeWork operand)
      in case operand of
        Ready (RelationValue relation) -> case (operator, relation) of
          (Syntax.If, Rules rules) -> pure (Ready (RelationValue (fromRules [Pattern.rule x x | rule <- rules, let (x, _) = Pattern.sides rule])))
          (Syntax.Converse, Rules rules) -> pure (Ready (RelationValue (fromRules [Pattern.rule y x | rule <- rules, let (x, y) = Pattern.sides rule])))
          (_, Rules _) -> pure (stopped work "Unsupported: symbolic domain guard needs residual exclusions")
          _ -> pure (Ready (RelationValue (unary operator relation)))
        Ready (Logical _) -> pure (stopped work "Unsupported: relation operation on a symbolic target needs residual constraints")
        _ -> pure (pending work [operand])
    binaryAlternative operator left right =
      let work = BinaryComputation operator (alternativeWork left) (alternativeWork right)
      in case (left, right) of
        (Ready (RelationValue f), Ready (RelationValue g)) -> case (f, g, operator) of
          (Relation _ _, Relation _ _, _) -> pure (Ready (RelationValue (binary operator f g)))
          (_, _, Syntax.Then) -> case (asRules f, asRules g) of
            (Just fs, Just gs) -> pure (Ready (RelationValue (fromRules [r | a <- fs, b <- gs, Just r <- [Pattern.compose a b]])))
            _ -> pure (stopped work "Unsupported: symbolic composition with identity exceptions needs residual exclusions")
          _ -> pure (stopped work "Unsupported: symbolic overlay needs residual domain exclusions")
        (Ready _, Ready _) -> pure (stopped work "Unsupported: relation operation on a symbolic target needs residual constraints")
        _ -> pure (pending work [left, right])
    association row = case Syntax.contents row of
      Syntax.Association input output -> do
        let names = List.nub (parameters input ++ parameters output)
            variables = Map.fromList (zip names [0 ..])
            patternOf expression = case Syntax.contents expression of
              Syntax.Parameter name -> pure [Pattern.Variable (variables Map.! name)]
              Syntax.Tuple xs -> map Pattern.Product . sequence <$> traverse patternOf xs
              _ | null (parameters expression) -> do
                    values <- strictEvaluate expression
                    if any hasLogical values || any hasSymbolicRelation values
                      then failure expression "Unsupported: symbolic captures need an explicit constraint context"
                      else pure (map groundTerm values)
                | otherwise -> failure expression "Unsupported: parameterized expressions beyond structural patterns"
        inputs <- patternOf input
        results <- patternOf output
        pure (fromRules [Pattern.rule x y | x <- inputs, y <- results])

-- Concrete lookup either fails or yields known-success values. Output-only
-- variables are unrestricted but successful; never confuse them with residuals.
lookupConcrete :: Monad m => Relation -> Value -> Evaluation m [Value]
lookupConcrete (Relation diagonal table) input = pure (outputs (Relation diagonal table) input)
lookupConcrete (Rules rules) input = traverse instantiateOutput
  (Maybe.mapMaybe (\r -> Pattern.match r (groundTerm input)) rules)

-- Only existential inconsistency can eliminate a conditional match here.
-- A satisfiable refinement is not universal membership and must remain pending.
-- Caller variables and rule-local binders receive disjoint scoped handles.
feasibleMatch :: Pattern.Rule Value -> Value -> InputMatch
feasibleMatch rule input = case matchUnrestricted rule input of
  MayMatch | Constraint.satisfiability reduced == Constraint.Inconsistent -> CannotMatch
  result -> result
  where
    (patternInput, _) = Pattern.sides rule
    callerIds = workVariables (ValueOperand input)
    context = Constraint.build $ do
      callerVariables <- traverse (const Constraint.fresh) callerIds
      localVariables <- traverse (const Constraint.fresh) (Pattern.variableIds patternInput)
      let caller = Map.fromList (zip callerIds callerVariables)
          local = Map.fromList (zip (Pattern.variableIds patternInput) localVariables)
          valueTerm value = case value of
            Logical n -> Constraint.parameter (caller Map.! n)
            Tuple xs -> Constraint.tuple (map valueTerm xs)
            _ -> Constraint.atom value
          patternTerm node = case node of
            Pattern.Variable n -> Constraint.parameter (local Map.! n)
            Pattern.Product xs -> Constraint.tuple (map patternTerm xs)
            Pattern.Atom value -> valueTerm value
          actual = valueTerm input
      pure ([actual], Constraint.equal (patternTerm patternInput) actual)
    reduced = Constraint.simplifyWith compareAtoms context
    compareAtoms a b = case compareValues a b of
      ProvenEqual -> Constraint.EqualAtoms
      ProvenDifferent -> Constraint.DifferentAtoms
      Undetermined _ -> Constraint.UnknownAtoms

-- | Membership under every assignment to the caller's unrestricted variables.
-- A possible match is not success: it must remain residual until its equality
-- obligations are established. Rule-local IDs and caller logical IDs occupy
-- separate representations; binding a local parameter never assigns a caller ID.
data InputMatch where
  CannotMatch :: InputMatch
  MayMatch :: InputMatch
  Matches :: Pattern.Term Value -> InputMatch

-- Finite descent through the input pattern, plus finite equality comparisons.
-- Continue after uncertain comparisons so a later definite mismatch can still
-- exclude the rule. No search, retry, assignment enumeration, or unfolding occurs.
matchUnrestricted :: Pattern.Rule Value -> Value -> InputMatch
matchUnrestricted rule actual = case matchTerm Map.empty input actual of
  Nothing -> CannotMatch
  Just (_, True) -> MayMatch
  Just (bindings, False) -> Matches (Pattern.substitute (Map.map groundTerm bindings) output)
  where
    (input, output) = Pattern.sides rule
    agreement :: Map.Map Int Value -> Value -> Value -> Maybe (Map.Map Int Value, Bool)
    agreement bindings left right = case compareValues left right of
      ProvenEqual -> Just (bindings, False)
      ProvenDifferent -> Nothing
      Undetermined _ -> Just (bindings, True)
    matchTerm :: Map.Map Int Value -> Pattern.Term Value -> Value -> Maybe (Map.Map Int Value, Bool)
    matchTerm bindings patternTerm value = case patternTerm of
      Pattern.Variable identifier -> case Map.lookup identifier bindings of
        Nothing -> Just (Map.insert identifier value bindings, False)
        Just previous -> agreement bindings previous value
      Pattern.Atom expected -> agreement bindings expected value
      Pattern.Product patterns -> case value of
        Tuple values | length patterns == length values -> matchParts bindings False (zip patterns values)
        Logical _ -> Just (bindings, True)
        _ -> Nothing
    matchParts :: Map.Map Int Value -> Bool -> [(Pattern.Term Value, Value)] -> Maybe (Map.Map Int Value, Bool)
    matchParts bindings uncertain [] = Just (bindings, uncertain)
    matchParts bindings uncertain ((patternTerm, value):rest) = do
      (updated, undecided) <- matchTerm bindings patternTerm value
      matchParts updated (uncertain || undecided) rest

-- Preserve caller variables embedded in atoms; freshen only remaining local
-- output parameters. Repeated occurrences of either kind retain their identity.
instantiateOutput :: Monad m => Pattern.Term Value -> Evaluation m Value
instantiateOutput term = do
  (issued, nextVariable) <- State.get
  let ids = Pattern.variableIds term
      (allocated, updatedContext) = Constraint.allocate (length ids) nextVariable
      replacements = Map.fromList (zip ids allocated)
      materialize t = case t of
        Pattern.Variable v -> Logical (replacements Map.! v)
        Pattern.Atom value -> value
        Pattern.Product xs -> Tuple (map materialize xs)
  State.put (issued, updatedContext)
  pure (materialize term)

-- All parameter occurrences belong to their association. Nested relations have
-- their own scopes and are evaluated separately; parameterized calls are not
-- silently interpreted as ground values.
parameters :: Syntax.Located Syntax.Expression -> [String]
parameters node = case Syntax.contents node of
  Syntax.Parameter name -> [name]
  Syntax.Tuple xs -> concatMap parameters xs
  Syntax.Apply f x -> parameters f ++ parameters x
  Syntax.Unary _ x -> parameters x
  Syntax.Binary _ x y -> parameters x ++ parameters y
  _ -> []

groundTerm :: Value -> Pattern.Term Value
groundTerm (Tuple xs) = Pattern.Product (map groundTerm xs)
groundTerm value = Pattern.Atom value

isSymbolic :: Relation -> Bool
isSymbolic (Rules _) = True
isSymbolic _ = False

hasLogical :: Value -> Bool
hasLogical (Logical _) = True
hasLogical (Tuple xs) = any hasLogical xs
hasLogical _ = False

hasSymbolicRelation :: Value -> Bool
hasSymbolicRelation (RelationValue (Rules _)) = True
hasSymbolicRelation (Tuple xs) = any hasSymbolicRelation xs
hasSymbolicRelation (RelationValue (Relation _ table)) = any hasSymbolicRelation (Map.keys table ++ concat (Map.elems table))
hasSymbolicRelation _ = False

-- Convert the exact table fragment when no negative exceptions are necessary.
asRules :: Relation -> Maybe [Pattern.Rule Value]
asRules (Rules rules) = Just rules
asRules (Relation diagonal table)
  | not diagonal = Just [Pattern.rule (groundTerm x) (groundTerm y) | (x, ys) <- Map.toList table, y <- ys]
  | Map.null table = Just [Pattern.rule (Pattern.Variable 0) (Pattern.Variable 0)]
  | otherwise = Nothing

fromRules :: [Pattern.Rule Value] -> Relation
fromRules rules
  | Just rows <- traverse groundRow rules = canonical False (Map.fromListWith (++) rows)
  | all (== identityRule) rules = identity
  | otherwise = Rules (unique rules)
  where
    identityRule = Pattern.rule (Pattern.Variable 0) (Pattern.Variable 0)
    groundRow r = do
      let (x, y) = Pattern.sides r
      input <- groundValue x
      output <- groundValue y
      pure (input, [output])
    groundValue term = case term of
      Pattern.Atom value -> Just value
      Pattern.Product xs -> Tuple <$> traverse groundValue xs
      Pattern.Variable _ -> Nothing

renderTerm :: Pattern.Term Value -> String
renderTerm term = case term of
  Pattern.Variable v -> "?p" ++ show v
  Pattern.Atom value -> renderValue value
  Pattern.Product xs -> "[" ++ List.intercalate ", " (map renderTerm xs) ++ "]"

failure :: Monad m => Syntax.Located a -> String -> Evaluation m b
failure node = Trans.lift . Except.throwE . EvaluationError (Syntax.location node)

unique :: Ord a => [a] -> [a]
unique = Set.toAscList . Set.fromList

empty :: Relation
empty = Relation False Map.empty

identity :: Relation
identity = Relation True Map.empty

outputs :: Relation -> Value -> [Value]
outputs (Rules _) _ = error "outputs: symbolic lookup must instantiate scoped variables"
outputs (Relation diagonal exceptions) input =
  Map.findWithDefault (if diagonal then [input] else []) input exceptions

canonical :: Bool -> Map.Map Value [Value] -> Relation
canonical diagonal entries = Relation diagonal $ Map.mapMaybeWithKey normalize entries
  where
    normalize input values =
      let normalized = unique values
          background = if diagonal then [input] else []
      in if normalized == background then Nothing else Just normalized

-- The only possible deviations from the background occur at these finitely many
-- inputs. This makes eager overlay/composition closed in this fragment.
combine :: (Bool -> Bool -> Bool) -> (Relation -> Relation -> Value -> [Value])
        -> Relation -> Relation -> Relation
combine background at first@(Relation a xs) second@(Relation b ys) =
  canonical (background a b) (Map.fromList [(x, at first second x) | x <- unique (Map.keys xs ++ Map.keys ys)])

union :: Relation -> Relation -> Relation
union first second = combine (||) (\f g x -> outputs f x ++ outputs g x) first second

binary :: Syntax.Binary -> Relation -> Relation -> Relation
binary Syntax.Else = combine (||) $ \f g x -> case outputs f x of
  [] -> outputs g x
  values -> values
binary Syntax.Then = combine (&&) $ \f g x -> concatMap (outputs g) (outputs f x)

unary :: Syntax.Unary -> Relation -> Relation
unary _ (Rules _) = error "unary: checked symbolic operation"
unary Syntax.If relation@(Relation diagonal exceptions) = canonical diagonal $
  Map.fromList [(x, if null (outputs relation x) then [] else [x]) | x <- Map.keys exceptions]
unary Syntax.Unless relation = case unary Syntax.If relation of
  Relation diagonal exceptions -> canonical (not diagonal) $
    Map.mapWithKey (\x values -> if null values then [x] else []) exceptions
unary Syntax.Converse (Relation diagonal exceptions) = canonical diagonal $
  Map.fromList [(y, backward y) | y <- unique (Map.keys exceptions ++ concat (Map.elems exceptions))]
  where backward y = [x | (x, values) <- Map.toList exceptions, y `elem` values]
          ++ [y | diagonal && Map.notMember y exceptions]

-- | Source-like rendering. An infinite diagonal background is shown explicitly
-- as one symbolic identity rule plus finite exceptional input rows (including
-- holes). This is not a serialization or a new accepted parser syntax.
renderValue :: Value -> String
renderValue value = case value of
  Boolean True -> "true"
  Boolean False -> "false"
  Integer number -> show number
  Text text -> show text
  Tag (Core.TagId uuid) -> "<tag " ++ UUID.toString uuid ++ ">"
  Tuple elements -> "[" ++ List.intercalate ", " (map renderValue elements) ++ "]"
  Logical identifier -> "?v" ++ show identifier ++ " (unrestricted)"
  RelationValue (Rules rules) -> "{ " ++ List.intercalate "; " [renderTerm x ++ " => " ++ renderTerm y | r <- rules, let (x, y) = Pattern.sides r] ++ " }"
  RelationValue (Relation False table) | Map.null table -> "{}"
  RelationValue (Relation False table) -> "{ " ++ List.intercalate "; "
    [renderValue x ++ " => " ++ renderValue y | (x, ys) <- Map.toList table, y <- ys] ++ " }"
  RelationValue (Relation True exceptions)
    | Map.null exceptions -> "{ ?x => ?x }"
    | otherwise -> "identity with exceptions { " ++ List.intercalate "; "
        [renderValue x ++ " => outputs [" ++ List.intercalate ", " (map renderValue ys) ++ "]"
        | (x, ys) <- Map.toList exceptions] ++ " }"

-- | A diagnostic display, not parser syntax or a claim that pending work has
-- succeeded. Metadata may change this display without changing representation.
renderOutcome :: EvaluationOutcome -> String
renderOutcome outcome = case inspectOutcome outcome of
  ProvedFailure -> "failure: no outputs"
  CompleteResults values -> "complete: " ++ rendered (NonEmpty.toList values)
  IncompleteResults values residuals ->
    "incomplete (" ++ existence ++ "): known " ++ rendered values
      ++ concatMap renderResidual (NonEmpty.toList residuals)
  where
    existence = case outcomeExistence outcome of
      CertainlyEmpty -> "empty" -- private construction makes this case unreachable
      CertainlyNonempty -> "certainly nonempty"
      ExistenceUndetermined -> "existence undetermined"
    rendered values = "[" ++ List.intercalate ", " (map renderValue values) ++ "]"
    renderResidual residual =
      let view = inspectResidual residual
          UnrestrictedVariables variables = residualContext view
      in "\n  pending: " ++ renderWork (residualComputation view)
        ++ "\n  context: unrestricted [" ++ List.intercalate ", " ["?v" ++ show v | v <- variables] ++ "]"
        ++ concat ["\n  stopped: " ++ renderError (EvaluationError spanOfStop reason)
                  | StopDiagnostic spanOfStop reason <- residualDiagnostics view]
    renderWork work = case work of
      ValueOperand value -> renderValue value
      LookupComputation target input -> "lookup(" ++ renderWork target ++ ", " ++ renderWork input ++ ")"
      TupleComputation xs -> "[" ++ List.intercalate ", " (map renderWork xs) ++ "]"
      UnaryComputation operator operand -> unaryName operator ++ " (" ++ renderWork operand ++ ")"
      BinaryComputation operator left right -> "(" ++ renderWork left ++ ") " ++ binaryName operator ++ " (" ++ renderWork right ++ ")"
    unaryName Syntax.If = "if"
    unaryName Syntax.Unless = "unless"
    unaryName Syntax.Converse = "converse"
    binaryName Syntax.Then = "then"
    binaryName Syntax.Else = "else"

-- | Render an evaluator diagnostic with the same source coordinates as parsing.
renderError :: EvaluationError -> String
renderError (EvaluationError spanOfError message) =
  Syntax.file spanOfError ++ ":" ++ show (Syntax.line (Syntax.start spanOfError)) ++ ":"
    ++ show (Syntax.column (Syntax.start spanOfError)) ++ ": " ++ message

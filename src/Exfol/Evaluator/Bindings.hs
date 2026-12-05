{-# LANGUAGE GADTs #-}

-- | Source-order declarations and final required-binding checks.
-- Required uses refine immutable module contexts. Checkpoints retain evaluated
-- operands, so final validation cannot replay source effects.
module Exfol.Evaluator.Bindings
  ( declarationsIn, validateCheckpoints ) where

import qualified Exfol.ModuleArtifact as Artifact
import qualified Exfol.Evaluator.Modules as Modules
import Exfol.Evaluator.Types
import Exfol.Evaluator.Runtime (Evaluation)
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Expression as Expression
import qualified Exfol.Evaluator.Context as Contexts
import qualified Exfol.Evaluator.Result as Results
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Evaluator.Value as Values
import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.Except as Except
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Syntax as Syntax
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set

declarationsIn :: Monad m => Map.Map FilePath Artifact.ModuleArtifact -> Fresh.Source m -> [String] -> Environment -> [Syntax.Located Syntax.Declaration]
               -> Evaluation m Environment
declarationsIn dependencies source scope = foldDeclarations
  where
    foldDeclarations environment [] = pure environment
    foldDeclarations environment (node:rest) = do
      -- One source occurrence allocates once even when several module contexts
      -- evaluate its operands. The cache is local to this declaration/query.
      Runtime.beginDeclaration
      next <- case Syntax.contents node of
        Syntax.Import alias path -> case Map.lookup path dependencies of
          Nothing -> Runtime.failure node ("Missing compiled dependency: " ++ path)
          Just artifact -> Modules.instantiate False source scope node alias artifact environment
        Syntax.GenerativeImport alias path -> case Map.lookup path dependencies of
          Nothing -> Runtime.failure node ("Missing compiled dependency: " ++ path)
          Just artifact -> Modules.instantiate True source scope node alias artifact environment
        Syntax.AssertEmpty body -> do
          values <- Expression.expressionIn source scope environment body
          if null values then pure environment
          else Runtime.failure node ("Emptiness assertion failed: expected no outputs; a returned empty relation is still a value"
            ++ "\n  outputs: " ++ rendered values)
        Syntax.AssertEqual left right -> do
          (first, firstBranches) <- Expression.strictExpression source scope environment left
          if null first then Runtime.failure left "Equality assertion has no left result; failed lookup is not a value"
          else do
            (second, secondBranches) <- Expression.strictExpression source scope environment right
            if null second then Runtime.failure right "Equality assertion has no right result; failed lookup is not a value"
            else if Values.equalResultSets first second then do
              Runtime.rememberCheckpoint (EqualityCheckpoint node firstBranches secondBranches)
              pure environment
            else Runtime.failure node ("Equality assertion failed: representations differ" ++ operands first second)
        Syntax.Module name children -> declare environment node name $ \marked ->
          declarationsIn dependencies source (scope ++ [name]) marked children
        Syntax.Empty name Nothing -> declare environment node name $ \marked ->
          pure (insertBinding name [Ready (RelationValue Values.empty)] marked)
        Syntax.Empty name (Just body) -> declare environment node name $ \marked -> do
          values <- Expression.expressionIn source scope environment body
          if values == [RelationValue Values.empty]
            then pure (insertBinding name (map Ready values) marked)
            else Runtime.failure body "An empty assertion requires an empty relation value; failed lookup is not that value"
        Syntax.Define name body -> declare environment node name $ \marked -> do
          branches <- Expression.expressionAlternativesIn PreserveResiduals source scope environment body
          requireDetermined body branches
          if null branches then Runtime.failure body "Definition has no result (lookup outside the domain); incompatible binding constraints may exclude all assignments"
          else if all (== Just (RelationValue Values.empty)) (map branchValue branches)
            then Runtime.failure body "Empty relation definition requires an explicit empty declaration"
            else do
              Runtime.rememberCheckpoint (BindingCheckpoint body (scope ++ [name]))
              pure (withBindingContexts branches (insertBinding name branches marked))
      foldDeclarations next rest
    declare environment node name action =
      let key = scope ++ [name]
          Environment bindings declared issued nextVariable contexts owned = environment
      in if Set.member key declared
        then Runtime.failure node ("Duplicate declaration: " ++ List.intercalate "." key)
        else action (Environment bindings (Set.insert key declared) issued nextVariable contexts owned)
    insertBinding name values (Environment bindings declared issued nextVariable contexts owned) =
      Environment (Map.insert (scope ++ [name]) values bindings) declared issued nextVariable contexts owned
    operands first second = "\n  left outputs: " ++ rendered first ++ "\n  right outputs: " ++ rendered second
    rendered values = "[" ++ List.intercalate ", " (map Values.renderValue values) ++ "]"

-- Later requirements may narrow earlier result sets. Recheck saved operands and
-- named values against the final contexts without replaying source or effects.
-- Finite checkpoints x finite contexts x terminating merge; no fixed-point loop.
validateCheckpoints :: Monad m => Environment -> Evaluation m ()
validateCheckpoints (Environment bindings _ _ _ contexts _) = do
  checks <- Runtime.checkpoints
  mapM_ validate checks
  where
    final branches = Results.uniqueAlternatives <$> (concat <$> traverse (\context ->
      concat <$> traverse (Contexts.attachContext context) branches) contexts)
    validate check = case check of
      EqualityCheckpoint node first second -> do
        xs <- final first >>= Expression.completeValues node . map (Contexts.dischargeAmbient contexts)
        ys <- final second >>= Expression.completeValues node . map (Contexts.dischargeAmbient contexts)
        if not (null xs) && not (null ys) && Values.equalResultSets xs ys then pure ()
          else Runtime.failure node "Equality assertion failed after binding refinement: representations differ"
      BindingCheckpoint node name -> do
        branches <- final (Map.findWithDefault [] name bindings)
        requireDetermined node branches
        if null branches then Runtime.failure node "Definition has no result after binding refinement"
          else if all (== Just (RelationValue Values.empty)) (map branchValue branches)
            then Runtime.failure node "Empty relation definition requires an explicit empty declaration after binding refinement"
            else pure ()

-- Only successful branches establish a required definition. Pending work is
-- neither failure nor permission to accept one favorable known alternative.
requireDetermined :: Monad m => Syntax.Located a -> [Alternative] -> Evaluation m ()
requireDetermined node branches = do
  mapM_ checkRelation branches
  checkPending
  where
    checkRelation branch = case branchValue branch of
      Just (RelationValue relation) | Guards.existence relation == Nothing ->
        Runtime.failure node "Undetermined relation nonemptiness: guarded associations need further refinement"
      _ -> pure ()
    checkPending = case [diagnostics | Pending _ diagnostics <- branches] of
      [] -> pure ()
      (StopDiagnostic spanOfStop reason:_):_ -> Trans.lift (Except.throwE (EvaluationError spanOfStop reason))
      _ -> Runtime.failure node "Undetermined binding requires residual solving"

branchValue :: Alternative -> Maybe Value
branchValue (Ready value) = Just value
branchValue (Constrained value _) = Just value
branchValue (Pending _ _) = Nothing

-- Each definition contributes a disjunction of successful branch contexts.
-- Earlier environments stay immutable. No evaluation thunk or retry is stored.
withBindingContexts :: [Alternative] -> Environment -> Environment
withBindingContexts branches (Environment bindings declared issued supply _ owned) =
  Environment bindings declared issued supply (Values.unique (map context branches)) owned
  where
    context (Constrained _ refinements) = refinements
    context _ = Contexts.noRefinements

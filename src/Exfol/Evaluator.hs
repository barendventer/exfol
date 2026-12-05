{-# LANGUAGE GADTs #-}

-- | Eager evaluation of finite/cofinite tables and first-order symbolic rules.
-- Structural constraints, finite/cofinite exclusions, guarded first-order
-- domains, and explicit one-pass residual resumption are supported.
-- All recursion descends through finite source/data or folds finite tables;
-- names resolve to already evaluated values, never recursive definition thunks.
module Exfol.Evaluator
  ( Value, ValueView (..), TermView (..), inspectValue, Environment, EvaluationError (..)
  , sealModule, sealModuleExports, evaluateProgramWithModules
  , evaluateProgram, evaluateProgramWith, evaluateExpression, evaluateExpressionWith
  , evaluateExpressionOutcome, evaluateExpressionOutcomeWith
  , ConstrainedResult, ConstrainedView (..), inspectConstrained, renderConstrainedValue
  , EvaluationOutcome, OutcomeView (..), OutcomeExistence (..), inspectOutcome, outcomeExistence
  , Residual, ResidualView (..), ResidualContextView (..), ComputationView (..), StopDiagnostic (..)
  , inspectResidual, residualEnvironment, stripOutcomeDiagnostics, renderSourceOutcome, renderResidualSource, renderSourceBranches, renderOutcome, renderOutcomeWithDiagnostics
  , equalResidualRepresentations, equalOutcomeRepresentations
  , equalRepresentations, equalResultSets
  , EqualityResult (..), EqualityPolicy (..), applyEqualityPolicy
  , compareValues, compareResults
  , BranchDiagnostic (..), outcomeDiagnostics
  , resumeResidual
  , lookupName, renderValue, renderError
  ) where

import Exfol.Evaluator.Types
import Exfol.Evaluator.Value
  ( inspectValue, renderConstrainedValue, equalRepresentations, equalResultSets
  , applyEqualityPolicy, compareValues, compareResults, renderValue, renderError, unique )
import Exfol.Evaluator.Result
  ( inspectConstrained, inspectOutcome, outcomeExistence, inspectResidual
  , residualEnvironment, stripOutcomeDiagnostics, equalResidualRepresentations
  , equalOutcomeRepresentations, renderSourceOutcome, renderResidualSource, renderSourceBranches, renderOutcome, renderOutcomeWithDiagnostics, outcomeDiagnostics )
import qualified Exfol.ModuleArtifact as Artifact
import qualified Exfol.Evaluator.Bindings as Bindings
import qualified Exfol.Evaluator.Context as Context
import qualified Exfol.Evaluator.Expression as Expression
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Resume as Resume
import qualified Data.Functor.Identity as Identity
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Exfol.Constraint as Constraint
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Syntax as Syntax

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
--
-- >>> let Right captured = Parser.parseProgram "captures" "constant={?x=>{?ignored=>?x}} main=constant(5)(99)"
-- >>> fmap (map renderValue) (evaluateProgram captured >>= \env -> lookupName env ["main"])
-- Right ["5"]
--
-- >>> let Right combined = Parser.parseProgram "builders" "compose={[?f,?g]=>?f then ?g} h=compose([{0=>1},{1=>2}]) main=h(0)"
-- >>> fmap (map renderValue) (evaluateProgram combined >>= \env -> lookupName env ["main"])
-- Right ["2"]
--
-- >>> let Right inferred = Parser.parseProgram "inference" "f = { 0 => ?x } x = f(0) alias = x accept = { 2 => true } ok = accept(alias)"
-- >>> fmap (map renderValue) (evaluateProgram inferred >>= \env -> lookupName env ["x"])
-- Right ["2"]
-- >>> let Right absent = Parser.parseProgram "absence" "assert empty { 1 => true }(2) main = 5"
-- >>> fmap (map renderValue) (evaluateProgram absent >>= \env -> lookupName env ["main"])
-- Right ["5"]
--
-- Symbolic self requests remain ordinary data if reduction is declined:
--
-- >>> let Right symbolic = Parser.parseProgram "self" "loop={?x=>[1,?x]} main=reduce([0,1,2,loop,5])"
-- >>> fmap (const "defined") (evaluateProgram symbolic >>= \env -> lookupName env ["main"])
-- Right "defined"
--
-- Closed symbolic relations are ordinary literal keys and can be transported:
--
-- >>> let Right keys = Parser.parseProgram "keys" "dup={?x=>[?x,?x]} id={?v=>?v} registry={dup=>true} main=[id(dup)(3),registry({?a=>[?a,?a]})]"
-- >>> fmap (map renderValue) (evaluateProgram keys >>= \env -> lookupName env ["main"])
-- Right ["[[3, 3], true]"]
--
-- Attached constraints refine declarations and entire associations:
--
-- >>> let Right constrained = Parser.parseProgram "where" "x=free where x!=0 ok={2=>true}(x) main=x"
-- >>> fmap (map renderValue) (evaluateProgram constrained >>= \env -> lookupName env ["main"])
-- Right ["2"]
-- >>> let Right row = Parser.parseProgram "where" "f={?x=>?y where ?y=[?x,?x]} main=f(3)"
-- >>> fmap (map renderValue) (evaluateProgram row >>= \env -> lookupName env ["main"])
-- Right ["[3, 3]"]
--
-- @free@ introduces an unknown without allocating a nominal tag. Aliases share
-- it, while another occurrence is independent:
--
-- >>> let Right variables = Parser.parseProgram "free" "x = free alias = x main = [x, alias, free]"
-- >>> fmap (map renderValue) (evaluateProgram variables >>= \env -> lookupName env ["main"])
-- Right ["[?v0 (unrestricted), ?v0 (unrestricted), ?v1 (unrestricted)]"]
evaluateProgram :: Syntax.Program -> Either EvaluationError Environment
evaluateProgram program = Identity.runIdentity (evaluateProgramWith Fresh.unavailable program)

-- | Evaluate with an explicit UUID effect. Each executed @new@ requests one
-- candidate, and duplicate candidates fail without retrying. Aliases allocate
-- nothing. All UUIDs allocated in the program are retained in the environment.
evaluateProgramWith :: Monad m => Fresh.Source m -> Syntax.Program
                    -> m (Either EvaluationError Environment)
evaluateProgramWith = evaluateProgramWithModules Map.empty

-- | Evaluate against sealed dependencies. Every import is an independent joint
-- logical instance; artifact loading does not execute dependency declarations.
evaluateProgramWithModules :: Monad m => Map.Map FilePath Artifact.ModuleArtifact -> Fresh.Source m -> Syntax.Program
                          -> m (Either EvaluationError Environment)
evaluateProgramWithModules dependencies source (Syntax.Program declarations) = do
  result <- Runtime.runEvaluation (Set.empty, Constraint.emptySupply, Set.empty)
    (do
      environment <- Bindings.declarationsIn dependencies source [] (Environment Map.empty Set.empty Set.empty Constraint.emptySupply [Context.noRefinements] Set.empty) declarations
      Bindings.validateCheckpoints environment
      pure environment)
  pure (fmap (\(environment, issued) -> Runtime.withEvaluationState issued environment) result)


-- | Seal all bindings as one jointly reconstructed tuple, including lexical
-- namespaces and imported re-exports. Final checking precedes artifact creation.
-- Hidden IDs are bound by the source renderer, never exported as session handles.
sealModule :: Environment -> Either EvaluationError Artifact.ModuleArtifact
sealModule environment@(Environment bindings _ _ _ _ _) = sealModuleExports (Map.keys bindings) environment

-- | Export selected roots while retaining their complete ambient joint context.
-- Private variables stay bound in the artifact, not independently instantiated.
sealModuleExports :: [[String]] -> Environment -> Either EvaluationError Artifact.ModuleArtifact
sealModuleExports names environment@(Environment _ _ _ _ _ owned) = do
  let location = Syntax.Span "<module-seal>" (Syntax.Position 1 1) (Syntax.Position 1 1)
      at = Syntax.Located location
  outcome <- evaluateExpressionOutcome environment (at (Syntax.Tuple [at (Syntax.Name name) | name <- names]))
  source <- either (Left . EvaluationError location) Right (renderSourceOutcome outcome)
  Artifact.withOwnedTags (Set.toAscList owned) <$> either (Left . EvaluationError location) Right (Artifact.sealDescription names source)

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
evaluateExpressionWith source environment@(Environment _ _ issued nextVariable _ owned) expression = do
  result <- Runtime.runEvaluation (issued, nextVariable, owned) (Expression.expressionIn source [] environment expression)
  pure (fmap (\(values, nextIssued) -> (values, Runtime.withEvaluationState nextIssued environment)) result)

-- | Inspect completed and stopped expression results without interpreting an
-- unresolved operation as success or failure. Invalid names/syntax still error.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> let Right p = Parser.parseProgram "demo" "x = free accept = { 1 => true }"
-- >>> let Right env = evaluateProgram p
-- >>> let Right query = Parser.parseExpression "query" "accept(x)"
-- >>> fmap outcomeExistence (evaluateExpressionOutcome env query)
-- Right CertainlyNonempty
-- >>> let Right stoppedQuery = Parser.parseExpression "query" "x(1)"
-- >>> let Right stopped = evaluateExpressionOutcome env stoppedQuery
-- >>> let Right reusable = renderSourceOutcome stopped
-- >>> let Right emptyEnvironment = Parser.parseProgram "empty" "" >>= either (error . show) Right . evaluateProgram
-- >>> let Right reconstructed = Parser.parseExpression "source" reusable >>= either (error . show) Right . evaluateExpressionOutcome emptyEnvironment
-- >>> outcomeExistence reconstructed
-- ExistenceUndetermined
-- >>> fmap (const True) (renderSourceOutcome reconstructed)
-- Right True
evaluateExpressionOutcome :: Environment -> Syntax.Located Syntax.Expression
                          -> Either EvaluationError EvaluationOutcome
evaluateExpressionOutcome environment expression = fmap fst $ Identity.runIdentity
  (evaluateExpressionOutcomeWith Fresh.unavailable environment expression)

-- | Residual-aware evaluation, returning the updated allocation session. Effects
-- in resolved operands run once; residuals retain their resulting values and the
-- shared environment. Solved constraints remain branch-local; stopped computations
-- are not automatically resumed.
evaluateExpressionOutcomeWith :: Monad m => Fresh.Source m -> Environment
                              -> Syntax.Located Syntax.Expression
                              -> m (Either EvaluationError (EvaluationOutcome, Environment))
evaluateExpressionOutcomeWith source environment@(Environment _ _ issued nextVariable _ owned) expression = do
  result <- Runtime.runEvaluation (issued, nextVariable, owned) $ do
    branches <- Expression.expressionAlternativesIn PreserveResiduals source [] environment expression
    explanations <- Runtime.diagnostics
    pure (branches,explanations)
  pure $ fmap (\((branches,explanations), state) ->
    let updated = Runtime.withEvaluationState state environment
        values = unique [value | Ready value <- branches]
        constrained = unique [ConstrainedResult value context | Constrained value context <- branches]
        residuals = [Residual work updated diagnostics | Pending work diagnostics <- branches]
    in (EvaluationOutcome values constrained residuals explanations, updated)) result

-- | Supply additional equations and retry resolved work once. Targets are
-- session-local IDs exposed by 'inspectResidual'; expressions resolve in that
-- snapshot and cannot execute @new@. Conflicts prove failure rather than replacing
-- an earlier assignment. Returned residuals retain updated allocation state for
-- another explicit step. No optional solver is run automatically.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> import qualified Data.List.NonEmpty as NonEmpty
-- >>> let Right p = Parser.parseProgram "resume" "f = {0 => ?x} x = f(0)"
-- >>> let Right env = evaluateProgram p
-- >>> let Right q = Parser.parseExpression "query" "x(1)"
-- >>> let Right result = evaluateExpressionOutcome env q
-- >>> let IncompleteResults _ pending = inspectOutcome result
-- >>> let Right assignment = Parser.parseExpression "assignment" "{1 => 5}"
-- >>> fmap outcomeExistence (resumeResidual (NonEmpty.head pending) [(0,assignment)])
-- Right CertainlyNonempty
resumeResidual :: Residual -> [(Int, Syntax.Located Syntax.Expression)]
               -> Either EvaluationError EvaluationOutcome
resumeResidual residual assignments = Identity.runIdentity $ do
  let environment@(Environment _ _ issued supply _ owned) = residualEnvironment residual
  result <- Runtime.runEvaluation (issued,supply,owned) $ do
    branches <- Resume.resume residual assignments
    explanations <- Runtime.diagnostics
    pure (branches,explanations)
  pure $ fmap (\((branches,explanations),state) -> outcomeFrom (Runtime.withEvaluationState state environment) branches explanations) result

outcomeFrom :: Environment -> [Alternative] -> [BranchDiagnostic] -> EvaluationOutcome
outcomeFrom environment branches explanations = EvaluationOutcome
  (unique [value | Ready value <- branches])
  (unique [ConstrainedResult value context | Constrained value context <- branches])
  [Residual work environment diagnostics | Pending work diagnostics <- branches]
  explanations

-- | Read an exit binding or another evaluated definition by qualified name.
lookupName :: Environment -> [String] -> Either EvaluationError [Value]
lookupName environment@(Environment bindings _ _ _ _ _) name
  | Map.member name bindings = evaluateExpression environment
      (Syntax.Located exitSpan (Syntax.Name name))
  | otherwise = Left (EvaluationError exitSpan
      ("Unknown exit binding: " ++ List.intercalate "." name))
  where exitSpan = Syntax.Span "<exit>" (Syntax.Position 1 1) (Syntax.Position 1 1)

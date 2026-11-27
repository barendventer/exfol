{-# LANGUAGE GADTs #-}

-- | Read-only outcomes, residual descriptions, and branch bookkeeping.
-- Diagnostics never participate in semantic branch identity. This layer never
-- solves constraints, mutates bindings, or retries stopped work.
module Exfol.Evaluator.Result
  ( inspectConstrained, inspectOutcome, outcomeExistence
  , inspectResidual, residualEnvironment, stripOutcomeDiagnostics
  , equalResidualRepresentations, equalOutcomeRepresentations, alternativeWork
  , alternativeDiagnostics, uniqueAlternatives, workVariables
  , renderSourceOutcome, renderOutcome, renderOutcomeWithDiagnostics, outcomeDiagnostics ) where

import Exfol.Evaluator.Types
import qualified Exfol.Evaluator.Value as Values
import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax

-- | Read the complete value and joint restrictions of one successful branch.
inspectConstrained :: ConstrainedResult -> ConstrainedView
inspectConstrained (ConstrainedResult value (Refinements bindings exclusions)) = ConstrainedView value (Map.toAscList bindings) exclusions

-- | Classify the stored alternatives without retrying or solving any work.
inspectOutcome :: EvaluationOutcome -> OutcomeView
inspectOutcome (EvaluationOutcome values constrained residuals _)
  | Just results <- NonEmpty.nonEmpty constrained = ConstrainedResults values results residuals
  | otherwise = case NonEmpty.nonEmpty residuals of
      Just pending -> IncompleteResults values pending
      Nothing -> case NonEmpty.nonEmpty values of
        Just known -> CompleteResults known
        Nothing -> ProvedFailure

-- | Report existential success, proved absence, or undetermined existence.
-- A satisfiable constrained answer establishes existence, not universal success.
outcomeExistence :: EvaluationOutcome -> OutcomeExistence
outcomeExistence (EvaluationOutcome values constrained residuals _)
  | not (null values) || not (null constrained) = CertainlyNonempty
  | null residuals = CertainlyEmpty
  | otherwise = ExistenceUndetermined

-- | Expose stopped work and session-local variables, with diagnostics separate.
inspectResidual :: Residual -> ResidualView
inspectResidual (Residual work _ diagnostics) =
  ResidualView work (case work of
    RefinedComputation bindings exclusions _ -> RefinedVariables (workVariables work) bindings exclusions
    _ -> UnrestrictedVariables (workVariables work)) diagnostics

-- | The original lexical bindings and latest UUID/logical allocation context.
-- This is not a solver or automatic resumption; retain the provider's state too.
residualEnvironment :: Residual -> Environment
residualEnvironment (Residual _ environment _) = environment

-- | Remove only explanations; retain values, constraints, scopes, and work.
stripOutcomeDiagnostics :: EvaluationOutcome -> EvaluationOutcome
stripOutcomeDiagnostics (EvaluationOutcome values constrained residuals _) =
  EvaluationOutcome values constrained [Residual work environment [] | Residual work environment _ <- residuals] []

-- | Representation comparisons require a shared session for logical IDs.
-- Source locations, stopping reasons, and unused lexical bindings are not values.
equalResidualRepresentations :: Residual -> Residual -> Bool
equalResidualRepresentations first second =
  let a = inspectResidual first
      b = inspectResidual second
  in residualComputation a == residualComputation b && residualContext a == residualContext b

-- | Compare stored alternatives and stopped work in one shared session.
-- This ignores diagnostics and is not a general semantic equality procedure.
equalOutcomeRepresentations :: EvaluationOutcome -> EvaluationOutcome -> Bool
equalOutcomeRepresentations (EvaluationOutcome xs cs as _) (EvaluationOutcome ys ds bs _) =
  Values.equalResultSets xs ys && Values.unique cs == Values.unique ds && all (\a -> any (equalResidualRepresentations a) bs) as
    && all (\b -> any (equalResidualRepresentations b) as) bs

alternativeWork :: Alternative -> ComputationView
alternativeWork (Constrained value _) = ValueOperand value
alternativeWork (Ready value) = ValueOperand value
alternativeWork (Pending work _) = work

alternativeDiagnostics :: Alternative -> [StopDiagnostic]
alternativeDiagnostics (Constrained _ _) = []
alternativeDiagnostics (Ready _) = []
alternativeDiagnostics (Pending _ diagnostics) = diagnostics

-- Deduplicate representation, merging only nonsemantic explanations. All folds
-- traverse finite branches; no stopped computation is automatically retried.
uniqueAlternatives :: [Alternative] -> [Alternative]
uniqueAlternatives branches = map Ready (Values.unique [value | Ready value <- branches])
  ++ [Constrained value context | (value, context) <- Values.unique [(value, context) | Constrained value context <- branches]]
  ++ foldl insert [] [branch | branch@(Pending _ _) <- branches]
  where
    insert accumulated (Pending work diagnostics) = case break (sameWork work) accumulated of
      (before, Pending old prior:after) -> before ++ Pending old (List.nub (prior ++ diagnostics)) : after
      _ -> accumulated ++ [Pending work diagnostics]
    insert accumulated (Constrained _ _) = accumulated
    insert accumulated (Ready _) = accumulated
    sameWork work (Pending other _) = work == other
    sameWork _ _ = False

workVariables :: ComputationView -> [Int]
workVariables = Values.unique . walk
  where
    walk work = case work of
      RefinedComputation bindings exclusions child -> map fst bindings ++ concatMap (valueVariables . snd) bindings
        ++ concat [valueVariables x ++ valueVariables y | (x,y) <- exclusions] ++ walk child
      ValueOperand value -> valueVariables value
      OutsideComputation target input output -> walk target ++ walk input ++ walk output
      LookupComputation target input -> walk target ++ walk input
      TupleComputation xs -> concatMap walk xs
      UnaryComputation _ operand -> walk operand
      BinaryComputation _ left right -> walk left ++ walk right
    valueVariables value = case value of
      Logical identifier -> [identifier]
      Tuple xs -> concatMap valueVariables xs
      RelationValue (TableRelation (Table _ table)) -> concatMap valueVariables (Map.keys table ++ concat (Map.elems table))
      RelationValue (Rules rules) -> concatMap ruleVariables rules
      RelationValue (Guarded rules) -> concat [patternVariables input ++ patternVariables output ++ concat [patternVariables term ++ valueVariables (RelationValue relation) | (relation,term) <- guards] | GuardedRule input output guards <- rules]
      _ -> []
    ruleVariables rule = let (x, y) = Pattern.sides rule in patternVariables x ++ patternVariables y
    patternVariables term = case term of
      Pattern.Variable _ -> [] -- association-local binders are not session variables
      Pattern.Atom value -> valueVariables value
      Pattern.Product xs -> concatMap patternVariables xs

-- | A complete reusable expression for successful first-order solution spaces.
-- Each row scopes its output and joint equations/disequalities together. Session
-- IDs become deterministic local names; stopped work is rejected, never erased.
-- Diagnostics are intentionally absent. This is serialization, not a prover.
renderSourceOutcome :: EvaluationOutcome -> Either String String
renderSourceOutcome (EvaluationOutcome values constrained residuals _)
  | not (null residuals) = Left "Cannot render stopped work as a successful source value"
  | otherwise = Right ("({ " ++ List.intercalate "; " rows ++ " })([])")
  where
    rows = Values.unique (map (row . (\value -> ConstrainedResult value (Refinements Map.empty []))) values
      ++ map row constrained)
    row (ConstrainedResult value (Refinements bindings exclusions)) =
      let pairs = [(Logical n,x) | (n,x) <- Map.toAscList bindings]
          allValues = value : concat [[a,b] | (a,b) <- pairs ++ exclusions]
          ids = List.nub (concatMap variables allValues)
          names = Map.fromList (zip ids [0 :: Int ..])
          showValue (Logical n) = "?s" ++ show (names Map.! n)
          showValue (Tuple xs) = "[" ++ List.intercalate ", " (map showValue xs) ++ "]"
          showValue x = Values.renderValue x
          clauses = [showValue a ++ " = " ++ showValue b | (a,b) <- pairs]
            ++ [showValue a ++ " != " ++ showValue b | (a,b) <- exclusions]
      in "[] => " ++ showValue value ++ if null clauses then "" else " where " ++ List.intercalate ", " clauses
    variables (Logical n) = [n]
    variables (Tuple xs) = concatMap variables xs
    variables _ = []

-- | A diagnostic display, not parser syntax or a claim that pending work has
-- succeeded. Metadata may change this display without changing representation.
renderOutcome :: EvaluationOutcome -> String
renderOutcome outcome = case inspectOutcome outcome of
  ProvedFailure -> "failure: no outputs"
  ConstrainedResults values constrained residuals ->
    "constrained (" ++ existence ++ "): known " ++ rendered values
      ++ concat ["\n  value: " ++ Values.renderConstrainedValue result ++ "\n  where: " ++ renderRefinements bindings exclusions
        | result <- NonEmpty.toList constrained, let ConstrainedView _ bindings exclusions = inspectConstrained result]
      ++ concatMap renderResidual residuals
  CompleteResults values -> "complete: " ++ rendered (NonEmpty.toList values)
  IncompleteResults values residuals ->
    "incomplete (" ++ existence ++ "): known " ++ rendered values
      ++ concatMap renderResidual (NonEmpty.toList residuals)
  where
    existence = case outcomeExistence outcome of
      CertainlyEmpty -> "empty" -- private construction makes this case unreachable
      CertainlyNonempty -> "certainly nonempty"
      ExistenceUndetermined -> "existence undetermined"
    rendered values = "[" ++ List.intercalate ", " (map Values.renderValue values) ++ "]"
    renderResidual residual =
      let view = inspectResidual residual
          context = case residualContext view of
            UnrestrictedVariables ids -> "unrestricted [" ++ List.intercalate ", " ["?v" ++ show v | v <- ids] ++ "]"
            RefinedVariables _ bindings exclusions -> renderRefinements bindings exclusions
      in "\n  pending: " ++ renderWork (residualComputation view)
        ++ "\n  context: " ++ context
        ++ concat ["\n  stopped: " ++ Values.renderError (EvaluationError spanOfStop reason)
                  | StopDiagnostic spanOfStop reason <- residualDiagnostics view]
    renderWork work = case work of
      RefinedComputation bindings exclusions child -> renderWork child ++ " where " ++ renderRefinements bindings exclusions
      ValueOperand value -> Values.renderValue value
      OutsideComputation target input output -> "outside(" ++ renderWork target ++ ", " ++ renderWork input ++ ") yielding " ++ renderWork output
      LookupComputation target input -> "lookup(" ++ renderWork target ++ ", " ++ renderWork input ++ ")"
      TupleComputation xs -> "[" ++ List.intercalate ", " (map renderWork xs) ++ "]"
      UnaryComputation operator operand -> unaryName operator ++ " (" ++ renderWork operand ++ ")"
      BinaryComputation operator left right -> "(" ++ renderWork left ++ ") " ++ binaryName operator ++ " (" ++ renderWork right ++ ")"
    renderRefinements bindings exclusions = List.intercalate ", "
      (["?v" ++ show n ++ " = " ++ Values.renderContextValue value | (n,value) <- bindings]
        ++ [Values.renderContextValue x ++ " != " ++ Values.renderContextValue y | (x,y) <- exclusions])
    unaryName Syntax.If = "if"
    unaryName Syntax.Unless = "unless"
    unaryName Syntax.Converse = "converse"
    binaryName Syntax.Then = "then"
    binaryName Syntax.Else = "else"

-- | Eliminated-branch explanations from this pass, excluded from all semantic
-- comparisons and existence checks. Removing them never changes a solution.
outcomeDiagnostics :: EvaluationOutcome -> [BranchDiagnostic]
outcomeDiagnostics (EvaluationOutcome _ _ _ explanations) = explanations

-- | Ordinary inspection plus optional branch-elimination explanations. This
-- formatting does not reconstruct branches or modify the underlying outcome.
renderOutcomeWithDiagnostics :: EvaluationOutcome -> String
renderOutcomeWithDiagnostics outcome = renderOutcome outcome ++ concat
  ["\n  eliminated: " ++ reason ++ "\n  branch: " ++ show work
  | EliminatedBranch work reason <- outcomeDiagnostics outcome]

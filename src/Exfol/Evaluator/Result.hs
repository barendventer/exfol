{-# LANGUAGE GADTs #-}

-- | Read-only outcomes, residual descriptions, and branch bookkeeping.
-- Diagnostics never participate in semantic branch identity. This layer never
-- solves constraints, mutates bindings, or retries stopped work.
module Exfol.Evaluator.Result
  ( inspectConstrained, inspectOutcome, outcomeExistence
  , inspectResidual, residualEnvironment, stripOutcomeDiagnostics
  , equalResidualRepresentations, equalOutcomeRepresentations, alternativeWork
  , alternativeDiagnostics, uniqueAlternatives, workVariables
  , renderSourceOutcome, renderResidualSource, renderSourceBranches, renderOutcome, renderOutcomeWithDiagnostics, outcomeDiagnostics ) where

import Exfol.Evaluator.Types
import qualified Exfol.Evaluator.Value as Values
import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import qualified Exfol.Syntax as Syntax

-- | Read the complete value and joint restrictions of one successful branch.
inspectConstrained :: ConstrainedResult -> ConstrainedView
inspectConstrained (ConstrainedResult value (Refinements bindings exclusions kinds properties)) = ConstrainedView value (Map.toAscList bindings) exclusions kinds properties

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
    RefinedComputation bindings exclusions kinds properties _ -> RefinedVariables (workVariables work) bindings exclusions kinds properties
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
      RefinedComputation bindings exclusions kinds properties child -> map fst bindings ++ concatMap (valueVariables . snd) bindings
        ++ concat [valueVariables x ++ valueVariables y | (x,y) <- exclusions] ++ concatMap (valueVariables . fst) kinds ++ concatMap (valueVariables . fst) properties ++ walk child
      ValueOperand value -> valueVariables value
      OutsideComputation target input output -> walk target ++ walk input ++ walk output
      LookupComputation target input -> walk target ++ walk input
      ReduceComputation x -> walk x
      TupleComputation xs -> concatMap walk xs
      UnaryComputation _ operand -> walk operand
      BinaryComputation _ left right -> walk left ++ walk right
    valueVariables = Values.logicalIds

-- | A reusable expression for completed solution spaces or one stopped branch.
-- Each row scopes its output and joint equations/disequalities together. Session
-- IDs become deterministic local names; stopped work remains a computation.
-- Mixed stopped outcomes use the per-alternative renderer below.
-- Diagnostics are intentionally absent. This is serialization, not a prover.
renderSourceOutcome :: EvaluationOutcome -> Either String String
renderSourceOutcome (EvaluationOutcome values constrained residuals _)
  | [residual] <- residuals, null values, null constrained = renderResidualSource residual
  | not (null residuals) = Left "Several result alternatives require separate reusable expressions; use renderSourceBranches"
  | otherwise = Right (foldr (\n body -> "let s" ++ show (names Map.! n) ++ " = free in " ++ body) constructed ids)
  where
    alternatives = [ConstrainedResult value (Refinements Map.empty [] [] []) | value <- values] ++ constrained
    referenced (ConstrainedResult value (Refinements bindings exclusions kinds properties)) =
      Values.logicalIds value ++ Map.keys bindings ++ concatMap Values.logicalIds (Map.elems bindings)
        ++ concat [Values.logicalIds a ++ Values.logicalIds b | (a,b) <- exclusions] ++ concatMap (Values.logicalIds . fst) kinds ++ concatMap (Values.logicalIds . fst) properties
    ids = List.nub (concatMap referenced alternatives)
    names = Map.fromList (zip ids [0 :: Int ..])
    variableName n = "?s" ++ show (names Map.! n)
    showValue = Values.renderWithVariables variableName
    input = "[" ++ List.intercalate ", " (map variableName ids) ++ "]"
    argument = "[" ++ List.intercalate ", " ["s" ++ show (names Map.! n) | n <- ids] ++ "]"
    constructed = "({ " ++ List.intercalate "; " (Values.unique (map row alternatives)) ++ " })(" ++ argument ++ ")"
    row (ConstrainedResult value (Refinements bindings exclusions kinds properties)) =
      let equation n x
            | Values.hasLogical x && Values.hasSymbolicRelation x =
                "[" ++ variableName n ++ ", " ++ showValue x ++ "] in {[?equal, ?equal] => []}"
            | otherwise = variableName n ++ " = " ++ showValue x
          clauses = [equation n x | (n,x) <- Map.toAscList bindings]
            ++ [showValue a ++ " != " ++ showValue b | (a,b) <- exclusions]
            ++ [showValue subject ++ " in " ++ Values.kindSource ks | (subject,ks) <- kinds]
            ++ [showValue subject ++ " in " ++ Values.propertySource property | (subject,property) <- properties]
      in input ++ " => " ++ showValue value ++ if null clauses then "" else " where " ++ List.intercalate ", " clauses

-- | Reusable expressions for every branch. An interrupted branch is emitted as
-- an ordinary computation, never as a successful value or an empty relation.
-- Each expression carries its complete branch scope and resolved nominal values.
renderSourceBranches :: EvaluationOutcome -> Either String [String]
renderSourceBranches (EvaluationOutcome values constrained residuals _) = do
  completed <- traverse renderSourceOutcome
    ([EvaluationOutcome [v] [] [] [] | v <- values]
      ++ [EvaluationOutcome [] [v] [] [] | v <- constrained])
  stopped <- traverse renderResidualSource residuals
  pure (completed ++ stopped)

-- | Reconstruct finite saved work using ordinary syntax. The enclosing lexical
-- bindings preserve sharing. Value operands are reconstructed through a scoped
-- helper so logical variables inside relation data remain captures. No source
-- effects or diagnostics occur in the emitted expression.
renderResidualSource :: Residual -> Either String String
renderResidualSource (Residual work _ _) =
  Right (foldr bind (renderWork work) ids)
  where
    ids = workVariables work
    names = Map.fromList (zip ids [0 :: Int ..])
    local n = "s" ++ show (names Map.! n)
    parameter n = "?" ++ local n
    bind n body = "let " ++ local n ++ " = free in " ++ body
    input = "[" ++ List.intercalate ", " (map parameter ids) ++ "]"
    argument = "[" ++ List.intercalate ", " (map local ids) ++ "]"
    value = Values.renderWithVariables parameter
    helper output clauses = "({ " ++ input ++ " => " ++ output
      ++ (if null clauses then "" else " where " ++ List.intercalate ", " clauses)
      ++ " })(" ++ argument ++ ")"
    operand (Tuple xs) = "[" ++ List.intercalate ", " (map operand xs) ++ "]"
    operand x | Values.hasLogical x = helper (value x) []
              | otherwise = Values.renderValue x
    equation n x = local n ++ " = (" ++ operand x ++ ")"
    renderWork computation = case computation of
      ValueOperand x -> operand x
      LookupComputation target argumentWork -> "(" ++ renderWork target ++ ")(" ++ renderWork argumentWork ++ ")"
      ReduceComputation x -> "reduce(" ++ renderWork x ++ ")"
      TupleComputation xs -> "[" ++ List.intercalate ", " (map renderWork xs) ++ "]"
      UnaryComputation operator x -> unaryName operator ++ " (" ++ renderWork x ++ ")"
      BinaryComputation operator a b -> "(" ++ renderWork a ++ ") " ++ binaryName operator ++ " (" ++ renderWork b ++ ")"
      RefinedComputation bindings exclusions kinds properties child ->
        "(" ++ renderWork child ++ " where " ++ List.intercalate ", "
          ([equation n x | (n,x) <- bindings]
            ++ ["outside(({ [?p0, ?p0] => [] }), ([" ++ operand a ++ ", " ++ operand b ++ "]))" | (a,b) <- exclusions]
            ++ [operand subject ++ " in " ++ Values.kindSource ks | (subject,ks) <- kinds]
            ++ [operand subject ++ " in " ++ Values.propertySource property | (subject,property) <- properties]) ++ ")"
      OutsideComputation target argumentWork output ->
        "(" ++ renderWork output ++ " where " ++ exclusion target argumentWork ++ ")"
    exclusion (UnaryComputation Syntax.Unless domain) argumentWork =
      "(" ++ renderWork argumentWork ++ ") in (" ++ renderWork domain ++ ")"
    exclusion (ValueOperand (RelationValue relation)) argumentWork
      | Just domain <- Values.positiveDomain relation =
          "(" ++ renderWork argumentWork ++ ") in " ++ operand (RelationValue domain)
    exclusion target argumentWork = "outside((" ++ renderWork target ++ "), (" ++ renderWork argumentWork ++ "))"
    unaryName Syntax.If = "if"
    unaryName Syntax.Unless = "unless"
    unaryName Syntax.Converse = "converse"
    binaryName Syntax.Then = "then"
    binaryName Syntax.Else = "else"

-- | A diagnostic display, not parser syntax or a claim that pending work has
-- succeeded. Metadata may change this display without changing representation.
renderOutcome :: EvaluationOutcome -> String
renderOutcome outcome = case inspectOutcome outcome of
  ProvedFailure -> "failure: no outputs"
  ConstrainedResults values constrained residuals ->
    "constrained (" ++ existence ++ "): known " ++ rendered values
      ++ concat ["\n  value: " ++ Values.renderConstrainedValue result ++ "\n  where: " ++ renderRefinements bindings exclusions kinds properties
        | result <- NonEmpty.toList constrained, let ConstrainedView _ bindings exclusions kinds properties = inspectConstrained result]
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
            RefinedVariables _ bindings exclusions kinds properties -> renderRefinements bindings exclusions kinds properties
      in "\n  pending: " ++ renderWork (residualComputation view)
        ++ "\n  context: " ++ context
        ++ concat ["\n  stopped: " ++ Values.renderError (EvaluationError spanOfStop reason)
                  | StopDiagnostic spanOfStop reason <- residualDiagnostics view]
    renderWork work = case work of
      RefinedComputation bindings exclusions kinds properties child -> renderWork child ++ " where " ++ renderRefinements bindings exclusions kinds properties
      ValueOperand value -> Values.renderValue value
      OutsideComputation target input output -> "outside(" ++ renderWork target ++ ", " ++ renderWork input ++ ") yielding " ++ renderWork output
      LookupComputation target input -> "lookup(" ++ renderWork target ++ ", " ++ renderWork input ++ ")"
      ReduceComputation x -> "reduce(" ++ renderWork x ++ ")"
      TupleComputation xs -> "[" ++ List.intercalate ", " (map renderWork xs) ++ "]"
      UnaryComputation operator operand -> unaryName operator ++ " (" ++ renderWork operand ++ ")"
      BinaryComputation operator left right -> "(" ++ renderWork left ++ ") " ++ binaryName operator ++ " (" ++ renderWork right ++ ")"
    renderRefinements bindings exclusions kinds properties = List.intercalate ", "
      (["?v" ++ show n ++ " = " ++ Values.renderContextValue value | (n,value) <- bindings]
        ++ [Values.renderContextValue x ++ " != " ++ Values.renderContextValue y | (x,y) <- exclusions]
        ++ [Values.renderContextValue value ++ " in " ++ Values.kindSource ks | (value,ks) <- kinds]
        ++ [Values.renderContextValue value ++ " in " ++ Values.propertySource property | (value,property) <- properties])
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

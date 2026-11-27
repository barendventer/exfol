{-# LANGUAGE GADTs #-}

-- | Finite source-expression traversal and first-order application.
-- Parameter scope and structural occurrence paths are explicit. All allocation
-- goes through Runtime and all branch products go through Context.
module Exfol.Evaluator.Expression
  ( expressionIn, strictExpression, completeValues, expressionAlternativesIn ) where

import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.Except as Except
import Exfol.Evaluator.Types
import Exfol.Evaluator.Runtime (Evaluation)
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Context as Contexts
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Result as Results
import qualified Exfol.Evaluator.Operation as Operations
import qualified Exfol.Evaluator.Table as Tables
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Syntax as Syntax
import qualified Exfol.Pattern as Pattern
import qualified Data.List as List
import qualified Data.Map.Strict as Map

-- Strict value-only operations and assertions require the complete result set. The
-- residual-aware API below exposes unknown work without silently accepting it.
expressionIn :: Monad m => Fresh.Source m -> [String] -> Environment -> Syntax.Located Syntax.Expression
             -> Evaluation m [Value]
expressionIn source scope environment node = fst <$> strictExpression source scope environment node

strictExpression :: Monad m => Fresh.Source m -> [String] -> Environment -> Syntax.Located Syntax.Expression
                 -> Evaluation m ([Value], [Alternative])
strictExpression source scope environment@(Environment _ _ _ _ contexts) node = do
  branches <- expressionAlternativesIn StrictEvaluation source scope environment node
  values <- completeValues node (map (Contexts.dischargeAmbient contexts) branches)
  pure (values,branches)

completeValues :: Monad m => Syntax.Located a -> [Alternative] -> Evaluation m [Value]
completeValues node branches = do
  if any conditional branches then Runtime.failure node "Unsupported in strict evaluation: symbolic input produced a constrained result; its context must be retained" else pure ()
  case [diagnostics | Pending _ diagnostics <- branches] of
    [] -> pure (Values.unique [value | Ready value <- branches])
    diagnostics:_ -> case diagnostics of
      StopDiagnostic spanOfStop reason:_ -> Trans.lift (Except.throwE (EvaluationError spanOfStop reason))
      [] -> Runtime.failure node "Undetermined computation requires residual solving"
  where
    conditional (Constrained _ _) = True
    conditional _ = False

expressionAlternativesIn :: Monad m => EvaluationMode -> Fresh.Source m -> [String] -> Environment
                         -> Syntax.Located Syntax.Expression -> Evaluation m [Alternative]
expressionAlternativesIn mode source scope environment@(Environment _ _ _ _ contexts) node = do
  root <- Runtime.expressionRoot
  let names = Values.unique (parameters root node)
  ids <- Runtime.allocateVariables (length names)
  branches <- concat <$> traverse (\context -> do
    results <- expressionBranchesIn mode source scope environment context (Map.fromList (zip names ids)) root node
    concat <$> traverse (Contexts.attachContext context) results) contexts
  let normalized = Results.uniqueAlternatives (map (Contexts.projectLocals ids) branches)
  case mode of
    PreserveResiduals -> pure normalized
    StrictEvaluation -> do
      -- Module requirements are established facts for this environment. Discharge
      -- them only when they leave no restrictions on the returned free values.
      let discharged = Results.uniqueAlternatives (map (Contexts.dischargeAmbient contexts) normalized)
      completeValues node discharged >> pure normalized

-- Named occurrences share a binder. Anonymous occurrences use structural paths,
-- never spans, so every free occurrence stays distinct even in synthesized ASTs.
-- Both are allocated before visiting alternative module contexts.
data ParameterKey where
  NamedParameter :: String -> ParameterKey
  AnonymousParameter :: [Int] -> ParameterKey
  deriving (Eq, Ord, Show)

expressionBranchesIn :: Monad m => EvaluationMode -> Fresh.Source m -> [String] -> Environment
                     -> Refinements -> Map.Map ParameterKey Int -> [Int] -> Syntax.Located Syntax.Expression
                     -> Evaluation m [Alternative]
expressionBranchesIn mode source scope environment ambient parameterIds path node = finish =<< case Syntax.contents node of
  Syntax.Boolean value -> pure [Ready (Boolean value)]
  Syntax.Integer value -> pure [Ready (Integer value)]
  Syntax.Text value -> pure [Ready (Text value)]
  Syntax.Name parts -> resolve parts
  Syntax.Parameter name -> parameter (NamedParameter name)
  Syntax.Free -> parameter (AnonymousParameter path)
  Syntax.TagLiteral text -> pure . Ready <$> Runtime.restoreTag node text
  Syntax.Restricted name body clauses -> do
    initial <- evaluate 0 body
    foldConditions initial (zip [1..] clauses)
    where
      foldConditions branches [] = pure branches
      foldConditions branches ((index,clause):rest) = do
        refined <- concat <$> traverse (restrict name index clause) branches
        foldConditions refined rest
      restrict subject index clause branch = do
        let Environment bindings declared issued supply contexts = environment
            local = Environment (Map.insert (scope ++ [subject]) [branch] bindings) declared issued supply contexts
            operand offset = expressionBranchesIn PreserveResiduals source scope local ambient parameterIds (path ++ [index,offset])
            (left,right) = conditionSides (Syntax.contents clause)
        xs <- operand 0 left
        ys <- operand 1 right
        concat <$> traverse (\(x,y) -> Contexts.withOperands [x,y,branch] $ \values -> case values of
          [Ready a,Ready b,Ready output] -> case Syntax.contents clause of
            Syntax.Equal _ _ -> Contexts.constrain True a b output
            Syntax.Different _ _ -> Contexts.constrain False a b output
            Syntax.Outside _ _ -> Operations.outside clause (Ready a) (Ready b) (Ready output)
          [a,b,output] -> case Syntax.contents clause of
            Syntax.Outside _ _ -> Operations.outside clause a b output
            condition -> do
              let equal = Values.fromRules [Pattern.rule
                    (Pattern.Product [Pattern.Variable 0,Pattern.Variable 0]) (Pattern.Product [])]
                  target = case condition of
                    Syntax.Equal _ _ -> Guards.unary Syntax.Unless equal
                    _ -> equal
              pure [Pending (OutsideComputation (ValueOperand (RelationValue target))
                (TupleComputation (map Results.alternativeWork [a,b])) (Results.alternativeWork output))
                (concatMap Results.alternativeDiagnostics values)]
          _ -> Runtime.failure clause "Invalid private constraint arity") [(x,y) | x <- xs,y <- ys]
  Syntax.Fresh -> pure . Ready <$> Runtime.freshValue source path node
  Syntax.Tuple elements -> do
    choices <- traverse (uncurry evaluate) (zip [0..] elements)
    concat <$> traverse (\combination -> Contexts.withOperands combination $ \operands -> pure [case traverse ready operands of
      Just values -> Ready (Tuple values)
      Nothing -> pending (TupleComputation (map Results.alternativeWork operands)) operands]) (sequence choices)
  Syntax.Relation rows -> do
    pieces <- traverse (uncurry association) (zip [0..] rows)
    relation <- case traverse Values.asTable pieces of
      Just tables -> pure (TableRelation (foldl Tables.union Tables.empty tables))
      Nothing -> pure (Guards.construct (concatMap Guards.rules pieces))
    pure [Ready (RelationValue relation)]
  Syntax.Apply target argument -> do
    targets <- evaluate 0 target
    inputs <- evaluate 1 argument
    concat <$> traverse (\(r,x) -> Contexts.withOperands [r,x] $ \operands -> case operands of
      [targetValue,inputValue] -> Operations.validateRelation node targetValue >> Operations.apply node targetValue inputValue
      _ -> Runtime.failure node "Internal operand arity mismatch") [(r, x) | r <- targets, x <- inputs]
  Syntax.Unary operator operand -> do
    values <- evaluate 0 operand
    concat <$> traverse (\value -> Contexts.withOperands [value] $ \operands -> case operands of
      [operandValue] -> Operations.validateRelation node operandValue >> fmap pure (Operations.unaryAlternative node operator operandValue)
      _ -> Runtime.failure node "Internal operand arity mismatch") values
  Syntax.Binary operator left right -> do
    first <- evaluate 0 left
    second <- evaluate 1 right
    concat <$> traverse (\(f,g) -> Contexts.withOperands [f,g] $ \operands -> case operands of
      [leftValue,rightValue] -> mapM_ (Operations.validateRelation node) operands >> fmap pure (Operations.binaryAlternative node operator leftValue rightValue)
      _ -> Runtime.failure node "Internal operand arity mismatch") [(f, g) | f <- first, g <- second]
  where
    finish branches = do
      let normalized = Results.uniqueAlternatives branches
      case mode of
        StrictEvaluation -> completeValues node (map (Contexts.dischargeAmbient [ambient] . Contexts.projectLocals (Map.elems parameterIds)) normalized) >> pure normalized
        PreserveResiduals -> pure normalized
    parameter key = case Map.lookup key parameterIds of
      Just identifier -> pure [Ready (Logical identifier)]
      Nothing -> Runtime.failure node "Invalid expression-local parameter scope"
    evaluate index = expressionBranchesIn mode source scope environment ambient parameterIds (path ++ [index])
    strictEvaluate childPath expression = do
      branches <- expressionBranchesIn StrictEvaluation source scope environment ambient Map.empty childPath expression
      completeValues expression (map (Contexts.dischargeAmbient [ambient]) branches)
    ready (Ready value) = Just value
    ready _ = Nothing
    pending work operands = Pending work (concatMap Results.alternativeDiagnostics operands)
    resolve parts =
      let Environment bindings _ _ _ _ = environment
          candidates = [take depth scope ++ parts | depth <- reverse [0 .. length scope]]
      in case [values | key <- candidates, Just values <- [Map.lookup key bindings]] of
        values:_ -> concat <$> traverse (Contexts.attachContext ambient) values
        [] -> Runtime.failure node ("Unbound name (forward/recursive definitions are not supported): " ++ List.intercalate "." parts)
    association index row = do
      let (input,output,clauses) = case Syntax.contents row of
            Syntax.Association x y -> (x,y,[])
            Syntax.ConstrainedAssociation x y cs -> (x,y,cs)
          clauseExpressions = concat [[a,b] | clause <- clauses, let (a,b) = conditionSides (Syntax.contents clause)]
          paths = [(path ++ [index,0],input),(path ++ [index,1],output)]
            ++ [(path ++ [index,2+j],x) | (j,x) <- zip [0..] clauseExpressions]
          names = List.nub (concatMap (uncurry parameters) paths)
          variables = Map.fromList (zip names [0 ..])
          patternOf childPath expression = case Syntax.contents expression of
            Syntax.Parameter name -> pure [Pattern.Variable (variables Map.! (NamedParameter name))]
            Syntax.Free -> pure [Pattern.Variable (variables Map.! (AnonymousParameter childPath))]
            Syntax.Tuple xs -> map Pattern.Product . sequence <$> traverse (\(i,x) -> patternOf (childPath ++ [i]) x) (zip [0..] xs)
            _ | null (parameters childPath expression) -> do
                  values <- strictEvaluate childPath expression
                  if any Values.hasLogical values ||
                      (any Values.hasSymbolicRelation values && any (`elem` names) (nestedNames expression))
                    then Runtime.failure expression "Unsupported: symbolic captures need an explicit constraint context"
                    else pure (map Values.groundTerm values)
              | otherwise -> Runtime.failure expression "Unsupported: parameterized expressions beyond structural patterns"
      inputs <- patternOf (path ++ [index,0]) input
      outputs <- patternOf (path ++ [index,1]) output
      conditions <- traverse (\(j,clause) -> do
        let (a,b) = conditionSides (Syntax.contents clause)
        xs <- case Syntax.contents clause of
          Syntax.Outside _ _ | null (parameters (path ++ [index,2+2*j]) a) ->
            if any (`elem` names) (nestedNames a)
              then Runtime.failure a "Unsupported: symbolic captures need an explicit constraint context"
              else map Values.groundTerm <$> strictEvaluate (path ++ [index,2+2*j]) a
          _ -> patternOf (path ++ [index,2+2*j]) a
        ys <- patternOf (path ++ [index,3+2*j]) b
        pure [(Syntax.contents clause,x,y) | x <- xs,y <- ys]) (zip [0..] clauses)
      built <- concat <$> traverse (\(x,y,cs) -> buildAssociation row x y cs)
        [(x,y,cs) | x <- inputs,y <- outputs,cs <- sequence conditions]
      pure (Guards.construct built)

-- | Equations specialize the whole row before guards are packed. Disequality
-- is domain absence from the repeated-parameter equality relation. Finite
-- unification plus structural guard construction always terminates.
buildAssociation :: Monad m => Syntax.Located a -> Pattern.Term Value -> Pattern.Term Value
                 -> [(Syntax.Condition,Pattern.Term Value,Pattern.Term Value)] -> Evaluation m [GuardedRule]
buildAssociation node input output conditions = case Pattern.unifyWith comparison Map.empty
  [(a,b) | (Syntax.Equal _ _,a,b) <- conditions] of
    Nothing -> pure []
    Just (bindings,pending) -> do
      guards <- traverse (guardOf . specialize bindings) [(c,a,b) | (c,a,b) <- conditions, not (isEqual c)]
      let unresolved = [(Guards.unary Syntax.Unless equality,Pattern.Product [a,b]) | (a,b) <- pending]
      pure [GuardedRule (Pattern.substitute bindings input) (Pattern.substitute bindings output) (guards ++ unresolved)]
  where
    comparison a b = case Values.compareValues a b of
      ProvenEqual -> Pattern.EqualAtoms
      ProvenDifferent -> Pattern.DifferentAtoms
      Undetermined _ -> Pattern.UnknownAtoms
    isEqual (Syntax.Equal _ _) = True
    isEqual _ = False
    specialize bindings (c,a,b) = (c,Pattern.substitute bindings a,Pattern.substitute bindings b)
    equality = Values.fromRules [Pattern.rule (Pattern.Product [Pattern.Variable 0,Pattern.Variable 0]) (Pattern.Product [])]
    guardOf (Syntax.Different _ _,a,b) = pure (equality,Pattern.Product [a,b])
    guardOf (Syntax.Outside _ _,Pattern.Atom (RelationValue relation),argument) = pure (relation,argument)
    guardOf _ = Runtime.failure node "outside requires a closed relation value as its first argument"

conditionSides :: Syntax.Condition -> (Syntax.Located Syntax.Expression,Syntax.Located Syntax.Expression)
conditionSides condition = case condition of
  Syntax.Equal a b -> (a,b)
  Syntax.Different a b -> (a,b)
  Syntax.Outside a b -> (a,b)

-- A nested symbolic literal may be closed, but must not silently rebind an
-- outer parameter. Capture construction remains a separate higher-order task.
nestedNames :: Syntax.Located Syntax.Expression -> [ParameterKey]
nestedNames node = case Syntax.contents node of
  Syntax.Parameter name -> [NamedParameter name]
  Syntax.Tuple xs -> concatMap nestedNames xs
  Syntax.Relation rows -> concatMap (\row -> case Syntax.contents row of
    Syntax.Association a b -> nestedNames a ++ nestedNames b
    Syntax.ConstrainedAssociation a b cs -> nestedNames a ++ nestedNames b
      ++ concat [nestedNames x ++ nestedNames y | c <- cs,let (x,y) = conditionSides (Syntax.contents c)]) rows
  Syntax.Apply a b -> nestedNames a ++ nestedNames b
  Syntax.Unary _ x -> nestedNames x
  Syntax.Binary _ a b -> nestedNames a ++ nestedNames b
  Syntax.Restricted _ x cs -> nestedNames x
    ++ concat [nestedNames a ++ nestedNames b | c <- cs,let (a,b) = conditionSides (Syntax.contents c)]
  _ -> []

-- Collect one binder scope, stopping at nested association literals. Named
-- parameters share identity; each free is an anonymous local binder. For source
-- expressions these IDs are allocated once; for rules they remain local patterns
-- and freshen on application. Finite structural descent supplies the paths.
parameters :: [Int] -> Syntax.Located Syntax.Expression -> [ParameterKey]
parameters path node = case Syntax.contents node of
  Syntax.Parameter name -> [NamedParameter name]
  Syntax.Free -> [AnonymousParameter path]
  Syntax.Tuple xs -> concat [parameters (path ++ [index]) x | (index,x) <- zip [0..] xs]
  Syntax.Apply f x -> parameters (path ++ [0]) f ++ parameters (path ++ [1]) x
  Syntax.Unary _ x -> parameters (path ++ [0]) x
  Syntax.Restricted _ body clauses -> parameters (path ++ [0]) body
    ++ concat [parameters (path ++ [j,0]) a ++ parameters (path ++ [j,1]) b
      | (j,clause) <- zip [1..] clauses,let (a,b) = conditionSides (Syntax.contents clause)]
  Syntax.Binary _ x y -> parameters (path ++ [0]) x ++ parameters (path ++ [1]) y
  _ -> []

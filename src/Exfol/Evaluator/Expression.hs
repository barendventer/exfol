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
strictExpression source scope environment@(Environment _ _ _ _ contexts _) node = do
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
expressionAlternativesIn mode source scope environment@(Environment _ _ _ _ contexts _) node = do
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
  Syntax.Enclosing _ -> Runtime.failure node "An enclosing reference requires an enclosing association"
  Syntax.PropertyDomain property -> pure [Ready (RelationValue (PropertyRelation property True))]
  Syntax.UniqueRelation property body -> do
    -- Modifiers elaborate ordered literal rows; constructed relation values have
    -- no source order to recover. Nested modifiers share one commitment boundary.
    let collect properties childPath expression = case Syntax.contents expression of
          Syntax.UniqueRelation other inner -> collect (other:properties) (childPath ++ [0]) inner
          Syntax.Relation rows -> Just (Values.unique properties,childPath,rows)
          _ -> Nothing
    case collect [property] (path ++ [0]) body of
      Nothing -> Runtime.failure node "Ordered relation modifiers require a relation literal; use a property constraint to check an existing relation"
      Just (properties,rowPath,rows) -> do
        pieces <- traverse (uncurry (association [] rowPath)) (zip [0..] rows)
        pure [Ready (RelationValue (foldl (Guards.ordered properties) Values.empty pieces))]
  Syntax.Reduce argument -> do
    values <- evaluate 0 argument
    concat <$> traverse (Operations.reduce node) values
  Syntax.KindDomain ks -> pure [Ready (RelationValue (Values.kindDomain ks))]
  Syntax.Free -> parameter (AnonymousParameter path)
  Syntax.TagLiteral text -> pure . Ready <$> Runtime.restoreTag node text
  Syntax.Let name initializer body -> do
    initial <- lexicalExpression environment ambient (path ++ [0]) initializer
    if null initial then Runtime.failure initializer "Local binding has no result" else pure ()
    let bind branch value context = do
          let Environment bindings declared issued supply _ owned = environment
              local = Environment (Map.insert (scope ++ [name]) [branch] bindings) declared issued supply [context] owned
          if value == RelationValue Values.empty then Runtime.failure initializer "Empty local relation requires an explicit empty declaration" else pure ()
          lexicalExpression local context (path ++ [1]) body
    concat <$> traverse (\branch -> case branch of
      Pending _ _ -> Runtime.failure initializer "Undetermined local binding requires residual solving"
      Ready value -> bind branch value ambient
      Constrained value context -> bind branch value context) initial
  Syntax.Restricted name body clauses -> do
    initial <- evaluate 0 body
    foldConditions initial (zip [1..] clauses)
    where
      foldConditions branches [] = pure branches
      foldConditions branches ((index,clause):rest) = do
        refined <- concat <$> traverse (restrict name index clause) branches
        foldConditions refined rest
      restrict subject index clause branch = do
        let Environment bindings declared issued supply contexts owned = environment
            localBindings = case subject of
              Nothing -> bindings
              Just resultName -> Map.insert (scope ++ [resultName]) [branch] bindings
            local = Environment localBindings declared issued supply contexts owned
            operand offset = expressionBranchesIn PreserveResiduals source scope local ambient parameterIds (path ++ [index,offset])
            (left,right) = conditionSides (Syntax.contents clause)
        xs <- operand 0 left
        ys <- operand 1 right
        concat <$> traverse (\(x,y) -> Contexts.withOperands [x,y,branch] $ \values -> case values of
          [Ready a,Ready b,Ready output] -> case Syntax.contents clause of
            Syntax.Equal _ _ -> Contexts.constrain True a b output
            Syntax.Different _ _ -> Contexts.constrain False a b output
            Syntax.Member _ _ -> Operations.membership clause (Ready a) (Ready b) (Ready output)
            Syntax.Outside _ _ -> Operations.outside clause (Ready a) (Ready b) (Ready output)
          [Ready a,Ready b,output] -> case Syntax.contents clause of
            Syntax.Member _ _ -> Operations.membership clause (Ready a) (Ready b) output
            Syntax.Outside _ _ -> Operations.outside clause (Ready a) (Ready b) output
            condition -> do
              let equal = Values.fromRules [Pattern.rule
                    (Pattern.Product [Pattern.Variable 0,Pattern.Variable 0]) (Pattern.Product [])]
                  target = case condition of
                    Syntax.Equal _ _ -> Guards.unary Syntax.Unless equal
                    _ -> equal
              -- Refining resolved operands is useful even when the returned
              -- computation is stopped. Keep its context rather than delaying
              -- a solvable equation on every source reconstruction.
              Operations.outside clause (Ready (RelationValue target)) (Ready (Tuple [a,b])) output
          [a,b,output] -> case Syntax.contents clause of
            Syntax.Member _ _ -> Operations.membership clause a b output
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
    pieces <- traverse (uncurry (association [] path)) (zip [0..] rows)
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
      [operandValue] -> Operations.validateRelation node operandValue >> Operations.unaryAlternative node operator operandValue
      _ -> Runtime.failure node "Internal operand arity mismatch") values
  Syntax.Binary operator left right -> do
    first <- evaluate 0 left
    second <- evaluate 1 right
    concat <$> traverse (\(f,g) -> Contexts.withOperands [f,g] $ \operands -> case operands of
      [leftValue,rightValue] -> mapM_ (Operations.validateRelation node) operands >> Operations.binaryAlternative node operator leftValue rightValue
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
    lexicalExpression lexical current childPath expression = do
      let keys = Values.unique (parameters childPath expression)
      ids <- Runtime.scopedVariables childPath (length keys)
      results <- expressionBranchesIn PreserveResiduals source scope lexical current (Map.fromList (zip keys ids)) childPath expression
      attached <- concat <$> traverse (Contexts.attachContext current) results
      pure (map (Contexts.projectLocals ids) attached)
    strictEvaluate childPath expression = do
      branches <- expressionBranchesIn PreserveResiduals source scope environment ambient Map.empty childPath expression
      let retainAmbient (Constrained value context) | context == ambient = Ready value
          retainAmbient branch = Contexts.dischargeAmbient [ambient] branch
      completeValues expression (map retainAmbient branches)
    ready (Ready value) = Just value
    ready _ = Nothing
    pending work operands = Pending work (concatMap Results.alternativeDiagnostics operands)
    resolve parts =
      let Environment bindings _ _ _ _ _ = environment
          candidates = [take depth scope ++ parts | depth <- reverse [0 .. length scope]]
      in case [values | key <- candidates, Just values <- [Map.lookup key bindings]] of
        values:_ -> concat <$> traverse (Contexts.attachContext ambient) values
        [] -> Runtime.failure node ("Unbound name (forward/recursive definitions are not supported): " ++ List.intercalate "." parts)
    association parents framePath index row = do
      let (input,output,clauses) = case Syntax.contents row of
            Syntax.Association x y -> (x,y,[])
            Syntax.ConstrainedAssociation x y cs -> (x,y,cs)
          clauseExpressions = concat [[a,b] | clause <- clauses, let (a,b) = conditionSides (Syntax.contents clause)]
          paths = [(framePath ++ [index,0],input),(framePath ++ [index,1],output)]
            ++ [(framePath ++ [index,2+j],x) | (j,x) <- zip [0..] clauseExpressions]
          names = List.nub (concatMap (uncurry associationParameters) paths)
          inherited = case parents of parent:_ -> parent; [] -> Map.empty
          inputNames = associationParameters (framePath ++ [index,0]) input
          locals = filter (\name -> name `elem` inputNames || Map.notMember name inherited) names
          variables = Map.union (Map.fromList (zip locals (map Pattern.Variable [0 ..]))) (Map.map Pattern.capture inherited)
          patternOf = patternIn True (variables:parents)
          patternIn eagerCalls frames childPath expression = case Syntax.contents expression of
            Syntax.Parameter name -> reference frames (NamedParameter name) expression
            Syntax.Free -> reference frames (AnonymousParameter childPath) expression
            -- A saved parent computation must remain a computation when its
            -- source is reconstructed with resolved operands. Eagerly executing
            -- that now-closed call would erase the original refusal boundary.
            Syntax.Enclosing parent -> case frames of
              _:outer@(_:_) -> map Pattern.capture <$> patternIn False outer childPath parent
              _ -> Runtime.failure expression "An enclosing reference requires an enclosing association"
            Syntax.Tuple xs -> map Pattern.Product . sequence <$> traverse (\(i,x) -> patternIn eagerCalls frames (childPath ++ [i]) x) (zip [0..] xs)
            Syntax.Apply target argument | templateDependency expression || not eagerCalls -> do
              targets <- patternIn eagerCalls frames (childPath ++ [0]) target
              arguments <- patternIn eagerCalls frames (childPath ++ [1]) argument
              concat <$> traverse (\(callee,inputValue) -> do
                let invocation = Pattern.Invoke callee inputValue
                if eagerCalls && Pattern.isClosed invocation then do
                  branches <- Operations.evaluateTemplate expression invocation
                  let constructedValue (Ready value) = Just (Values.groundTerm value)
                      constructedValue (Constrained value context) | context == ambient = Just (Values.groundTerm value)
                      constructedValue _ = Nothing
                  case traverse constructedValue branches of
                    Just values -> pure values
                    Nothing -> pure [invocation]
                else pure [invocation]) [(f,x) | f <- targets,x <- arguments]
            Syntax.Binary op a b -> do
              xs <- patternIn eagerCalls frames (childPath ++ [0]) a
              ys <- patternIn eagerCalls frames (childPath ++ [1]) b
              fmap concat $ traverse (\(x,y) -> do
                let combined = Pattern.Combine op x y
                if Pattern.isClosed combined then do
                  (_,result) <- Runtime.tryInstantiateOutput combined
                  case result of
                    Right value -> pure [Values.groundTerm value]
                    Left (Guards.IncompleteConstruction _) -> pure [combined]
                    Left (Guards.RefutedConstruction _) -> pure []
                    Left (Guards.InvalidConstruction reason) -> Runtime.failure expression reason
                else pure [combined]) [(x,y) | x <- xs,y <- ys]
            Syntax.Relation children -> do
              relations <- traverse (uncurry (association frames childPath)) (zip [0..] children)
              let template = Pattern.Nested [Pattern.scoped a b [(RelationValue r,x) | (r,x) <- gs]
                    | relation <- relations, GuardedRule a b gs <- Guards.rules relation]
              if Pattern.isClosed template then do
                (_,constructed) <- Runtime.tryInstantiateOutput template
                case constructed of
                  Right value -> pure [Values.groundTerm value]
                  Left (Guards.IncompleteConstruction _) -> pure [template]
                  Left (Guards.RefutedConstruction _) -> pure []
                  Left (Guards.InvalidConstruction reason) -> Runtime.failure expression reason
              else pure [template]
            _ | null (associationParameters childPath expression) ->
                  map Values.groundTerm <$> strictEvaluate childPath expression
              | otherwise -> Runtime.failure expression "Unsupported: parameterized expressions beyond structural patterns"
          reference frames key expression = case frames of
            frame:_ -> case Map.lookup key frame of
              Just term -> pure [term]
              Nothing -> Runtime.failure expression "Unbound enclosing parameter"
            [] -> Runtime.failure expression "Missing association scope"
      inputs <- patternOf (framePath ++ [index,0]) input
      outputs <- patternOf (framePath ++ [index,1]) output
      conditions <- traverse (\(j,clause) -> do
        let (a,b) = conditionSides (Syntax.contents clause)
        xs <- patternOf (framePath ++ [index,2+2*j]) a
        ys <- patternOf (framePath ++ [index,3+2*j]) b
        pure [(Syntax.contents clause,x,y) | x <- xs,y <- ys]) (zip [0..] clauses)
      built <- concat <$> traverse (\(x,y,cs) -> buildAssociation row x y cs)
        [(x,y,cs) | x <- inputs,y <- outputs,cs <- sequence conditions]
      pure (Guards.construct built)

-- | Equations specialize the whole row before guards are packed. Disequality
-- is domain absence from the repeated-parameter equality relation. Finite
-- unification plus structural guard construction always terminates. Positive
-- membership uses the same complement/exclusion representation and table kernel
-- as its explicit outside/unless spelling; no extra solver search is introduced.
buildAssociation :: Monad m => Syntax.Located a -> Pattern.Term Value -> Pattern.Term Value
                 -> [(Syntax.Condition,Pattern.Term Value,Pattern.Term Value)] -> Evaluation m [GuardedRule]
buildAssociation node input output conditions = case Pattern.unifyWith comparison Map.empty
  [(a,b) | (Syntax.Equal _ _,a,b) <- conditions] of
    Nothing -> pure []
    Just (bindings,pending) -> do
      guards <- traverse (guardOf . specialize bindings) [(c,a,b) | (c,a,b) <- conditions, not (isEqual c)]
      let unresolved = [(Guards.unary Syntax.Unless equality,Pattern.Product [a,b]) | (a,b) <- pending]
          specializedInput = Pattern.substitute bindings input
          specializedOutput = Pattern.substitute bindings output
      let requirements = [(Values.kindDomain [k | k <- Values.allKinds,k /= Syntax.RelationKind],argument)
            | argument <- Values.unique (concatMap primitiveOperands [specializedInput,specializedOutput])]
      pure [GuardedRule specializedInput specializedOutput (guards ++ unresolved ++ requirements)
        | not (any Values.impossibleTerm (specializedInput : specializedOutput : map snd (guards ++ unresolved)))]
  where
    comparison = Values.matchingEquality
    isEqual (Syntax.Equal _ _) = True
    isEqual _ = False
    specialize bindings (c,a,b) = (c,Pattern.substitute bindings a,Pattern.substitute bindings b)
    equality = Values.fromRules [Pattern.rule (Pattern.Product [Pattern.Variable 0,Pattern.Variable 0]) (Pattern.Product [])]
    guardOf (Syntax.Different _ _,a,b) = pure (equality,Pattern.Product [a,b])
    guardOf (Syntax.Member _ _,argument,Pattern.Atom (RelationValue relation)) =
      let complement = case relation of
            TableRelation table -> TableRelation (Tables.unary Syntax.Unless table)
            _ -> Guards.unary Syntax.Unless relation
      in pure (complement,argument)
    guardOf (Syntax.Member _ _,_,_) = Runtime.failure node "membership requires a closed relation value as its right operand"
    guardOf (Syntax.Outside _ _,Pattern.Atom (RelationValue relation),argument) = pure (relation,argument)
    guardOf _ = Runtime.failure node "outside requires a closed relation value as its first argument"



-- Only computations in this association impose requirements here. A nested
-- relation is data; its own associations carry their local/captured conditions.
primitiveOperands :: Pattern.Term Value -> [Pattern.Term Value]
primitiveOperands term = case term of
  Pattern.Combine _ a b -> a:b:concatMap primitiveOperands [a,b]
  Pattern.Invoke a b -> a:concatMap primitiveOperands [a,b]
  Pattern.Product xs -> concatMap primitiveOperands xs
  Pattern.Capture x -> map Pattern.capture (primitiveOperands x)
  _ -> []

conditionSides :: Syntax.Condition -> (Syntax.Located Syntax.Expression,Syntax.Located Syntax.Expression)
conditionSides condition = case condition of
  Syntax.Equal a b -> (a,b)
  Syntax.Different a b -> (a,b)
  Syntax.Outside a b -> (a,b)
  Syntax.Member a b -> (a,b)

-- References inside a literal callee also require the association's scope-aware
-- compiler. Its own local binders remain encapsulated by nested construction.
templateDependency :: Syntax.Located Syntax.Expression -> Bool
templateDependency expression = case Syntax.contents expression of
  Syntax.Parameter _ -> True
  Syntax.Free -> True
  Syntax.Enclosing _ -> True
  Syntax.Tuple xs -> any templateDependency xs
  Syntax.Apply a b -> templateDependency a || templateDependency b
  Syntax.Binary _ a b -> templateDependency a || templateDependency b
  Syntax.UniqueRelation _ a -> templateDependency a
  Syntax.Reduce a -> templateDependency a
  Syntax.Unary _ a -> templateDependency a
  Syntax.Let _ a b -> templateDependency a || templateDependency b
  Syntax.Restricted _ body clauses -> templateDependency body || any
    (\clause -> let (a,b) = conditionSides (Syntax.contents clause) in templateDependency a || templateDependency b) clauses
  Syntax.Relation rows -> any (\row -> case Syntax.contents row of
    Syntax.Association a b -> templateDependency a || templateDependency b
    Syntax.ConstrainedAssociation a b cs -> templateDependency a || templateDependency b
      || any (\clause -> let (x,y) = conditionSides (Syntax.contents clause) in templateDependency x || templateDependency y) cs) rows
  _ -> False

-- A let expression owns runtime parameter scopes, but cannot hide references
-- from the association compiler. Parameterized let bodies await rule-body
-- operations; rejecting them is safer than allocating unrelated call parameters.
associationParameters :: [Int] -> Syntax.Located Syntax.Expression -> [ParameterKey]
associationParameters path node = case Syntax.contents node of
  Syntax.Let _ initializer body -> associationParameters (path ++ [0]) initializer ++ associationParameters (path ++ [1]) body
  Syntax.Tuple xs -> concat [associationParameters (path ++ [index]) x | (index,x) <- zip [0..] xs]
  Syntax.Apply f x -> associationParameters (path ++ [0]) f ++ associationParameters (path ++ [1]) x
  Syntax.UniqueRelation _ x -> associationParameters (path ++ [0]) x
  Syntax.Reduce x -> associationParameters (path ++ [0]) x
  Syntax.Unary _ x -> associationParameters (path ++ [0]) x
  Syntax.Binary _ x y -> associationParameters (path ++ [0]) x ++ associationParameters (path ++ [1]) y
  Syntax.Restricted _ body clauses -> associationParameters (path ++ [0]) body
    ++ concat [associationParameters (path ++ [j,0]) a ++ associationParameters (path ++ [j,1]) b
      | (j,clause) <- zip [1..] clauses,let (a,b) = conditionSides (Syntax.contents clause)]
  _ -> parameters path node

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
  Syntax.UniqueRelation _ x -> parameters (path ++ [0]) x
  Syntax.Reduce x -> parameters (path ++ [0]) x
  Syntax.Unary _ x -> parameters (path ++ [0]) x
  Syntax.Restricted _ body clauses -> parameters (path ++ [0]) body
    ++ concat [parameters (path ++ [j,0]) a ++ parameters (path ++ [j,1]) b
      | (j,clause) <- zip [1..] clauses,let (a,b) = conditionSides (Syntax.contents clause)]
  Syntax.Binary _ x y -> parameters (path ++ [0]) x ++ parameters (path ++ [1]) y
  _ -> []

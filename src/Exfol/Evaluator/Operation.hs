{-# LANGUAGE GADTs #-}

-- | Operations on already resolved operands. Shared by source evaluation and
-- explicit residual resumption; this module never evaluates names or effects.
module Exfol.Evaluator.Operation (reduce, evaluateTemplate, refutedRelation, validateRelation, apply, unaryAlternative, binaryAlternative, membership, outside) where

import Exfol.Evaluator.Types
import Exfol.Evaluator.Runtime (Evaluation)
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Evaluator.Context as Contexts
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Result as Results
import qualified Exfol.Evaluator.Table as Tables
import qualified Exfol.Evaluator.Reduction as Reduction
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map
import qualified Data.Maybe as Maybe

-- | A resolved nonrelation operand refutes a relation primitive's domain.
-- Pending and logical operands have not established a category mismatch.
refutedRelation :: Alternative -> Bool
refutedRelation (Ready (RelationValue _)) = False
refutedRelation (Ready (Logical _)) = False
refutedRelation (Ready _) = True
refutedRelation (Constrained value _) = refutedRelation (Ready value)
refutedRelation (Pending _ _) = False

validateRelation :: Monad m => Syntax.Located a -> Alternative -> Evaluation m ()
validateRelation _ (Ready (RelationValue _)) = pure ()
validateRelation _ (Ready (Logical _)) = pure () -- its category is not determined
validateRelation node (Constrained value _) = validateRelation node (Ready value)
validateRelation _ (Pending _ _) = pure ()
validateRelation node _ = Runtime.failure node "Expected a relation"
-- Preserve operand-domain membership in each joint branch, including when the
-- operation itself must stop. A pending operand is not yet a returned value.
relationOperands :: Monad m => [Alternative] -> ([Alternative] -> Evaluation m [Alternative]) -> Evaluation m [Alternative]
relationOperands operands action = do
  choices <- traverse require operands
  concat <$> traverse (\items -> Contexts.withOperands items action) (sequence choices)
  where
    require branch = Contexts.withOperands [branch] $ \items -> case items of
      [Ready value] -> Contexts.constrainKinds [Syntax.RelationKind] value value
      [pendingValue] -> pure [pendingValue]
      _ -> pure []

apply :: Monad m => Syntax.Located a -> Alternative -> Alternative -> Evaluation m [Alternative]
apply node target input = relationOperands [target] $ \targets -> case targets of
  [callee] -> Contexts.withOperands [callee,input] $ \operands -> case operands of
    [relation,value] -> applyRaw node relation value
    _ -> Runtime.failure node "Invalid private application arity"
  _ -> Runtime.failure node "Invalid private target arity"

applyRaw :: Monad m => Syntax.Located a -> Alternative -> Alternative -> Evaluation m [Alternative]
applyRaw node target input =
  let work = LookupComputation (Results.alternativeWork target) (Results.alternativeWork input)
  in case (target, input) of
    (Ready (RelationValue (PropertyRelation property True)), Ready value) -> Contexts.constrainProperty property value value
    (Ready (RelationValue relation@(PropertyRelation _ False)), Ready value) -> outside node (Ready (RelationValue (Guards.unary Syntax.Unless relation))) (Ready value) (Ready value)
    (Ready (RelationValue (KindRelation ks)), Ready value) -> Contexts.constrainKinds ks value value
    (Ready (RelationValue relation@(Guarded _)), Ready value) -> lookupGuarded node relation value
    (Ready (RelationValue relation), Ready value)
      | Values.hasLogical value || Values.hasLogical (RelationValue relation) || nestedInputs relation || openTemplates relation -> lookupUnrestricted node relation value
      | otherwise -> do
          outputs <- lookupConcrete relation value
          if null outputs then Runtime.recordElimination work "Input is outside the constructed relation's domain" else pure ()
          pure (map Ready outputs)
    (Ready (Logical _), Ready _) -> pure [stopped node work "Unsupported: lookup on a symbolic target needs residual constraints"]
    _ -> pure [pending work [target, input]]
nestedInputs :: Relation -> Bool
nestedInputs relation = any (\(GuardedRule input _ _) -> Pattern.hasNested input) (Guards.rules relation)

lookupUnrestricted :: Monad m => Syntax.Located a -> Relation -> Value -> Evaluation m [Alternative]
lookupUnrestricted node relation input =
  let unresolved target = stopped node
        (LookupComputation (ValueOperand (RelationValue target)) (ValueOperand input))
        "Unsupported: lookup on a symbolic input needs residual constraints"
  in case Values.asRules relation of
       Nothing -> case relation of
         TableRelation (Table True exceptions) -> do
           explicit <- lookupUnrestricted node (TableRelation (Tables.canonical False exceptions)) input
           background <- Contexts.excludeKeys (Map.keys exceptions) input
           pure (explicit ++ background)
         _ -> pure [unresolved relation]
       Just rules -> do
         let classified = [(rule, matchUnrestricted rule input) | rule <- rules]
         known <- fmap concat $ traverse (\(_,term) -> do
           (specialized,output) <- Runtime.tryInstantiateOutput term
           case output of
             Right value -> pure [Ready value]
             Left (Guards.IncompleteConstruction _) -> evaluateTemplate node specialized
             Left (Guards.RefutedConstruction _) -> pure []
             Left (Guards.InvalidConstruction reason) -> Runtime.failure node reason)
           [(rule,term) | (rule, Matches term) <- classified]
         conditional <- traverse (\rule -> do
           solved <- Contexts.solveRule rule input
           case solved of
             Nothing -> pure [unresolved (Values.fromRules [rule])]
             Just branches -> concat <$> traverse (\(output,context) -> case output of
               Right value -> pure [Contexts.makeResult value context]
               Left specialized -> do
                 results <- evaluateTemplate node specialized
                 concat <$> traverse (Contexts.attachContext context) results) branches)
           [rule | (rule,MayMatch) <- classified]
         pure (known ++ concat conditional)
unaryAlternative :: Monad m => Syntax.Located a -> Syntax.Unary -> Alternative -> Evaluation m [Alternative]
unaryAlternative node operator operand = relationOperands [operand] $ \operands -> case operands of
  [value] -> fmap pure (unaryRaw node operator value)
  _ -> Runtime.failure node "Invalid private unary arity"

unaryRaw :: Monad m => Syntax.Located a -> Syntax.Unary -> Alternative -> Evaluation m Alternative
unaryRaw node operator operand =
  let work = UnaryComputation operator (Results.alternativeWork operand)
  in case operand of
    Ready (RelationValue relation) | Guards.callBearing relation && operator /= Syntax.Converse ->
      pure (stopped node work "Undetermined domain of a call-bearing relation")
    Ready (RelationValue relation) -> case (operator, relation) of
      (_, PropertyRelation _ _) -> pure (Ready (RelationValue (Guards.unary operator relation)))
      (_, KindRelation _) -> pure (Ready (RelationValue (Guards.unary operator relation)))
      (Syntax.If, Rules rules) -> pure (Ready (RelationValue (Values.fromRules [Pattern.rule x x | rule <- rules, let (x, _) = Pattern.sides rule])))
      (Syntax.Converse, Rules rules) -> pure (Ready (RelationValue (Values.fromRules [Pattern.rule y x | rule <- rules, let (x, y) = Pattern.sides rule])))
      (_, Rules _) -> pure (Ready (RelationValue (Guards.unary operator relation)))
      (_, Guarded _) -> pure (Ready (RelationValue (Guards.unary operator relation)))
      (_, TableRelation table) -> pure (Ready (RelationValue (TableRelation (Tables.unary operator table))))
    Ready (Logical _) -> pure (stopped node work "Unsupported: relation operation on a symbolic target needs residual constraints")
    _ -> pure (pending work [operand])
binaryAlternative :: Monad m => Syntax.Located a -> Syntax.Binary -> Alternative -> Alternative -> Evaluation m [Alternative]
binaryAlternative node operator left right = relationOperands [left,right] $ \operands -> case operands of
  [first,second] -> fmap pure (binaryRaw node operator first second)
  _ -> Runtime.failure node "Invalid private binary arity"

binaryRaw :: Monad m => Syntax.Located a -> Syntax.Binary -> Alternative -> Alternative -> Evaluation m Alternative
binaryRaw node operator left right =
  let work = BinaryComputation operator (Results.alternativeWork left) (Results.alternativeWork right)
  in case (left, right) of
    (Ready (RelationValue f), Ready (RelationValue g)) -> case (f, g, operator) of
      (TableRelation first, TableRelation second, _) -> pure (Ready (RelationValue (TableRelation (Tables.binary operator first second))))
      (_, _, Syntax.Then) | any openTemplates [f,g] || any (Values.hasLogical . RelationValue) [f,g] ->
        pure (stopped node work "Undetermined composition involving nested association constructors")
      (_, _, Syntax.Then) -> case (Values.asRules f, Values.asRules g) of
        (Just fs, Just gs) -> pure (Ready (RelationValue (Values.fromRules [r | a <- fs, b <- gs, Just r <- [Pattern.compose a b]])))
        _ -> pure (Ready (RelationValue (Guards.binary operator f g)))
      _ -> pure (Ready (RelationValue (Guards.binary operator f g)))
    (Ready _, Ready _) -> pure (stopped node work "Unsupported: relation operation on a symbolic target needs residual constraints")
    _ -> pure (pending work [left, right])

openTemplates :: Relation -> Bool
openTemplates relation = any (\(GuardedRule a b gs) -> any Pattern.hasNested (a:b:map snd gs)) (Guards.rules relation)

pending :: ComputationView -> [Alternative] -> Alternative
pending work operands = Pending work (concatMap Results.alternativeDiagnostics operands)

stopped :: Syntax.Located a -> ComputationView -> String -> Alternative
stopped node work reason = Pending work [StopDiagnostic (Syntax.location node) reason]

-- Concrete lookup either fails or yields known-success values. Output-only
-- variables are unrestricted but successful; never confuse them with residuals.
lookupConcrete :: Monad m => Relation -> Value -> Evaluation m [Value]
lookupConcrete (PropertyRelation property positive) input = pure [input | Values.propertyStatus property input == Just positive]
lookupConcrete (KindRelation ks) input = pure [input | maybe False (`elem` ks) (Values.valueKind input)]
lookupConcrete (TableRelation table) input = pure (Tables.outputs table input)
lookupConcrete (Guarded _) _ = Runtime.constraintFailure "Guarded lookup must retain its context"
lookupConcrete (Rules rules) input = traverse Runtime.instantiateOutput
  (Maybe.mapMaybe (\r -> Pattern.match r (Values.groundTerm input)) rules)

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
  Just (bindings, False) -> Matches (Pattern.substitute (Map.map Values.groundTerm bindings) output)
  where
    (input, output) = Pattern.sides rule
    agreement :: Map.Map Int Value -> Value -> Value -> Maybe (Map.Map Int Value, Bool)
    agreement bindings left right = case Values.matchingEquality left right of
      Pattern.EqualAtoms -> Just (bindings, False)
      Pattern.DifferentAtoms -> Nothing
      Pattern.UnknownAtoms -> Just (bindings, True)
    matchTerm :: Map.Map Int Value -> Pattern.Term Value -> Value -> Maybe (Map.Map Int Value, Bool)
    matchTerm bindings patternTerm value = case patternTerm of
      Pattern.Invoke _ _ -> Just (bindings,True)
      Pattern.Combine _ _ _ -> Just (bindings,True)
      Pattern.Nested _ -> Just (bindings,True)
      Pattern.Capture _ -> Just (bindings,True)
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


lookupGuarded :: Monad m => Syntax.Located a -> Relation -> Value -> Evaluation m [Alternative]
lookupGuarded node relation input = concat <$> traverse lookupRule (Guards.rules relation)
  where
    work = LookupComputation (ValueOperand (RelationValue relation)) (ValueOperand input)
    lookupRule (GuardedRule left output guards) = do
      let rule = Pattern.rule left (Pattern.Product (output : map snd guards))
          exclusions = map fst guards
      solved <- Contexts.solveRule rule input
      case solved of
        Nothing -> pure [stopped node work "Undetermined guarded rule matching; refine its inputs"]
        Just branches -> concat <$> traverse (\(values,context) -> case values of
          Right (Tuple (resultValue:arguments)) -> do
            result <- foldGuards (Ready resultValue) (zip exclusions arguments)
            concat <$> traverse (Contexts.attachContext context) result
          Left (Pattern.Product (resultTerm:arguments)) -> do
            results <- evaluateTemplate node resultTerm
            argumentChoices <- traverse (evaluateTemplate node) arguments
            concat <$> traverse (\(result,guardArguments) -> do
              guardedResults <- foldTemplateGuards result (zip exclusions guardArguments)
              concat <$> traverse (Contexts.attachContext context) guardedResults)
              [(result,args) | result <- results,args <- sequence argumentChoices]
          _ -> Runtime.failure node "Invalid private packed guard result") branches
    foldTemplateGuards result [] = pure [result]
    foldTemplateGuards result ((excluded,argument):rest) = do
      branches <- Contexts.withOperands [Ready (RelationValue excluded),argument,result] $ \operands -> case operands of
        [target,value,output] -> outside node target value output
        _ -> Runtime.failure node "Invalid private template guard arity"
      concat <$> traverse (\branch -> foldTemplateGuards branch rest) branches
    foldGuards result [] = pure [result]
    foldGuards result ((excluded,argument):rest) = do
      branches <- Contexts.withOperands [Ready (RelationValue excluded),Ready argument,result] $ \operands -> case operands of
        [target,value,output] -> outside node target value output
        _ -> Runtime.failure node "Invalid private guard arity"
      concat <$> traverse (\branch -> foldGuards branch rest) branches

-- | One finite application-template layer. Each body call targets a relation
-- with no call templates of its own; otherwise the resolved call stays pending.
-- This syntactic stratification prevents self-application without a retry loop
-- or a fuel counter that could make repeated source reconstruction drift.
evaluateTemplate :: Monad m => Syntax.Located a -> Pattern.Term Value -> Evaluation m [Alternative]
evaluateTemplate node term
  | Values.impossibleTerm term = pure []
  | otherwise = case term of
      Pattern.Invoke a b -> operands [a,b] $ \values -> case values of
        [target,input] -> do
          case (target,input) of
            (Ready value,_) | not (relationOperand value) -> pure []
            (Ready value@(RelationValue relation),Ready argument) | Guards.callBearing relation -> do
              -- Keep the boundary in ordinary source: replaying a bare callee call
              -- would grant another template layer and let growing self-application
              -- change on every round trip. This association wrapper stays stable.
              let delayed = RelationValue (Values.fromRules [Pattern.rule (Pattern.Product [])
                    (Pattern.Invoke (Values.groundTerm value) (Values.groundTerm argument))])
              pure [stopped node (LookupComputation (ValueOperand delayed) (ValueOperand (Tuple [])))
                "Nested call templates require an explicitly selected evaluator"]
            _ -> apply node target input
        _ -> Runtime.failure node "Invalid private call arity"
      Pattern.Combine op a b -> operands [a,b] $ \values -> do
        case values of
          [Ready left,Ready right] | not (relationOperand left && relationOperand right) -> pure []
          [left,right] -> binaryAlternative node op left right
          _ -> Runtime.failure node "Invalid private combination arity"
      Pattern.Product xs -> operands xs $ \values -> pure [case traverse ready values of
        Just items -> Ready (Tuple items)
        Nothing -> pending (TupleComputation (map Results.alternativeWork values)) values]
      _ -> do
        (specialized,constructed) <- Runtime.tryInstantiateOutput term
        case constructed of
          Right value -> pure [Ready value]
          Left (Guards.RefutedConstruction _) -> pure []
          Left (Guards.InvalidConstruction reason) -> Runtime.failure node reason
          Left (Guards.IncompleteConstruction reason) -> pure
            [stopped node (LookupComputation (ValueOperand (RelationValue (Values.fromRules
              [Pattern.rule (Pattern.Atom (Tuple [])) specialized]))) (ValueOperand (Tuple []))) reason]
  where
    operands children action = do
      choices <- traverse (evaluateTemplate node) children
      concat <$> traverse (\items -> Contexts.withOperands items action) (sequence choices)
    relationOperand (RelationValue _) = True
    relationOperand (Logical _) = True
    relationOperand _ = False
    ready (Ready value) = Just value
    ready _ = Nothing

-- | Positive domain membership is a requirement, not a Boolean result or a
-- request to select one of the domain relation's outputs. Reuse conservative
-- complement/exclusion solving so an unproved obligation stays suspended.
membership :: Monad m => Syntax.Located a -> Alternative -> Alternative -> Alternative -> Evaluation m [Alternative]
membership node input@(Pending (UnaryComputation Syntax.Converse (ValueOperand value)) _) domain@(Ready (RelationValue (PropertyRelation property True))) output = do
  -- Converse exchanges right- and left-uniqueness. Retain the converse itself
  -- as stopped work: knowing its property does not construct its associations.
  constraints <- Contexts.constrainProperty (Values.dualProperty property) value (Tuple [])
  concat <$> traverse (\constraint -> Contexts.withOperands [constraint,output] $ \operands -> case operands of
    [_,result] -> pure [pending (OutsideComputation
      (ValueOperand (RelationValue (Guards.unary Syntax.Unless (PropertyRelation property True))))
      (Results.alternativeWork input) (Results.alternativeWork result)) [input,domain,result]]
    _ -> Runtime.failure node "Invalid private converse-property arity") constraints
membership node input domain output = do
  validateRelation node domain
  complements <- unaryAlternative node Syntax.Unless domain
  concat <$> traverse (\complement -> Contexts.withOperands [complement,input,output] $ \operands -> case operands of
    [target,value,result] -> outside node target value result
    _ -> Runtime.failure node "Invalid private membership arity") complements

-- | Exact absence guard over resolved operands. A positive conditional match
-- cannot establish universal domain membership; retain the entire absence test
-- until the remaining input information makes it decidable.
outside :: Monad m => Syntax.Located a -> Alternative -> Alternative -> Alternative -> Evaluation m [Alternative]
outside node target input output = case (target,input,output) of
  (Ready (RelationValue relation),Ready value,Ready result) -> resolved relation value result
  (Ready (RelationValue relation),Ready value,_) -> do
    guards <- resolved relation value (Tuple [])
    concat <$> traverse (\guard -> Contexts.withOperands [guard,output] $ \operands -> case operands of
      [Ready _,result] -> pure [result]
      _ -> pure [pending work operands]) guards
  _ -> pure [pending work [target,input,output]]
  where
    work = OutsideComputation (Results.alternativeWork target) (Results.alternativeWork input) (Results.alternativeWork output)
    resolved relation value result = case (equalityDomain relation,value) of
      (Just equalDomain,Tuple [a,b]) -> Contexts.constrain (not equalDomain) a b result
      _ -> case relation of
        PropertyRelation property False -> Contexts.constrainProperty property value result
        KindRelation ks -> Contexts.constrainKinds [k | k <- Values.allKinds,k `notElem` ks] value result
        TableRelation (Table background rows) | Values.hasLogical value ->
          if background then concat <$> traverse (\key -> Contexts.constrain True value key result)
            [key | (key,outputs) <- Map.toList rows,null outputs]
          else do
            excluded <- Contexts.excludeKeys (Map.keys rows) value
            concat <$> traverse (\branch -> Contexts.withOperands [branch,Ready result] $ \operands -> case operands of
              [Ready _,outputValue] -> pure [outputValue]
              _ -> pure [pending work operands]) excluded
        _ -> decide (Guards.outsideKnown relation value) result
    decide answer result = case answer of
      Just True -> pure [Ready result]
      Just False -> do
        Runtime.recordElimination work "Excluded input: the guarded relation has a successful output here"
        pure []
      Nothing -> pure [stopped node work "Undetermined domain exclusion; refine its inputs"]

-- | Recognize only the exact equality domain or its constructed complement.
-- The result concerns domain membership, independent of the relation's outputs.
-- Keeping this structural recognizer separate also bounds GHC's pattern checker.
equalityDomain :: Relation -> Maybe Bool
equalityDomain relation | equality relation = Just True
equalityDomain (Guarded [GuardedRule (Pattern.Variable i) (Pattern.Variable j) [(excluded,Pattern.Variable k)]])
  | i == j && j == k && equality excluded = Just False
equalityDomain _ = Nothing

equality :: Relation -> Bool
equality (Rules [rule]) = case fst (Pattern.sides rule) of
  Pattern.Product [Pattern.Variable x,Pattern.Variable y] -> x == y
  _ -> False
equality _ = False


-- | Optional normalization of symbolic request data. Relation application is
-- supplied to the reducer so its finite execution policy is separate from the
-- ordinary bounded lookup engine and the language's relation constructors.
reduce :: Monad m => Syntax.Located a -> Alternative -> Evaluation m [Alternative]
reduce node = Reduction.reduce (apply node) node

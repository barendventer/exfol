{-# LANGUAGE GADTs #-}

-- | Operations on already resolved operands. Shared by source evaluation and
-- explicit residual resumption; this module never evaluates names or effects.
module Exfol.Evaluator.Operation (validateRelation, apply, unaryAlternative, binaryAlternative, outside) where

import Exfol.Evaluator.Types
import Exfol.Evaluator.Runtime (Evaluation)
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Evaluator.Context as Contexts
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Result as Results
import qualified Exfol.Evaluator.Table as Tables
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map
import qualified Data.Maybe as Maybe

validateRelation :: Monad m => Syntax.Located a -> Alternative -> Evaluation m ()
validateRelation _ (Ready (RelationValue _)) = pure ()
validateRelation _ (Ready (Logical _)) = pure () -- its category is not determined
validateRelation node (Constrained value _) = validateRelation node (Ready value)
validateRelation _ (Pending _ _) = pure ()
validateRelation node _ = Runtime.failure node "Expected a relation"
apply :: Monad m => Syntax.Located a -> Alternative -> Alternative -> Evaluation m [Alternative]
apply node target input =
  let work = LookupComputation (Results.alternativeWork target) (Results.alternativeWork input)
  in case (target, input) of
    (Ready (RelationValue relation@(Guarded _)), Ready value) -> lookupGuarded node relation value
    (Ready (RelationValue relation), Ready value)
      | Values.hasLogical value -> lookupUnrestricted node relation value
      | Values.hasSymbolicRelation value -> pure [stopped node work "Unsupported: equality of symbolic relations as inputs"]
      | otherwise -> do
          outputs <- lookupConcrete relation value
          if null outputs then Runtime.recordElimination work "Input is outside the constructed relation's domain" else pure ()
          pure (map Ready outputs)
    (Ready (Logical _), Ready _) -> pure [stopped node work "Unsupported: lookup on a symbolic target needs residual constraints"]
    _ -> pure [pending work [target, input]]
lookupUnrestricted :: Monad m => Syntax.Located a -> Relation -> Value -> Evaluation m [Alternative]
lookupUnrestricted node relation input =
  let unresolved target = stopped node
        (LookupComputation (ValueOperand (RelationValue target)) (ValueOperand input))
        "Unsupported: lookup on a symbolic input needs residual constraints"
  in if Values.hasSymbolicRelation input then pure [unresolved relation]
     else case Values.asRules relation of
       Nothing -> case relation of
         TableRelation (Table True exceptions) -> do
           explicit <- lookupUnrestricted node (TableRelation (Tables.canonical False exceptions)) input
           background <- Contexts.excludeKeys (Map.keys exceptions) input
           pure (explicit ++ background)
         _ -> pure [unresolved relation]
       Just rules -> do
         let classified = [(rule, matchUnrestricted rule input) | rule <- rules]
         known <- traverse Runtime.instantiateOutput [term | (_, Matches term) <- classified]
         conditional <- traverse (\rule -> do
           solved <- Contexts.solveRule rule input
           pure $ case solved of
             Nothing -> [unresolved (Values.fromRules [rule])]
             Just branches -> [Contexts.makeResult value context | ([value],context) <- branches])
           [rule | (rule,MayMatch) <- classified]
         pure (map Ready known ++ concat conditional)
unaryAlternative :: Monad m => Syntax.Located a -> Syntax.Unary -> Alternative -> Evaluation m Alternative
unaryAlternative node operator operand =
  let work = UnaryComputation operator (Results.alternativeWork operand)
  in case operand of
    Ready (RelationValue relation) -> case (operator, relation) of
      (Syntax.If, Rules rules) -> pure (Ready (RelationValue (Values.fromRules [Pattern.rule x x | rule <- rules, let (x, _) = Pattern.sides rule])))
      (Syntax.Converse, Rules rules) -> pure (Ready (RelationValue (Values.fromRules [Pattern.rule y x | rule <- rules, let (x, y) = Pattern.sides rule])))
      (_, Rules _) -> pure (Ready (RelationValue (Guards.unary operator relation)))
      (_, Guarded _) -> pure (Ready (RelationValue (Guards.unary operator relation)))
      (_, TableRelation table) -> pure (Ready (RelationValue (TableRelation (Tables.unary operator table))))
    Ready (Logical _) -> pure (stopped node work "Unsupported: relation operation on a symbolic target needs residual constraints")
    _ -> pure (pending work [operand])
binaryAlternative :: Monad m => Syntax.Located a -> Syntax.Binary -> Alternative -> Alternative -> Evaluation m Alternative
binaryAlternative node operator left right =
  let work = BinaryComputation operator (Results.alternativeWork left) (Results.alternativeWork right)
  in case (left, right) of
    (Ready (RelationValue f), Ready (RelationValue g)) -> case (f, g, operator) of
      (TableRelation first, TableRelation second, _) -> pure (Ready (RelationValue (TableRelation (Tables.binary operator first second))))
      (_, _, Syntax.Then) -> case (Values.asRules f, Values.asRules g) of
        (Just fs, Just gs) -> pure (Ready (RelationValue (Values.fromRules [r | a <- fs, b <- gs, Just r <- [Pattern.compose a b]])))
        _ -> pure (Ready (RelationValue (Guards.binary operator f g)))
      _ -> pure (Ready (RelationValue (Guards.binary operator f g)))
    (Ready _, Ready _) -> pure (stopped node work "Unsupported: relation operation on a symbolic target needs residual constraints")
    _ -> pure (pending work [left, right])

pending :: ComputationView -> [Alternative] -> Alternative
pending work operands = Pending work (concatMap Results.alternativeDiagnostics operands)

stopped :: Syntax.Located a -> ComputationView -> String -> Alternative
stopped node work reason = Pending work [StopDiagnostic (Syntax.location node) reason]

-- Concrete lookup either fails or yields known-success values. Output-only
-- variables are unrestricted but successful; never confuse them with residuals.
lookupConcrete :: Monad m => Relation -> Value -> Evaluation m [Value]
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
    agreement bindings left right = case Values.compareValues left right of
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
          [Tuple (resultValue:arguments)] -> do
            result <- foldGuards (Ready resultValue) (zip exclusions arguments)
            concat <$> traverse (Contexts.attachContext context) result
          _ -> Runtime.failure node "Invalid private packed guard result") branches
    foldGuards result [] = pure [result]
    foldGuards result ((excluded,argument):rest) = do
      branches <- Contexts.withOperands [Ready (RelationValue excluded),Ready argument,result] $ \operands -> case operands of
        [target,value,output] -> outside node target value output
        _ -> Runtime.failure node "Invalid private guard arity"
      concat <$> traverse (\branch -> foldGuards branch rest) branches

-- | Exact absence guard over resolved operands. A positive conditional match
-- cannot establish universal domain membership; retain the entire absence test
-- until the remaining input information makes it decidable.
outside :: Monad m => Syntax.Located a -> Alternative -> Alternative -> Alternative -> Evaluation m [Alternative]
outside node target input output = case (target,input,output) of
  (Ready (RelationValue (Rules [rule])),Ready (Tuple [a,b]),Ready result)
    | Pattern.Product [Pattern.Variable x,Pattern.Variable y] <- fst (Pattern.sides rule), x == y ->
        Contexts.constrain False a b result
  (Ready (RelationValue (TableRelation (Table background rows))),Ready value,Ready result)
    | Values.hasLogical value -> if background
      then concat <$> traverse (\key -> Contexts.constrain True value key result)
        [key | (key,outputs) <- Map.toList rows,null outputs]
      else do
        excluded <- Contexts.excludeKeys (Map.keys rows) value
        concat <$> traverse (\branch -> Contexts.withOperands [branch,Ready result] $ \operands -> case operands of
          [Ready _,outputValue] -> pure [outputValue]
          _ -> pure [pending work operands]) excluded
  (Ready (RelationValue relation),Ready value,Ready result) -> case Guards.outsideKnown relation value of
    Just True -> pure [Ready result]
    Just False -> do
      Runtime.recordElimination work "Excluded input: the guarded relation has a successful output here"
      pure []
    Nothing -> pure [stopped node work "Undetermined domain exclusion; refine its inputs"]
  _ -> pure [pending work [target,input,output]]
  where work = OutsideComputation (Results.alternativeWork target) (Results.alternativeWork input) (Results.alternativeWork output)

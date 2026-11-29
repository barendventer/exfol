{-# LANGUAGE GADTs #-}

-- | Terminating scoped constraint conversion and branch refinement.
-- Solved contexts preserve complete joint alternatives; witnesses never replace
-- roots. This layer specializes data but never executes or retries source work.
module Exfol.Evaluator.Context
  ( noRefinements, constrainProperty, constrainKinds, constrain, solveRule, excludeKeys, attachContext
  , withOperandsTagged, withOperands, projectLocals, dischargeAmbient, makeResult ) where

import Exfol.Evaluator.Types
import Exfol.Evaluator.Runtime (Evaluation)
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Result as Results
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Syntax as Syntax
import qualified Exfol.Constraint as Constraint
import qualified Exfol.Pattern as Pattern
import qualified Data.Map.Strict as Map
import qualified Data.Maybe as Maybe
import qualified Exfol.Evaluator.Table as Tables

noRefinements :: Refinements
noRefinements = Refinements Map.empty [] [] []

-- | One finite equation or disequality, preserving the entire symbolic output.
-- Uses the existing occurs-checked solver; undecided atom comparisons stay pending.
constrain :: Monad m => Bool -> Value -> Value -> Value -> Evaluation m [Alternative]
constrain equality left right output = do
  solved <- solveContext ids bundle
  case solved of
    Just [] -> Runtime.recordElimination work (if equality then "Structural equations are inconsistent" else "Excluded input: equality contradicts the required disequality")
    _ -> pure ()
  pure $ case solved of
    Just branches -> [makeResult value context | ([value],context) <- branches]
    Nothing -> [Pending work []]
  where
    ids = Results.workVariables (TupleComputation (map ValueOperand [left,right,output]))
    bundle = Constraint.build $ do
      variables <- traverse (const Constraint.fresh) ids
      let term = scopedValue (Map.fromList (zip ids variables))
      pure ([Constraint.tuple (map Constraint.parameter variables), Constraint.tuple [term output]],
        (if equality then Constraint.equal else Constraint.different) (term left) (term right))
    same = Values.fromRules [Pattern.rule
      (Pattern.Product [Pattern.Variable 0,Pattern.Variable 0]) (Pattern.Product [])]
    work = OutsideComputation
      (ValueOperand (RelationValue (if equality then Guards.unary Syntax.Unless same else same)))
      (ValueOperand (Tuple [left,right])) (ValueOperand output)

-- Build one scoped joint equation. Local binders and caller variables are
-- distinct; roots preserve caller identity positionally and retain the output.
solveRule :: Monad m => Pattern.Rule Value -> Value -> Evaluation m (Maybe [(Either (Pattern.Term Value) Value, Refinements)])
solveRule rule input = case Pattern.firstOrder left of
  Nothing -> pure Nothing
  Just finiteInput -> do
      solved <- solveContext callerIds (context finiteInput)
      result <- case solved of
        Nothing -> pure Nothing
        Just branches -> do
          constructed <- fmap concat $ traverse (\(values,refinements) -> do
            (specialized,output) <- Runtime.tryInstantiateOutput (Pattern.substitute
              (Map.fromList (zip locals (map Values.groundTerm values))) right)
            case output of
              Right value -> pure [(Right (refineValue refinements value),refinements)]
              Left (Guards.IncompleteConstruction _) -> pure [(Left (Pattern.mapAtoms (refineValue refinements) specialized),refinements)]
              Left (Guards.RefutedConstruction _) -> pure []
              Left (Guards.InvalidConstruction reason) -> Runtime.constraintFailure reason) branches
          pure (Just constructed)
      case result of
        Just [] -> Runtime.recordElimination (LookupComputation (ValueOperand (RelationValue (Values.fromRules [rule]))) (ValueOperand input))
          "Structural equations are inconsistent (including repeated-parameter or occurs-check conflicts)"
        _ -> pure ()
      pure result
  where
    (left,right) = Pattern.sides rule
    locals = Values.unique (Pattern.variableIds left ++ Pattern.variableIds right)
    callerIds = Values.unique (concatMap Values.logicalIds (input : Pattern.atoms left ++ Pattern.atoms right))
    context finiteInput = Constraint.build $ do
      callerVariables <- traverse (const Constraint.fresh) callerIds
      localVariables <- traverse (const Constraint.fresh) locals
      let caller = Map.fromList (zip callerIds callerVariables)
          local = Map.fromList (zip locals localVariables)
          valueTerm = scopedValue caller
          patternTerm term = case term of
            Pattern.FirstVariable n -> Constraint.parameter (local Map.! n)
            Pattern.FirstProduct xs -> Constraint.tuple (map patternTerm xs)
            Pattern.FirstAtom value -> valueTerm value
      pure ([Constraint.tuple (map Constraint.parameter callerVariables),
        Constraint.tuple (map Constraint.parameter localVariables)],
        Constraint.equal (patternTerm finiteInput) (valueTerm input))

-- Exclude the finite exception keys from an identity background. This is the
-- exact domain condition, not a request to rerun an overlay or choose a witness.
excludeKeys :: Monad m => [Value] -> Value -> Evaluation m [Alternative]
excludeKeys keys input = do
  let ids = Values.unique (concatMap Values.logicalIds (input:keys))
      bundle = Constraint.build $ do
        variables <- traverse (const Constraint.fresh) ids
        let term = scopedValue (Map.fromList (zip ids variables))
        pure ([Constraint.tuple (map Constraint.parameter variables), Constraint.tuple [term input]],
          Constraint.outsideFiniteDomain (map term keys) (term input))
  solved <- solveContext ids bundle
  case solved of
    Just branches -> pure [makeResult value context | ([value],context) <- branches]
    Nothing -> pure [pendingContext (Context [] [(input,key) | key <- keys] [] []) (ValueOperand input) []]

-- Tuples and session variables stay structural. Relation values with captures
-- remain opaque to this first-order solver; the decoded capture dependency check
-- below extends its occurs check, and undecided comparisons remain residual.
scopedValue :: Map.Map Int (Constraint.Variable s) -> Value -> Constraint.Term s Value
scopedValue variables value = case value of
  Logical n -> Constraint.parameter (variables Map.! n)
  Tuple xs -> Constraint.tuple (map (scopedValue variables) xs)
  _ -> Constraint.atom value

-- Decode solved contexts, retaining original caller IDs wherever possible.
-- Unresolved local/output parameters receive fresh session IDs exactly once.
-- Unknown atom obligations remain stopped work rather than being dropped.
solveContext :: Monad m => [Int] -> Constraint.Bundle Value -> Evaluation m (Maybe [([Value], Refinements)])
solveContext callerIds context =
  let branches = Constraint.solutionBranches (Constraint.simplifyWith compareAtoms context)
  in if all ((== Constraint.Satisfiable) . fst) branches
       then Just . Maybe.catMaybes <$> traverse (decode . Constraint.inspect . snd) branches else pure Nothing
  where
    compareAtoms a b = case Values.matchingEquality a b of
      Pattern.EqualAtoms -> Constraint.EqualAtoms
      Pattern.DifferentAtoms -> Constraint.DifferentAtoms
      Pattern.UnknownAtoms -> Constraint.UnknownAtoms
    decode (Constraint.BundleView [Constraint.TupleView callers, Constraint.TupleView values] (Constraint.ConjunctionView constraints)) = do
      exclusions <- case traverse disequality constraints of
        Just pairs -> pure pairs
        Nothing -> Runtime.constraintFailure "Proved context contains unsupported residual obligations"
      let existing = Map.fromListWith min [(n, original) | (original,Constraint.ParameterView n) <- zip callerIds callers]
          ids = Values.unique (concatMap variables (callers ++ values ++ concat [[x,y] | (x,y) <- exclusions]))
          missing = filter (`Map.notMember` existing) ids
      allocated <- Runtime.allocateVariables (length missing)
      let names = Map.union existing (Map.fromList (zip missing allocated))
          value term = case term of
            Constraint.ParameterView n -> Logical (names Map.! n)
            Constraint.AtomView atom -> atom
            Constraint.TupleView xs -> Tuple (map value xs)
          bindings = Map.fromList [(original, specialized) | (original,term) <- zip callerIds callers,
            let specialized = value term, specialized /= Logical original]
      pure $ if acyclic bindings
        then Just (map value values, Refinements bindings (Values.unique [(value x,value y) | (x,y) <- exclusions]) [] [])
        else Nothing
    decode _ = Runtime.constraintFailure "Invalid private solved-context root layout"
    disequality (Constraint.DisequalityView x y) = Just (x,y)
    disequality _ = Nothing
    variables term = case term of
      Constraint.ParameterView n -> [n]
      Constraint.AtomView _ -> []
      Constraint.TupleView xs -> concatMap variables xs

makeResult :: Value -> Refinements -> Alternative
makeResult value context@(Refinements bindings exclusions kinds properties)
  | Map.null bindings && null exclusions && null kinds && null properties = Ready value
  | otherwise = Constrained value context

asContext :: Refinements -> Context
asContext (Refinements bindings exclusions kinds properties) = Context (Map.toAscList bindings) exclusions kinds properties

contextOf :: Alternative -> Context
contextOf (Constrained _ context) = asContext context
contextOf (Pending (RefinedComputation bindings exclusions kinds properties _) _) = Context bindings exclusions kinds properties
contextOf _ = Context [] [] [] []

pendingContext :: Context -> ComputationView -> [StopDiagnostic] -> Alternative
pendingContext (Context [] [] [] []) work diagnostics = Pending work diagnostics
pendingContext (Context bindings exclusions kinds properties) work diagnostics =
  let context = Refinements (Map.fromList bindings) exclusions kinds properties
      -- Concrete unproved checks are computations, not satisfiable refinements.
      -- Move them out of the context once, specializing both work and guards.
      unresolved = [(refineValue context value,property) | (value,property) <- properties, case refineValue context value of Logical _ -> True; _ -> False]
      concrete = [(refineValue context value,property) | (value,property) <- properties, case refineValue context value of Logical _ -> False; _ -> True]
      specialized = simplifyPropertyWork (refineWork context work)
      guarded = foldr addProperty specialized (Values.unique concrete)
      retained = Context bindings exclusions kinds unresolved
  in case retained of
    Context [] [] [] [] -> Pending guarded diagnostics
    _ -> Pending (RefinedComputation bindings exclusions kinds unresolved guarded) diagnostics
  where
    addProperty (value,property) child
      | containsProperty value property child = child
      | otherwise = OutsideComputation (ValueOperand (RelationValue (PropertyRelation property False))) (ValueOperand value) child
    containsProperty value property (OutsideComputation (ValueOperand (RelationValue (PropertyRelation other False))) (ValueOperand argument) child) =
      (property == other && value == argument) || containsProperty value property child
    containsProperty value property (OutsideComputation _ _ child) = containsProperty value property child
    containsProperty _ _ _ = False

-- Substitution can discharge a formerly symbolic equality or domain guard.
-- Only proved absence is removed; no unknown property is treated as success.
simplifyPropertyWork :: ComputationView -> ComputationView
simplifyPropertyWork (OutsideComputation target input output) =
  let child = simplifyPropertyWork output
  in case (target,input) of
    (ValueOperand (RelationValue relation),ValueOperand value)
      | Guards.outsideKnown relation value == Just True -> child
    _ -> OutsideComputation target input child
simplifyPropertyWork work = work

-- | The structural solver sees relation captures as opaque data. Its decoded
-- substitutions must also pass an occurs check through those captures. A finite
-- dependency DFS rejects cycles before any recursive refinement is applied.
acyclic :: Map.Map Int Value -> Bool
acyclic bindings = all (visit []) (Map.keys bindings)
  where
    visit stack n | n `elem` stack = False
                  | otherwise = maybe True (all (visit (n:stack)) . Values.logicalIds) (Map.lookup n bindings)

-- Solved substitutions have passed both the structural and capture occurs checks.
refineValue :: Refinements -> Value -> Value
refineValue context@(Refinements bindings _ _ _) value = case value of
  Logical n -> maybe value (refineValue context) (Map.lookup n bindings)
  Tuple xs -> Tuple (map (refineValue context) xs)
  RelationValue relation -> RelationValue $ case relation of
    PropertyRelation property positive -> PropertyRelation property positive
    KindRelation ks -> Values.kindDomain ks
    TableRelation (Table background rows) -> tableToRelation background rows
    Rules rows -> Values.fromRules [Pattern.rule (term a) (term b) | row <- rows,let (a,b) = Pattern.sides row]
    Guarded rows -> Guards.construct [GuardedRule (term a) (term b) [(nested r,term x) | (r,x) <- gs] | GuardedRule a b gs <- rows]
  _ -> value
  where
    term = Pattern.mapAtoms (refineValue context)
    nested r = case refineValue context (RelationValue r) of RelationValue result -> result; _ -> r
    tableToRelation background rows = TableRelation (Tables.canonical background
      (Map.fromListWith (++) [(refineValue context a,map (refineValue context) bs) | (a,bs) <- Map.toList rows]))

refineWork :: Refinements -> ComputationView -> ComputationView
refineWork context work = case work of
  RefinedComputation _ _ _ _ child -> refineWork context child
  ValueOperand value -> ValueOperand (refineValue context value)
  OutsideComputation target input output -> OutsideComputation (refineWork context target) (refineWork context input) (refineWork context output)
  LookupComputation target input -> LookupComputation (refineWork context target) (refineWork context input)
  ReduceComputation x -> ReduceComputation (refineWork context x)
  TupleComputation xs -> TupleComputation (map (refineWork context) xs)
  UnaryComputation op child -> UnaryComputation op (refineWork context child)
  BinaryComputation op left right -> BinaryComputation op (refineWork context left) (refineWork context right)

-- Conjoin contexts from a finite operand product before consuming its values.
-- Branches never update the environment or another alternative's constraints.
mergeContexts :: Monad m => [Context] -> Evaluation m (Either Context [Refinements])
mergeContexts contexts
  | null equations && null exclusions && null kinds && null properties = pure (Right [noRefinements])
  | otherwise = do
      result <- solveContext ids bundle
      case result of
        Just branches -> do
          let checked = [answer | (_,context) <- branches, Just answer <- [normalizeProperties context kinds properties]]
              proved = [context | (Just True,context) <- checked]
              unknown = [context | (Nothing,context) <- checked]
          if not (null unknown) then pure (Left (case (unknown,proved) of
            ([context],[]) -> asContext context
            _ -> combined))
          else do
            if null proved then Runtime.recordElimination
              (RefinedComputation bindings exclusions kinds properties (ValueOperand (Tuple [])))
              "Joint refinements have no compatible assignment" else pure ()
            pure (Right proved)
        Nothing -> pure (Left combined)
  where
    bindings = concat [bs | Context bs _ _ _ <- contexts]
    equations = [(Logical n,value) | (n,value) <- bindings]
    exclusions = concat [pairs | Context _ pairs _ _ <- contexts]
    kinds = concat [ks | Context _ _ ks _ <- contexts]
    properties = Values.unique (concat [ps | Context _ _ _ ps <- contexts])
    combined = Context bindings exclusions kinds properties
    ids = Results.workVariables (TupleComputation ([ValueOperand value | (a,b) <- equations ++ exclusions, value <- [a,b]]
      ++ [ValueOperand value | (value,_) <- kinds ++ [(v,[]) | (v,_) <- properties]]))
    bundle = Constraint.build $ do
      variables <- traverse (const Constraint.fresh) ids
      let names = Map.fromList (zip ids variables)
          term = scopedValue names
      pure ([Constraint.tuple (map Constraint.parameter variables), Constraint.tuple []],
        Constraint.allOf ([Constraint.equal (term a) (term b) | (a,b) <- equations]
          ++ [Constraint.different (term a) (term b) | (a,b) <- exclusions]))

-- | Restrict an outer constructor without choosing any payload or association.
-- The context merger intersects masks after scoped equality substitution.
constrainKinds :: Monad m => [Syntax.ValueKind] -> Value -> Value -> Evaluation m [Alternative]
constrainKinds ks value output = attachContext (Refinements Map.empty [] [(value,Values.unique ks)] []) (Ready output)

-- Finite mask intersection plus bounded witness validation. Witnesses prove
-- existence only and are never substituted into the symbolic solution space.
-- Boolean-only masks have a complete finite enumeration; other masks may remain
-- undecided if the finite candidate search does not establish a witness.
normalizeKinds :: Refinements -> [(Value,[Syntax.ValueKind])] -> Maybe (Maybe Bool,Refinements)
normalizeKinds context@(Refinements _ _ _ properties) [] | null properties = Just (Just True,context)
normalizeKinds context@(Refinements bindings exclusions _ properties) restrictions = do
  masks <- foldl combine (Just Map.empty) restrictions
  let retained = [(Logical n,ks) | (n,ks) <- Map.toAscList masks,ks /= Values.allKinds]
      result = Refinements bindings exclusions retained properties
      ids = Values.unique (Map.keys masks ++ concat [Values.logicalIds a ++ Values.logicalIds b | (a,b) <- exclusions])
      -- Every candidate is constructed data. No source effect, evaluator call,
      -- or fresh nominal symbol is performed during this proof search.
      count = 1 + length ids + sum [size a + size b | (a,b) <- exclusions]
      choices n = concatMap (candidates count) (Map.findWithDefault Values.allKinds n masks)
      assignments = sequence [map ((,) n) (choices n) | n <- ids]
      decisions = [map (\(a,b) -> Values.matchingEquality (refineValue witness a) (refineValue witness b)) exclusions
        | assignment <- assignments, let witness = Refinements (Map.fromList assignment) [] [] []]
      witnessed = (null exclusions && null properties) || any (\assignment ->
        let witness = Refinements (Map.fromList assignment) [] [] []
        in all (\(a,b) -> Values.matchingEquality (refineValue witness a) (refineValue witness b) == Pattern.DifferentAtoms) exclusions
          && all (\(value,property) -> Values.propertyStatus property (refineValue witness value) == Just True) properties) assignments
      finite = all (== [Syntax.BooleanKind]) [Map.findWithDefault Values.allKinds n masks | n <- ids]
      refuted = finite && all (elem Pattern.EqualAtoms) decisions
  pure (if witnessed then Just True else if refuted then Just False else Nothing,result)
  where
    combine accumulated (value,ks) = do
      masks <- accumulated
      case refineValue context value of
        Logical n -> let allowed = [k | k <- Values.unique ks,k `elem` Map.findWithDefault Values.allKinds n masks]
                     in if null allowed then Nothing else Just (Map.insert n allowed masks)
        known -> if maybe False (`elem` ks) (Values.valueKind known) then Just masks else Nothing
    size value = 1 + case value of
      Tuple xs -> sum (map size xs)
      _ -> 0
    candidates count kind = case kind of
      Syntax.BooleanKind -> [Boolean False,Boolean True]
      Syntax.IntegerKind -> [Integer n | n <- [0..toInteger count]]
      Syntax.TextKind -> [Text (replicate n 'x') | n <- [0..count]]
      Syntax.TupleKind -> [Tuple (replicate n (Tuple [])) | n <- [0..count]]
      Syntax.RelationKind -> [RelationValue (Values.fromRules [Pattern.rule (Pattern.Atom (Integer n)) (Pattern.Atom (Integer n))]) | n <- [0..toInteger count]]
      -- Tag-only existence without exclusions is immediate. For disequalities,
      -- absent supplied tag witnesses, remain conservative rather than allocate.
      Syntax.TagKind -> []

attachContext :: Monad m => Refinements -> Alternative -> Evaluation m [Alternative]
attachContext incoming branch = do
  merged <- mergeContexts [asContext incoming,contextOf branch]
  pure $ case merged of
    Left context -> [pendingContext context (Results.alternativeWork branch) (Results.alternativeDiagnostics branch)]
    Right contexts -> [case branch of
      Ready value -> makeResult (refineValue context value) context
      Constrained value _ -> makeResult (refineValue context value) context
      Pending work diagnostics -> pendingContext (asContext context) (refineWork context work) diagnostics
      | context <- contexts]

withOperands :: Monad m => [Alternative] -> ([Alternative] -> Evaluation m [Alternative]) -> Evaluation m [Alternative]
withOperands operands action = map snd <$> withOperandsTagged operands
  (\values -> map (\result -> ((),result)) <$> action values)

-- | Carry interpreter bookkeeping outside semantic values and saved work while
-- preserving every branch context. The tag never participates in constraints.
withOperandsTagged :: Monad m => [Alternative] -> ([Alternative] -> Evaluation m [(b,Alternative)]) -> Evaluation m [(b,Alternative)]
withOperandsTagged operands action = do
  merged <- mergeContexts (map contextOf operands)
  case merged of
    Left (Context bindings exclusions kinds properties)
      | any (\(value,_) -> case value of Logical _ -> False; _ -> True) properties -> do
          -- Structural equations can still refine operands while a concrete
          -- property proof is outstanding. Reattach the obligation to every
          -- result, so this cannot promote an unproved branch to success.
          let refinements = Refinements (Map.fromList bindings) exclusions kinds properties
              specialize branch = case branch of
                Ready value -> Ready (refineValue refinements value)
                Constrained value _ -> Ready (refineValue refinements value)
                Pending work diagnostics -> Pending (refineWork refinements work) diagnostics
          results <- action (map specialize operands)
          concat <$> traverse (attachTagged refinements) results
    Left context -> do
      -- Force the existing operation to construct stopped work, preserving its
      -- operation/operands. No lookup or table operation runs in this path.
      let blocked = case operands of
            first:rest -> Pending (Results.alternativeWork first) (Results.alternativeDiagnostics first) : map plain rest
            [] -> []
          plain (Constrained value _) = Ready value
          plain branch = branch
      results <- action blocked
      pure [(tag,pendingContext context (Results.alternativeWork result) (Results.alternativeDiagnostics result)) | (tag,result) <- results]
    Right contexts -> concat <$> traverse (\context -> do
      let plain branch = case branch of
            Ready value -> Ready (refineValue context value)
            Constrained value _ -> Ready (refineValue context value)
            Pending work diagnostics -> Pending (refineWork context work) diagnostics
      results <- action (map plain operands)
      concat <$> traverse (attachTagged context) results) contexts
  where
    attachTagged context (tag,result) = map (\branch -> (tag,branch)) <$> attachContext context result

-- Expression-local input names do not escape as bindings. Solved substitutions
-- already specialize roots, so their defining equations can be existentially
-- hidden. Retain disequalities (and stopped work) rather than guess a projection.
projectLocals :: [Int] -> Alternative -> Alternative
projectLocals locals (Constrained value (Refinements bindings exclusions kinds properties)) =
  makeResult value (Refinements (foldr Map.delete bindings locals) exclusions kinds properties)
projectLocals _ branch = branch

dischargeAmbient :: [Refinements] -> Alternative -> Alternative
dischargeAmbient contexts branch@(Constrained value context@(Refinements _ exclusions kinds properties))
  | context `elem` contexts && ((null exclusions && null kinds && null properties) || not (Values.hasLogical value)) = Ready value
  | otherwise = branch
dischargeAmbient _ branch = branch

-- | Positive relation-property requirements share the ordinary joint context.
-- They imply relation membership without selecting any associations.
constrainProperty :: Monad m => Syntax.RelationProperty -> Value -> Value -> Evaluation m [Alternative]
constrainProperty property value output = case (value,Values.propertyStatus property value) of
  (Logical _,_) -> attachContext
    (Refinements Map.empty [] [(value,[Syntax.RelationKind])] [(value,property)]) (Ready output)
  (_,Just True) -> pure [Ready output]
  (_,Just False) -> pure []
  (_,Nothing) -> pure [Pending (OutsideComputation
    (ValueOperand (RelationValue (PropertyRelation property False)))
    (ValueOperand value) (ValueOperand output)) []]

-- Finite substitution and property checks, followed by the existing bounded
-- witness search. Witness relations must satisfy every property; arbitrary
-- candidate assignments never stand in for constrained values.
normalizeProperties :: Refinements -> [(Value,[Syntax.ValueKind])] -> [(Value,Syntax.RelationProperty)] -> Maybe (Maybe Bool,Refinements)
normalizeProperties context kinds properties = do
  let specialized = Values.unique [(refineValue context value,property) | (value,property) <- properties]
  if any (\(value,property) -> Values.propertyStatus property value == Just False) specialized then Nothing else pure ()
  let retained = [(value,property) | (value,property) <- specialized,Values.propertyStatus property value /= Just True]
      undecided = any (\(value,_) -> case value of Logical _ -> False; _ -> True) retained
      Refinements bindings exclusions _ _ = context
      base = Refinements bindings exclusions [] retained
  (proof,result) <- normalizeKinds base (kinds ++ [(value,[Syntax.RelationKind]) | (value,_) <- retained])
  pure (if undecided then Nothing else proof,result)

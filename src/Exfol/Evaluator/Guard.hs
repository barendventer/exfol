{-# LANGUAGE GADTs #-}

-- | Finite guarded association construction. Exclusions reference already
-- constructed relations, not deferred operator expressions. Normalizing a
-- temporary product keeps input, output, and guards in one binder scope.
module Exfol.Evaluator.Guard
  ( ordered, rules, construct, MaterializationFailure (..), callBearing, materialize, unary, binary, existence, outsideKnown ) where

import Exfol.Evaluator.Types
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Table as Tables
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map

-- | Incomplete construction retains the original lookup. Malformed scopes are
-- errors; refuted primitive domains produce no outputs.
data MaterializationFailure where
  IncompleteConstruction :: String -> MaterializationFailure
  RefutedConstruction :: String -> MaterializationFailure
  InvalidConstruction :: String -> MaterializationFailure

-- | Structural construction only: local binders remain local and parent
-- references are specialized. No rule body or source effect executes here.
materialize :: Map.Map Int Value -> Pattern.Term Value -> Either MaterializationFailure Value
materialize variables term
  | Values.impossibleTerm term = Left (RefutedConstruction "Primitive operand is outside its relation domain")
  | otherwise = case term of
      Pattern.Variable n -> maybe (Left (InvalidConstruction "Invalid local parameter reference")) Right (Map.lookup n variables)
      Pattern.Atom value -> Right value
      Pattern.Product xs -> Tuple <$> traverse (materialize variables) xs
      Pattern.Capture _ -> Left (InvalidConstruction "Dangling enclosing association reference")
      Pattern.Invoke _ _ -> Left (IncompleteConstruction "Parameterized application requires bounded template evaluation")
      Pattern.Combine op a b -> do
        left <- materialize variables a
        right <- materialize variables b
        case (left,right) of
          (RelationValue first,RelationValue second) -> RelationValue <$> combine op first second
          (Logical _,_) -> Left (IncompleteConstruction "Undetermined combination operand")
          (_,Logical _) -> Left (IncompleteConstruction "Undetermined combination operand")
          _ -> Left (RefutedConstruction "Expected a relation in a parameterized combination")
      Pattern.Nested rows -> RelationValue . construct . concat <$> traverse survivingRow rows
  where
    -- A failed captured computation eliminates its association, not the
    -- surrounding relation value. An unresolved computation still suspends it.
    survivingRow scopedRow = case row scopedRow of
      Left (RefutedConstruction _) -> Right []
      Left reason -> Left reason
      Right association -> Right [association]
    close = Pattern.closeParentM (fmap Values.groundTerm . materialize variables)
    row scopedRow = do
      let (input,output,guards) = Pattern.scopedSides scopedRow
      left <- close input
      right <- close output
      exclusions <- traverse (\(target,argument) -> case target of
        RelationValue relation -> (,) relation <$> close argument
        _ -> Left (InvalidConstruction "A nested exclusion must reference a constructed relation")) guards
      pure (GuardedRule left right exclusions)

-- | Call-bearing relations cannot be treated as ordinary input-domain patterns:
-- their output computation may fail. Opaque returned relation values are data.
callBearing :: Relation -> Bool
callBearing (PropertyRelation _ _) = False
callBearing (KindRelation _) = False
callBearing relation = any (\(GuardedRule a b gs) -> any Pattern.hasCalls (a:b:map snd gs)
  || any (callBearing . fst) gs) (rules relation)

-- Finite relation construction only: this never applies a represented rule body.
-- Unsupported scoped intermediates stay undecided, as in ordinary composition.
combine :: Syntax.Binary -> Relation -> Relation -> Either MaterializationFailure Relation
combine operator first second = case (first,second,operator) of
  (TableRelation a,TableRelation b,_) -> Right (TableRelation (Tables.binary operator a b))
  (_,_,Syntax.Then) | any open [first,second] ->
    Left (IncompleteConstruction "Undetermined composition involving scoped operands")
  (_,_,Syntax.Then) -> case (Values.asRules first,Values.asRules second) of
    (Just a,Just b) -> Right (Values.fromRules [r | x <- a,y <- b,Just r <- [Pattern.compose x y]])
    _ -> Right (binary operator first second)
  _ -> Right (binary operator first second)
  where
    open relation = Values.hasLogical (RelationValue relation) || any
      (\(GuardedRule a b gs) -> any Pattern.hasNested (a:b:map snd gs)) (rules relation)

pack :: Pattern.Term Value -> Pattern.Term Value -> [(Relation,Pattern.Term Value)] -> GuardedRule
pack input output guards = case Pattern.sides (Pattern.rule input (Pattern.Product (output : map snd guards))) of
  (normalizedInput, Pattern.Product (normalizedOutput:arguments)) ->
    GuardedRule normalizedInput normalizedOutput (zip (map fst guards) arguments)
  _ -> error "Pattern.rule must preserve a constructed nonempty product"

unpack :: GuardedRule -> (Pattern.Term Value,Pattern.Term Value,[(Relation,Pattern.Term Value)])
unpack (GuardedRule input output guards) = (input,output,guards)

rules :: Relation -> [GuardedRule]
rules (PropertyRelation property positive) = [pack variable variable [(PropertyRelation property (not positive),variable)]]
  where variable = Pattern.Variable 0
rules (KindRelation ks) = [pack variable variable [(Values.kindDomain [k | k <- Values.allKinds,k `notElem` ks],variable)]]
  where variable = Pattern.Variable 0
rules (Guarded associations) = associations
rules (Rules associations) = [pack input output [] | rule <- associations, let (input,output) = Pattern.sides rule]
rules (TableRelation (Table True rows)) | Map.null rows = [pack (Pattern.Variable 0) (Pattern.Variable 0) []]
rules (TableRelation (Table background rows)) =
  [pack (Values.groundTerm input) (Values.groundTerm output) [] | (input,outputs) <- Map.toList rows, output <- outputs]
  ++ [pack (Pattern.Variable 0) (Pattern.Variable 0)
       [(TableRelation (Tables.canonical False (Map.map (const [Tuple []]) rows)),Pattern.Variable 0)] | background]

-- | Delete exclusions proved irrelevant and branches proved impossible. A
-- remaining exclusion is exact relational data, never assumed satisfied.
construct :: [GuardedRule] -> Relation
construct associations
  | all (null . guardsOf) surviving = Values.fromRules
      [Pattern.rule input output | association <- surviving, let (input,output,_) = unpack association]
  | otherwise = Guarded (Values.unique surviving)
  where
    surviving = [pack (Values.normalizeTerm input) (Values.normalizeTerm output) (Values.unique [(r,Values.normalizeTerm x) | (r,x) <- guards]) | association <- associations,
      let (input,output,rawGuards) = unpack association,
      let original = mergeKindGuards rawGuards,
      not (any Values.impossibleTerm (map Values.normalizeTerm (input:output:map snd original))),
      not (any (\(relation,argument) -> covers relation argument) original),
      let guards = [(relation,argument) | (relation,argument) <- original, outsideTerm relation argument /= Just True]]
    guardsOf association = let (_,_,guards) = unpack association in guards

-- Domain exclusions of the same outer kind mask conjoin by set union.
-- This also detects contradictory memberships without enumerating their values.
mergeKindGuards :: [(Relation,Pattern.Term Value)] -> [(Relation,Pattern.Term Value)]
mergeKindGuards guards = Values.unique (ordinary ++ [(Values.kindDomain ks,argument) | (argument,ks) <- Map.toAscList masks])
  where
    ordinary = [(relation,argument) | (relation,argument) <- guards,case relation of KindRelation _ -> False; _ -> True]
    masks = Map.fromListWith (\a b -> Values.unique (a ++ b)) [(argument,ks) | (KindRelation ks,argument) <- guards]

-- A successful syntactic match against rigid parameter markers establishes
-- coverage for every assignment. Failed rigid matching does not disprove it.
-- A target with captured logical variables is not rigid: its numeric IDs may
-- coincide with formal markers, and a match cannot establish universal coverage.
covers :: Relation -> Pattern.Term Value -> Bool
covers relation _ | callBearing relation || Values.hasLogical (RelationValue relation) = False
covers relation term = case relation of
  Rules associations -> any (\rule -> case Pattern.match rule (rigid term) of Just _ -> True; Nothing -> False) associations
  TableRelation (Table True rows) | Map.null rows -> True
  _ -> outsideTerm relation term == Just False
  where
    rigid (Pattern.Variable identifier) = Pattern.Atom (Logical identifier)
    rigid (Pattern.Product children) = Pattern.Product (map rigid children)
    rigid (Pattern.Atom value) = Values.groundTerm value
    rigid other = other

outsideTerm :: Relation -> Pattern.Term Value -> Maybe Bool
outsideTerm (TableRelation (Table False rows)) _ | Map.null rows = Just True
outsideTerm relation term = case ground term of
  Just value -> outsideKnown relation value
  Nothing -> Nothing

ground :: Pattern.Term Value -> Maybe Value
ground (Pattern.Variable _) = Nothing
ground (Pattern.Atom value) = Just value
ground (Pattern.Product children) = Tuple <$> traverse ground children
ground term@(Pattern.Nested _) | Pattern.isClosed term = either (const Nothing) Just (materialize Map.empty term)
ground (Pattern.Nested _) = Nothing
ground (Pattern.Capture _) = Nothing
ground (Pattern.Invoke _ _) = Nothing
ground term@(Pattern.Combine _ _ _) | Pattern.isClosed term = either (const Nothing) Just (materialize Map.empty term)
ground (Pattern.Combine _ _ _) = Nothing

-- | Decide concrete domain absence by finite rule matching and structural
-- descent into exclusions. Unknown caller variables are deliberately not guessed;
-- closed symbolic relation values compare literally without interpreting them.
-- A nested exclusion always refers to an older, smaller constructed value.
outsideKnown :: Relation -> Value -> Maybe Bool
outsideKnown (PropertyRelation property positive) value = fmap (if positive then not else id) (Values.propertyStatus property value)
outsideKnown (KindRelation ks) value = (`notElem` ks) <$> Values.valueKind value
outsideKnown relation _ | callBearing relation || Values.hasLogical (RelationValue relation) = Nothing
outsideKnown _ value | Values.hasLogical value = Nothing
outsideKnown (TableRelation table) value = Just (null (Tables.outputs table value))
outsideKnown relation value
  | any (== Just True) matches = Just False
  | all (== Just False) matches = Just True
  | otherwise = Nothing
  where
    matches = map match (rules relation)
    match (GuardedRule input _ _) | Pattern.hasNested input = Nothing
    match (GuardedRule input output guards) = case Pattern.match
      (Pattern.rule input (Pattern.Product (output : map snd guards))) (Values.groundTerm value) of
      Nothing -> Just False
      Just (Pattern.Product (_:arguments)) -> conjunction (zipWith outsideTerm (map fst guards) arguments)
      _ -> Nothing
    conjunction results | Just False `elem` results = Just False
                        | all (== Just True) results = Just True
                        | otherwise = Nothing

unary :: Syntax.Unary -> Relation -> Relation
unary Syntax.Unless (PropertyRelation property positive) = PropertyRelation property (not positive)
unary _ relation@(PropertyRelation _ _) = relation
unary Syntax.Unless (KindRelation ks) = Values.kindDomain [k | k <- Values.allKinds,k `notElem` ks]
unary _ relation@(KindRelation _) = relation
unary Syntax.Unless relation = construct [pack variable variable [(relation,variable)]]
  where variable = Pattern.Variable 0
unary operator relation = construct [case operator of
    Syntax.If -> pack input input guards
    Syntax.Converse -> pack output input guards
  | association <- rules relation, let (input,output,guards) = unpack association]

binary :: Syntax.Binary -> Relation -> Relation -> Relation
binary Syntax.Else first second = construct (rules first ++
  [pack input output (guards ++ [(first,input)]) | association <- rules second, let (input,output,guards) = unpack association])
binary Syntax.Then first second = construct [composed | left <- rules first, right <- rules second, Just composed <- [compose left right]]

compose :: GuardedRule -> GuardedRule -> Maybe GuardedRule
compose left right = do
  let (input,middle,guards) = unpack left
      (next,output,otherGuards) = unpack right
      offset = 1 + maximum (-1 : concatMap Pattern.variableIds (input : middle : map snd guards))
      fresh = Pattern.rename (+offset)
  (bindings,[]) <- Pattern.unifyWith compareAtoms Map.empty [(middle,fresh next)]
  let substitute = Pattern.substitute bindings
  pure (pack (substitute input) (substitute (fresh output))
    ([(relation,substitute term) | (relation,term) <- guards]
      ++ [(relation,substitute (fresh term)) | (relation,term) <- otherGuards]))
  where
    compareAtoms a b = if a == b then Pattern.EqualAtoms else Pattern.DifferentAtoms

-- | A finite witness search proves existence only when every guard is checked.
-- Failure to find a witness is unknown, never emptiness. The candidates do not
-- replace binders in the stored association or become returned lookup results.
existence :: Relation -> Maybe Bool
existence (PropertyRelation _ _) = Just True
existence (KindRelation ks) = Just (not (null ks))
existence (TableRelation (Table background rows)) = Just (background || any (not . null) (Map.elems rows))
existence relation@(Rules associations)
  | not (callBearing relation) = Just (not (null associations))
  | otherwise = witnessedExistence relation (rules relation)
existence relation@(Guarded associations) = witnessedExistence relation associations

witnessedExistence :: Relation -> [GuardedRule] -> Maybe Bool
witnessedExistence relation associations
  | null associations = Just False
  | any witnessed associations = Just True
  | otherwise = Nothing
  where
    candidates = [RelationValue Values.identity, Integer 0, Boolean False, Tuple [], Tuple (replicate (1 + maximum (0 : arities relation)) (Integer 0))]
      ++ atoms relation ++ instances relation ++ concatMap embedded (atoms relation)
    -- Candidate operands from finite callees can establish a nonempty domain
    -- for output mapping without enumerating arbitrary programs or assignments.
    embedded (RelationValue nested) = atoms nested ++ instances nested ++ concatMap embedded (atoms nested)
    embedded (Tuple xs) = concatMap embedded xs
    embedded _ = []
    witnessed association =
      let (input,output,guards) = unpack association
          ids = Values.unique (concatMap Pattern.variableIds (input : output : map snd guards))
          assignments = [Map.fromList [(n,Values.groundTerm value) | n <- ids] | value <- candidates]
            ++ [Map.fromList [(n,Values.groundTerm (Tuple (replicate (n+1) (Integer 0)))) | n <- ids]]
          works substitution = case (witnessValues (Pattern.substitute substitution input), witnessValues (Pattern.substitute substitution output)) of
            (Just inputs,Just outputs) | not (null inputs) && not (null outputs) ->
              all (\(guard,term) -> case witnessValues (Pattern.substitute substitution term) of
                Just arguments -> any (\argument -> outsideKnown guard argument == Just True) arguments
                Nothing -> False) guards
            _ -> False
      in any works assignments
    arities (PropertyRelation _ _) = []
    arities (KindRelation _) = []
    arities (TableRelation (Table _ rows)) = concatMap valueArities (Map.keys rows ++ concat (Map.elems rows))
    arities (Rules rs) = concat [termArities a ++ termArities b | r <- rs, let (a,b) = Pattern.sides r]
    arities (Guarded rs) = concat [concatMap termArities (a:b:map snd gs) ++ concatMap (arities . fst) gs | GuardedRule a b gs <- rs]
    termArities (Pattern.Product xs) = length xs : concatMap termArities xs
    termArities (Pattern.Atom value) = valueArities value
    termArities _ = []
    valueArities (Tuple xs) = length xs : concatMap valueArities xs
    valueArities _ = []
    instances target = [value | association <- rules target, let (input,_,_) = unpack association,
      let substitution = Map.fromList [(n,Pattern.Atom (Integer 0)) | n <- Pattern.variableIds input],
      Just value <- [ground (Pattern.substitute substitution input)]]
      ++ case target of
        Guarded associations' -> concat [instances nested | GuardedRule _ _ guards <- associations', (nested,_) <- guards]
        _ -> []
    atoms (PropertyRelation _ _) = []
    atoms (KindRelation _) = []
    atoms (TableRelation (Table _ rows)) = Map.keys rows ++ concat (Map.elems rows)
    atoms (Rules rs) = concat [termAtoms a ++ termAtoms b | r <- rs, let (a,b) = Pattern.sides r]
    atoms (Guarded rs) = concat [concatMap termAtoms (a:b:map snd gs) ++ concatMap (atoms . fst) gs | GuardedRule a b gs <- rs]
    termAtoms = Pattern.atoms

-- Finite witness evaluation, never a normal result evaluator. Calls may only
-- inspect call-free ground relations, and unknown output locals remain unknown.
-- No chosen witness is substituted into the actual symbolic solution space.
witnessValues :: Pattern.Term Value -> Maybe [Value]
witnessValues term = case term of
  Pattern.Invoke a b -> do
    targets <- witnessValues a
    arguments <- witnessValues b
    concat <$> traverse (uncurry invoke) [(f,x) | f <- targets,x <- arguments]
  Pattern.Product xs -> map Tuple . sequence <$> traverse witnessValues xs
  Pattern.Combine op a b -> do
    first <- witnessValues a
    second <- witnessValues b
    traverse (\(x,y) -> either (const Nothing) Just
      (materialize Map.empty (Pattern.Combine op (Values.groundTerm x) (Values.groundTerm y)))) [(x,y) | x <- first,y <- second]
  _ -> fmap pure (ground term)
  where
    invoke (RelationValue relation) argument
      | not (callBearing relation) && not (Values.hasLogical (RelationValue relation)) && not (Values.hasLogical argument) = case relation of
          PropertyRelation property positive -> case Values.propertyStatus property argument of
            Just answer -> Just [argument | answer == positive]
            Nothing -> Nothing
          KindRelation ks -> Just [argument | maybe False (`elem` ks) (Values.valueKind argument)]
          TableRelation table -> Just (Tables.outputs table argument)
          _ -> concat <$> traverse (\(GuardedRule input output guards) ->
            case Pattern.match (Pattern.rule input (Pattern.Product (output:map snd guards))) (Values.groundTerm argument) of
              Nothing -> Nothing
              Just (Pattern.Product (result:arguments)) -> do
                value <- ground result
                values <- traverse ground arguments
                if and [outsideKnown guard x == Just True | ((guard,_),x) <- zip guards values]
                  then Just [value] else Nothing
              _ -> Nothing) (rules relation)
    invoke _ _ = Nothing

-- | Append one constructed source row with exclusions against earlier surviving
-- rows. Each row remains a relation: multiplicity within it is preserved.
-- Calls with undecided domains remain guards, never evidence of absence.
-- The fold consumes finite source rows; exclusions refer only to older values.
ordered :: [Syntax.RelationProperty] -> Relation -> Relation -> Relation
ordered properties previous next = construct (rules previous ++
  [GuardedRule input output (guards ++ restrictions input output)
  | GuardedRule input output guards <- rules next])
  where
    restrictions input output =
      [(previous,input) | Syntax.Functional `elem` properties]
      ++ [(unary Syntax.Converse previous,output) | Syntax.Injective `elem` properties]

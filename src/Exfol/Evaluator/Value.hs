{-# LANGUAGE GADTs #-}

-- | Value inspection, rule/table conversion, and explicitly separated
-- representation and diagnostic equality. This layer has no allocation or solver
-- state and does not execute source expressions.
module Exfol.Evaluator.Value
  ( inspectValue, renderConstrainedValue, renderContextValue, equalRepresentations
  , matchingEquality, equalResultSets, applyEqualityPolicy, compareValues, compareResults
  , groundTerm, asTable, hasLogical, hasSymbolicRelation
  , valueSize, propertyStatus, propertySource, dualProperty, valueKind, kindDomain, kindSource, positiveDomain, renderExclusion, allKinds, asRules, fromRules, impossibleTerm, normalizeTerm, unique, empty, inspectTerm
  , identity, renderValue, renderWithVariables, logicalIds, renderError ) where

import Exfol.Evaluator.Types
import qualified Exfol.Evaluator.Table as Tables
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax
import qualified Data.List as List
import qualified Data.Char as Char
import qualified Numeric
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.UUID.Types as UUID
import qualified Exfol.Core as Core

inspectTerm :: Pattern.Term Value -> TermView
inspectTerm term = case term of
  Pattern.Variable v -> ParameterTerm v
  Pattern.Atom value -> if hasLogical value then CapturedValueTerm value else GroundTerm value
  Pattern.Product xs -> TupleTerms (map inspectTerm xs)
  Pattern.Invoke a b -> ApplicationTerms (inspectTerm a) (inspectTerm b)
  Pattern.Combine op a b -> CombinedTerms op (inspectTerm a) (inspectTerm b)
  Pattern.Capture x -> EnclosingTerm (inspectTerm x)
  Pattern.Nested rows -> NestedRelationTerms [(inspectTerm a,inspectTerm b,[(r,inspectTerm x) | (r,x) <- gs]) | row <- rows,let (a,b,gs) = Pattern.scopedSides row]

-- | Inspect evaluated data. Symbolic rules retain their finite patterns and
-- locally bound parameters; they contain no suspended composition operators.
inspectValue :: Value -> ValueView
inspectValue value = case value of
  Boolean boolean -> BooleanValue boolean
  Integer number -> IntegerValue number
  Text text -> TextValue text
  Tag uuid -> TagValue uuid
  Tuple elements -> TupleValues elements
  Logical identifier -> LogicalVariable identifier
  RelationValue (PropertyRelation property positive) -> PropertyDomainValue property positive
  RelationValue (KindRelation ks) -> KindDomainValue ks
  RelationValue (Guarded rules) -> GuardedRules
    [(inspectTerm input, inspectTerm output, [(RelationValue relation,inspectTerm term) | (relation,term) <- guards])
    | GuardedRule input output guards <- rules]
  RelationValue (Rules rules) -> SymbolicRules [(inspectTerm x, inspectTerm y) | r <- rules, let (x, y) = Pattern.sides r]
  RelationValue (TableRelation (Table diagonal table)) -> RelationTable diagonal (Map.toAscList table)

-- | Display a constrained value without calling its parameters unrestricted.
-- Its joint restrictions are inspected/rendered separately.
renderConstrainedValue :: ConstrainedResult -> String
renderConstrainedValue (ConstrainedResult value _) = renderContextValue value

renderContextValue :: Value -> String
renderContextValue (Logical n) = "?v" ++ show n
renderContextValue (Tuple xs) = "[" ++ List.intercalate ", " (map renderContextValue xs) ++ "]"
renderContextValue value = renderValue value

-- | Equality of the stored value representations, without interpreting symbolic
-- expressions or invoking a semantic prover. Rules already have canonical local
-- parameter names, and tables are already normalized by construction. Logical
-- IDs must belong to the same evaluation session; they are not nominal tags.
-- Diagnostic provenance and source spelling are not part of a value.
equalRepresentations :: Value -> Value -> Bool
equalRepresentations = (==)

-- | Ordinary association matching compares closed data representations, never
-- interpreted function behavior. Logical variables are still solver parameters:
-- unequal IDs alone cannot disprove a possible unification. Relation-local
-- binders live inside closed atoms and are already alpha-canonicalized.
-- Structural descent and finite representation comparison always terminate.
matchingEquality :: Value -> Value -> Pattern.AtomEquality
matchingEquality left right
  | equalRepresentations left right = Pattern.EqualAtoms
  | hasLogical left || hasLogical right = Pattern.UnknownAtoms
  | otherwise = Pattern.DifferentAtoms

-- | Representation equality of complete result sets, ignoring ordering and
-- duplicate representations. This is the comparison used by bare @assert@.
-- A mismatch does not claim the represented computations are semantically unequal.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> let Right p = Parser.parseProgram "assertions" "assert { 1 => 2; 1 => 2 } == { 1 => 2 }"
-- >>> fmap (const "checked") (evaluateProgram p)
-- Right "checked"
--
-- Output-emptiness assertions instead test absence of outputs:
--
-- >>> let Right q = Parser.parseProgram "empty" "assert empty { 1 => 2 }(3)"
-- >>> fmap (const "checked") (evaluateProgram q)
-- Right "checked"
equalResultSets :: [Value] -> [Value] -> Bool
equalResultSets first second = unique first == unique second

-- | Left rejects and Right accepts, preserving the original proof status and
-- reason on either path. In particular Right (Undetermined reason) is not true.
applyEqualityPolicy :: EqualityPolicy -> EqualityResult -> Either EqualityResult EqualityResult
applyEqualityPolicy policy result = case result of
  ProvenEqual -> Right result
  ProvenDifferent -> Left result
  Undetermined _ -> case policy of
    RequireProof -> Left result
    PermitUnprovable -> Right result

-- | Diagnostic partial semantic equality for the implemented fragment. This is
-- separate from the representation comparison used by bare assertions. Ground
-- canonical tables without nested symbolic relations have exact extensional
-- equality. Identical normalized symbolic rules
-- prove equality, but differing rules need not denote different relations.
-- Unknowns are never unified or instantiated by comparison.
compareValues :: Value -> Value -> EqualityResult
compareValues left right | left == right = ProvenEqual
compareValues left right = case (left, right) of
  (Logical x, Logical y) | x == y -> ProvenEqual
  (Logical _, _) -> unknownVariable
  (_, Logical _) -> unknownVariable
  (Boolean x, Boolean y) -> concrete (x == y)
  (Integer x, Integer y) -> concrete (x == y)
  (Text x, Text y) -> concrete (x == y)
  (Tag x, Tag y) -> concrete (x == y)
  (Tuple xs, Tuple ys)
    | length xs /= length ys -> ProvenDifferent
    | otherwise -> allComparisons (zipWith compareValues xs ys)
  (RelationValue (TableRelation (Table a xs)), RelationValue (TableRelation (Table b ys)))
    | hasSymbolicRelation left || hasSymbolicRelation right ->
        Undetermined "semantic equality of tables containing symbolic relations is not implemented"
    | otherwise -> concrete (a == b && xs == ys)
  (RelationValue (Rules xs), RelationValue (Rules ys))
    | xs == ys -> ProvenEqual
    | otherwise -> Undetermined "semantic equality of differing symbolic rule sets is not implemented"
  (RelationValue (Rules rows), RelationValue (TableRelation (Table False table)))
    | Map.null table && all (\row -> let (a,b) = Pattern.sides row in not (Pattern.hasCalls a || Pattern.hasCalls b)) rows -> ProvenDifferent
  (RelationValue (TableRelation (Table False table)), RelationValue (Rules rows))
    | Map.null table && all (\row -> let (a,b) = Pattern.sides row in not (Pattern.hasCalls a || Pattern.hasCalls b)) rows -> ProvenDifferent
  (RelationValue _, RelationValue _) -> Undetermined "semantic equality across symbolic and table representations is not implemented"
  _ -> ProvenDifferent
  where
    concrete True = ProvenEqual
    concrete False = ProvenDifferent
    unknownVariable = Undetermined "equality depends on unresolved logical variables"

-- | Compare complete alternative sets, without choosing one favorable pair.
-- A provably unmatched member disproves equality; otherwise every member on both
-- sides needs a proven equal counterpart. Uncertain membership remains unproved.
-- Equality assertions separately require each operand to have a successful result.
compareResults :: [Value] -> [Value] -> EqualityResult
compareResults first second = allComparisons
  (map (coveredBy second) first ++ map (coveredBy first) second)
  where
    coveredBy candidates value =
      let comparisons = map (compareValues value) candidates
      in if ProvenEqual `elem` comparisons then ProvenEqual
         else case [reason | Undetermined reason <- comparisons] of
           reason:_ -> Undetermined reason
           [] -> ProvenDifferent

-- A definite disagreement takes precedence over uncertainty in another field.
allComparisons :: [EqualityResult] -> EqualityResult
allComparisons comparisons
  | ProvenDifferent `elem` comparisons = ProvenDifferent
  | otherwise = case [reason | Undetermined reason <- comparisons] of
      reason:_ -> Undetermined reason
      [] -> ProvenEqual

groundTerm :: Value -> Pattern.Term Value
groundTerm (Tuple xs) = Pattern.Product (map groundTerm xs)
groundTerm value = Pattern.Atom value

asTable :: Relation -> Maybe Table
asTable (TableRelation table) = Just table
asTable (Rules _) = Nothing
asTable (Guarded _) = Nothing
asTable (KindRelation _) = Nothing
asTable (PropertyRelation _ _) = Nothing

-- | Session variables inside captures count; association-local binders do not.
hasLogical :: Value -> Bool
hasLogical = not . null . logicalIds

logicalIds :: Value -> [Int]
logicalIds value = case value of
  Logical n -> [n]
  Tuple xs -> concatMap logicalIds xs
  RelationValue (TableRelation (Table _ table)) -> concatMap logicalIds (Map.keys table ++ concat (Map.elems table))
  RelationValue (Rules rows) -> concat [concatMap logicalIds (Pattern.atoms a ++ Pattern.atoms b) | row <- rows,let (a,b) = Pattern.sides row]
  RelationValue (Guarded rows) -> concat [concatMap logicalIds (Pattern.atoms a ++ Pattern.atoms b ++ concat [RelationValue r:Pattern.atoms x | (r,x) <- gs]) | GuardedRule a b gs <- rows]
  _ -> []


hasSymbolicRelation :: Value -> Bool
hasSymbolicRelation (RelationValue (Rules _)) = True
hasSymbolicRelation (RelationValue (Guarded _)) = True
hasSymbolicRelation (Tuple xs) = any hasSymbolicRelation xs
hasSymbolicRelation (RelationValue (TableRelation (Table _ table))) = any hasSymbolicRelation (Map.keys table ++ concat (Map.elems table))
hasSymbolicRelation _ = False

-- Convert the exact table fragment when no negative exceptions are necessary.
asRules :: Relation -> Maybe [Pattern.Rule Value]
asRules (Guarded _) = Nothing
asRules (KindRelation _) = Nothing
asRules (PropertyRelation _ _) = Nothing
asRules (Rules rules) = Just rules
asRules (TableRelation (Table diagonal table))
  | not diagonal = Just [Pattern.rule (groundTerm x) (groundTerm y) | (x, ys) <- Map.toList table, y <- ys]
  | Map.null table = Just [Pattern.rule (Pattern.Variable 0) (Pattern.Variable 0)]
  | otherwise = Nothing

fromRules :: [Pattern.Rule Value] -> Relation
fromRules original
  | Just rows <- traverse groundRow rules = TableRelation (Tables.canonical False (Map.fromListWith (++) rows))
  | all (== identityRule) rules = identity
  | otherwise = Rules (unique rules)
  where
    rules = [Pattern.rule x y | r <- original, let (a,b) = Pattern.sides r,
      let x = normalizeTerm a, let y = normalizeTerm b, not (impossibleTerm x || impossibleTerm y)]
    identityRule = Pattern.rule (Pattern.Variable 0) (Pattern.Variable 0)
    groundRow r = do
      let (x, y) = Pattern.sides r
      input <- groundValue x
      output <- groundValue y
      pure (input, [output])
    groundValue term = case term of
      Pattern.Atom value | not (hasLogical value) -> Just value
      Pattern.Atom _ -> Nothing
      Pattern.Product xs -> Tuple <$> traverse groundValue xs
      Pattern.Variable _ -> Nothing
      Pattern.Invoke _ _ -> Nothing
      Pattern.Combine _ _ _ -> Nothing
      Pattern.Nested _ -> Nothing
      Pattern.Capture _ -> Nothing

-- | A finite structural refutation of primitive domains. An unknown operand
-- remains unknown. Nested relation construction itself always produces data,
-- even when every association inside it has been eliminated.
impossibleTerm :: Pattern.Term Value -> Bool
impossibleTerm term = case term of
  Pattern.Combine _ a b -> any nonrelation [a,b] || any impossibleTerm [a,b]
  Pattern.Invoke a b -> nonrelation a || any impossibleTerm [a,b]
  Pattern.Product xs -> any impossibleTerm xs
  Pattern.Capture x -> impossibleTerm x
  _ -> False
  where
    nonrelation (Pattern.Atom (RelationValue _)) = False
    nonrelation (Pattern.Atom (Logical _)) = False
    nonrelation (Pattern.Atom _) = True
    nonrelation (Pattern.Product _) = True
    nonrelation (Pattern.Capture x) = nonrelation x
    nonrelation _ = False

-- | Nested constructors are ordinary unordered, duplicate-free relation data.
-- Normalize below binders as well as at the outer relation boundary. This is
-- finite structural canonicalization, not execution or semantic simplification.
normalizeTerm :: Pattern.Term Value -> Pattern.Term Value
normalizeTerm term = case term of
  Pattern.Product xs -> Pattern.Product (map normalizeTerm xs)
  Pattern.Invoke a b -> Pattern.Invoke (normalizeTerm a) (normalizeTerm b)
  Pattern.Combine op a b -> Pattern.Combine op (normalizeTerm a) (normalizeTerm b)
  Pattern.Capture x -> Pattern.capture (normalizeTerm x)
  Pattern.Nested rows -> Pattern.Nested (unique [Pattern.scoped x y guards
    | row <- rows, let (a,b,gs) = Pattern.scopedSides row,
      let x = normalizeTerm a, let y = normalizeTerm b,
      let guards = unique [(r,normalizeTerm argument) | (r,argument) <- gs],
      not (any impossibleTerm (x:y:map snd guards))])
  _ -> term

renderTerm :: (Int -> String) -> Int -> Pattern.Term Value -> String
renderTerm names depth term = case term of
  Pattern.Variable v -> "?p" ++ (if depth == 0 then "" else show depth ++ "_") ++ show v
  Pattern.Atom value -> renderValueAt names (depth+1) value
  Pattern.Product xs -> "[" ++ List.intercalate ", " (map (renderTerm names depth) xs) ++ "]"
  Pattern.Invoke a b -> "(" ++ renderTerm names depth a ++ ")(" ++ renderTerm names depth b ++ ")"
  Pattern.Combine op a b -> "(" ++ renderTerm names depth a ++ (case op of Syntax.Then -> " then "; Syntax.Else -> " else ") ++ renderTerm names depth b ++ ")"
  Pattern.Capture parent -> "^(" ++ renderTerm names (depth-1) parent ++ ")"
  Pattern.Nested rows -> "{ " ++ List.intercalate "; "
    [renderTerm names (depth+1) a ++ " => " ++ renderTerm names (depth+1) b
      ++ (if null gs then "" else " where " ++ List.intercalate ", "
        [renderExclusion (renderValueAt names (depth+2)) r (renderTerm names (depth+1) x) | (r,x) <- gs])
      | row <- rows, let (a,b,gs) = Pattern.scopedSides row] ++ " }"

unique :: Ord a => [a] -> [a]
unique = Set.toAscList . Set.fromList

-- | A finite mask over outer value constructors. Tuple payloads and relation
-- associations are unrestricted; logical variables deliberately have no kind.
valueKind :: Value -> Maybe Syntax.ValueKind
valueKind value = case value of
  Boolean _ -> Just Syntax.BooleanKind
  Integer _ -> Just Syntax.IntegerKind
  Text _ -> Just Syntax.TextKind
  Tag _ -> Just Syntax.TagKind
  Tuple _ -> Just Syntax.TupleKind
  RelationValue _ -> Just Syntax.RelationKind
  Logical _ -> Nothing

allKinds :: [Syntax.ValueKind]
allKinds = [minBound .. maxBound]

-- | Construct a canonical first-class domain restriction.
--
-- >>> renderValue (RelationValue (kindDomain [Syntax.RelationKind, Syntax.RelationKind]))
-- "kinds [relation]"
-- >>> renderValue (RelationValue (kindDomain []))
-- "{}"
kindDomain :: [Syntax.ValueKind] -> Relation
kindDomain ks | null canonical = empty
              | canonical == allKinds = identity
              | otherwise = KindRelation canonical
  where canonical = unique ks

kindSource :: [Syntax.ValueKind] -> String
kindSource ks = "kinds [" ++ List.intercalate ", " (map name (unique ks)) ++ "]"
  where
    name Syntax.BooleanKind = "boolean"
    name Syntax.IntegerKind = "integer"
    name Syntax.TextKind = "text"
    name Syntax.TagKind = "tag"
    name Syntax.TupleKind = "tuple"
    name Syntax.RelationKind = "relation"

-- | Recover a positive domain only when complementing it with the matching
-- construction kernel reproduces the exact stored exclusion. This preserves
-- literal relation-key identity, not just equivalence of guard behavior.
positiveDomain :: Relation -> Maybe Relation
positiveDomain relation = case relation of
  PropertyRelation property positive -> Just (PropertyRelation property (not positive))
  KindRelation excluded -> Just (kindDomain [kind | kind <- allKinds,kind `notElem` excluded])
  TableRelation table@(Table True rows) | all null (Map.elems rows) ->
    Just (TableRelation (Tables.unary Syntax.Unless table))
  Guarded [GuardedRule (Pattern.Variable i) (Pattern.Variable j) [(excluded,Pattern.Variable k)]]
    | i == j && j == k -> case excluded of
        KindRelation _ -> Nothing
        PropertyRelation _ _ -> Nothing
        TableRelation _ -> Nothing
        _ -> Just excluded
  _ -> Nothing

-- | Print direct membership for exact complement forms, retaining genuine
-- exclusions and any representation-sensitive domain data otherwise.
--
-- >>> renderExclusion renderValue (RelationValue (kindDomain [k | k <- allKinds, k /= Syntax.RelationKind])) "?r"
-- "?r in kinds [relation]"
renderExclusion :: (Value -> String) -> Value -> String -> String
renderExclusion render (RelationValue relation) argument
  | Just domain <- positiveDomain relation = argument ++ " in " ++ render (RelationValue domain)
renderExclusion render relation argument = "outside(" ++ render relation ++ ", " ++ argument ++ ")"

empty :: Relation
empty = TableRelation Tables.empty

identity :: Relation
identity = TableRelation Tables.identity

-- | Reusable source for closed values in the first-order fragment. Cofinite
-- tables use eager domain exclusion and overlay; guards use attached clauses.
-- Session logical values still require their joint context (see renderOutcome).
renderValue :: Value -> String
renderValue = renderWithVariables (\n -> "?v" ++ show n ++ " (unrestricted)")

renderWithVariables :: (Int -> String) -> Value -> String
renderWithVariables names = renderValueAt names 0

renderValueAt :: (Int -> String) -> Int -> Value -> String
renderValueAt names depth value = case value of
  Boolean True -> "true"
  Boolean False -> "false"
  Integer number -> show number
  Text text -> "\"" ++ concatMap escape text ++ "\""
  Tag (Core.TagId uuid) -> "tag \"" ++ UUID.toString uuid ++ "\""
  Tuple elements -> "[" ++ List.intercalate ", " (map (renderValueAt names depth) elements) ++ "]"
  Logical identifier -> if depth == 0 then names identifier else "^(" ++ names identifier ++ ")"
  RelationValue (PropertyRelation property positive) -> (if positive then "" else "unless ") ++ propertySource property
  RelationValue (KindRelation ks) -> kindSource ks
  RelationValue (Guarded rules) -> "{ " ++ List.intercalate "; "
    [renderTerm names depth input ++ " => " ++ renderTerm names depth output ++ (if null guards then "" else " where " ++ List.intercalate ", "
      [renderExclusion (renderValueAt names (depth+1)) (RelationValue relation) (renderTerm names depth argument) | (relation,argument) <- guards])
    | GuardedRule input output guards <- rules] ++ " }"
  RelationValue (Rules rules) -> "{ " ++ List.intercalate "; " [renderTerm names depth x ++ " => " ++ renderTerm names depth y | r <- rules, let (x, y) = Pattern.sides r] ++ " }"
  RelationValue (TableRelation (Table False table)) | Map.null table -> "{}"
  RelationValue (TableRelation (Table False table)) -> "{ " ++ List.intercalate "; "
    [renderValueAt names (depth+1) x ++ " => " ++ renderValueAt names (depth+1) y | (x, ys) <- Map.toList table, y <- ys] ++ " }"
  RelationValue (TableRelation (Table True exceptions))
    | Map.null exceptions -> "{ ?x => ?x }"
    | otherwise -> "((unless " ++ renderValueAt names depth (RelationValue (TableRelation
        (Tables.canonical False (Map.map (const [Tuple []]) exceptions))))
        ++ ") else " ++ renderValueAt names depth (RelationValue (TableRelation (Tables.canonical False exceptions))) ++ ")"

  where
    escape '\"' = "\\\""
    escape '\\' = "\\\\"
    escape '\n' = "\\n"
    escape '\r' = "\\r"
    escape '\t' = "\\t"
    escape character | Char.isControl character || Char.generalCategory character == Char.Surrogate = "\\u{" ++ Numeric.showHex (Char.ord character) "}"
                     | otherwise = [character]

-- | Render an evaluator diagnostic with the same source coordinates as parsing.
renderError :: EvaluationError -> String
renderError (EvaluationError spanOfError message) =
  Syntax.file spanOfError ++ ":" ++ show (Syntax.line (Syntax.start spanOfError)) ++ ":"
    ++ show (Syntax.column (Syntax.start spanOfError)) ++ ": " ++ message

-- $setup
-- >>> import Exfol.Evaluator (evaluateProgram)

-- | Positive property domains are distinct from the modifier that constructs a
-- first-match function. Both predicates are identity restrictions on relations.
propertySource :: Syntax.RelationProperty -> String
propertySource Syntax.Functional = "functions"
propertySource Syntax.Injective = "injections"

dualProperty :: Syntax.RelationProperty -> Syntax.RelationProperty
dualProperty Syntax.Functional = Syntax.Injective
dualProperty Syntax.Injective = Syntax.Functional

-- | Conservative uniqueness proof over finite syntax. Tables are checked
-- exactly, including identity exceptions. First-order rules use fresh copies
-- and pairwise input unification; equal specialized outputs establish uniqueness.
-- Exclusions can remove conflicts, so a failed proof for guarded rules is unknown.
-- No represented body is executed and no recursive proof search is performed.
--
-- >>> propertyStatus Syntax.Functional (RelationValue identity)
-- Just True
-- >>> propertyStatus Syntax.Injective (RelationValue empty)
-- Just True
-- >>> propertyStatus Syntax.Functional (Logical 0)
-- Nothing
-- >>> propertyStatus Syntax.Functional (Integer 5)
-- Just False
propertyStatus :: Syntax.RelationProperty -> Value -> Maybe Bool
propertyStatus _ (Logical _) = Nothing
propertyStatus property (RelationValue relation) = case relation of
  KindRelation _ -> Just True
  PropertyRelation _ _ -> Just True
  TableRelation (Table background rows)
    | hasLogical (RelationValue relation) -> Nothing
    | otherwise -> Just $ case property of
        Syntax.Functional -> all ((<= 1) . length) (Map.elems rows)
        Syntax.Injective ->
          let pairs = [(a,b) | (a,bs) <- Map.toList rows,b <- bs]
              distinct = and [a == c || b /= d | (a,b) <- pairs,(c,d) <- pairs]
              backgroundSafe = not background || all (\(a,b) -> a == b || Map.member b rows) pairs
          in distinct && backgroundSafe
  Rules rows -> check False [(a,b) | row <- rows,let (a,b) = Pattern.sides row]
  Guarded rows ->
    let pairs = [(first,second) | first <- rows,second <- rows]
        decision (GuardedRule a b gs,GuardedRule c d hs)
          | property == Syntax.Functional && (excludes a gs c || excludes c hs a) = Just True
          | otherwise = check True [(a,b),(c,d)]
    in if all ((== Just True) . decision) pairs then Just True else Nothing
  where
    excludes own guards input = any (\(excluded,argument) -> argument == own && coversInput excluded input) guards
    coversInput excluded input = not (hasLogical (RelationValue excluded)) && case excluded of
      TableRelation (Table False rows) -> any (\key -> groundTerm key == input) (Map.keys rows)
      Rules rows -> any (\row -> case Pattern.match (Pattern.rule (fst (Pattern.sides row)) (Pattern.Product [])) (rigid input) of Just _ -> True; Nothing -> False) rows
      Guarded rows -> any (\(GuardedRule a _ gs) -> null gs && case Pattern.match (Pattern.rule a (Pattern.Product [])) (rigid input) of Just _ -> True; Nothing -> False) rows
      _ -> False
    rigid (Pattern.Variable n) = Pattern.Atom (Logical n)
    rigid (Pattern.Product xs) = Pattern.Product (map rigid xs)
    rigid x = x
    check guarded rows
      | all (== Just True) decisions = Just True
      | not guarded && Just False `elem` decisions = Just False
      | otherwise = Nothing
      where
        oriented = [case property of Syntax.Functional -> (a,b); Syntax.Injective -> (b,a) | (a,b) <- rows]
        decisions = [pair first second | first <- oriented,second <- oriented]
    pair (a,b) (c,d)
      | any unsupported [a,b,c,d] = Nothing
      | otherwise =
          let offset = 1 + maximum (-1 : Pattern.variableIds a ++ Pattern.variableIds b)
              fresh = Pattern.rename (+offset)
          in case Pattern.unifyWith matchingEquality Map.empty [(a,fresh c)] of
            Nothing -> Just True
            Just (bindings,[]) ->
              let left = Pattern.substitute bindings b
                  right = Pattern.substitute bindings (fresh d)
              in if left == right then Just True
                 else case (closed left,closed right) of
                   (Just x,Just y) -> case matchingEquality x y of
                     Pattern.DifferentAtoms -> Just False
                     _ -> Nothing
                   _ | a == c && b == d && any (`notElem` Pattern.variableIds a) (Pattern.variableIds b) -> Just False
                     | otherwise -> Nothing
            _ -> Nothing
    unsupported term = case Pattern.firstOrder term of
      Nothing -> True
      Just _ -> any hasLogical (Pattern.atoms term)
    closed (Pattern.Atom value) = Just value
    closed (Pattern.Product xs) = Tuple <$> traverse closed xs
    closed _ = Nothing
propertyStatus _ _ = Just False

-- | Finite representation size used to certify structural descent. Counting
-- captures as stored values makes a captured tail smaller than its enclosing
-- visitor node. Formal binders are syntax, never expanded or evaluated here.
valueSize :: Value -> Integer
valueSize value = 1 + case value of
  Tuple xs -> sum (map valueSize xs)
  RelationValue relation -> case relation of
    TableRelation (Table _ rows) -> sum [valueSize a + sum (map valueSize bs) | (a,bs) <- Map.toList rows]
    Rules rows -> sum [termSize a + termSize b | row <- rows,let (a,b) = Pattern.sides row]
    Guarded rows -> sum [termSize a + termSize b + sum [valueSize (RelationValue r) + termSize x | (r,x) <- gs] | GuardedRule a b gs <- rows]
    _ -> 0
  _ -> 0
  where
    termSize term = 1 + case term of
      Pattern.Variable _ -> 0
      Pattern.Atom x -> valueSize x
      Pattern.Product xs -> sum (map termSize xs)
      Pattern.Invoke a b -> termSize a + termSize b
      Pattern.Combine _ a b -> termSize a + termSize b
      Pattern.Capture x -> termSize x
      Pattern.Nested rows -> sum [termSize a + termSize b + sum [valueSize r + termSize x | (r,x) <- gs] | row <- rows,let (a,b,gs) = Pattern.scopedSides row]

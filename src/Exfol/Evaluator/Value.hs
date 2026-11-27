{-# LANGUAGE GADTs #-}

-- | Value inspection, rule/table conversion, and explicitly separated
-- representation and diagnostic equality. This layer has no allocation or solver
-- state and does not execute source expressions.
module Exfol.Evaluator.Value
  ( inspectValue, renderConstrainedValue, renderContextValue, equalRepresentations
  , equalResultSets, applyEqualityPolicy, compareValues, compareResults
  , groundTerm, asTable, hasLogical, hasSymbolicRelation
  , asRules, fromRules, unique, empty, inspectTerm
  , identity, renderValue, renderError ) where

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
  Pattern.Atom value -> GroundTerm value
  Pattern.Product xs -> TupleTerms (map inspectTerm xs)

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
-- canonical tables have exact extensional equality. Identical normalized symbolic rules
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
  (RelationValue (TableRelation (Table a xs)), RelationValue (TableRelation (Table b ys))) -> concrete (a == b && xs == ys)
  (RelationValue (Rules xs), RelationValue (Rules ys))
    | xs == ys -> ProvenEqual
    | otherwise -> Undetermined "semantic equality of differing symbolic rule sets is not implemented"
  (RelationValue (Rules _), RelationValue (TableRelation (Table False table))) | Map.null table -> ProvenDifferent
  (RelationValue (TableRelation (Table False table)), RelationValue (Rules _)) | Map.null table -> ProvenDifferent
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

hasLogical :: Value -> Bool
hasLogical (Logical _) = True
hasLogical (Tuple xs) = any hasLogical xs
hasLogical _ = False

hasSymbolicRelation :: Value -> Bool
hasSymbolicRelation (RelationValue (Rules _)) = True
hasSymbolicRelation (RelationValue (Guarded _)) = True
hasSymbolicRelation (Tuple xs) = any hasSymbolicRelation xs
hasSymbolicRelation (RelationValue (TableRelation (Table _ table))) = any hasSymbolicRelation (Map.keys table ++ concat (Map.elems table))
hasSymbolicRelation _ = False

-- Convert the exact table fragment when no negative exceptions are necessary.
asRules :: Relation -> Maybe [Pattern.Rule Value]
asRules (Guarded _) = Nothing
asRules (Rules rules) = Just rules
asRules (TableRelation (Table diagonal table))
  | not diagonal = Just [Pattern.rule (groundTerm x) (groundTerm y) | (x, ys) <- Map.toList table, y <- ys]
  | Map.null table = Just [Pattern.rule (Pattern.Variable 0) (Pattern.Variable 0)]
  | otherwise = Nothing

fromRules :: [Pattern.Rule Value] -> Relation
fromRules rules
  | Just rows <- traverse groundRow rules = TableRelation (Tables.canonical False (Map.fromListWith (++) rows))
  | all (== identityRule) rules = identity
  | otherwise = Rules (unique rules)
  where
    identityRule = Pattern.rule (Pattern.Variable 0) (Pattern.Variable 0)
    groundRow r = do
      let (x, y) = Pattern.sides r
      input <- groundValue x
      output <- groundValue y
      pure (input, [output])
    groundValue term = case term of
      Pattern.Atom value -> Just value
      Pattern.Product xs -> Tuple <$> traverse groundValue xs
      Pattern.Variable _ -> Nothing

renderTerm :: Int -> Pattern.Term Value -> String
renderTerm depth term = case term of
  Pattern.Variable v -> "?p" ++ (if depth == 0 then "" else show depth ++ "_") ++ show v
  Pattern.Atom value -> renderValueAt (depth+1) value
  Pattern.Product xs -> "[" ++ List.intercalate ", " (map (renderTerm depth) xs) ++ "]"

unique :: Ord a => [a] -> [a]
unique = Set.toAscList . Set.fromList

empty :: Relation
empty = TableRelation Tables.empty

identity :: Relation
identity = TableRelation Tables.identity

-- | Reusable source for closed values in the first-order fragment. Cofinite
-- tables use eager domain exclusion and overlay; guards use attached clauses.
-- Session logical values still require their joint context (see renderOutcome).
renderValue :: Value -> String
renderValue = renderValueAt 0

renderValueAt :: Int -> Value -> String
renderValueAt depth value = case value of
  Boolean True -> "true"
  Boolean False -> "false"
  Integer number -> show number
  Text text -> "\"" ++ concatMap escape text ++ "\""
  Tag (Core.TagId uuid) -> "tag \"" ++ UUID.toString uuid ++ "\""
  Tuple elements -> "[" ++ List.intercalate ", " (map (renderValueAt depth) elements) ++ "]"
  Logical identifier -> "?v" ++ show identifier ++ " (unrestricted)"
  RelationValue (Guarded rules) -> "{ " ++ List.intercalate "; "
    [renderTerm depth input ++ " => " ++ renderTerm depth output ++ (if null guards then "" else " where " ++ List.intercalate ", "
      ["outside(" ++ renderValueAt (depth+1) (RelationValue relation) ++ ", " ++ renderTerm depth argument ++ ")" | (relation,argument) <- guards])
    | GuardedRule input output guards <- rules] ++ " }"
  RelationValue (Rules rules) -> "{ " ++ List.intercalate "; " [renderTerm depth x ++ " => " ++ renderTerm depth y | r <- rules, let (x, y) = Pattern.sides r] ++ " }"
  RelationValue (TableRelation (Table False table)) | Map.null table -> "{}"
  RelationValue (TableRelation (Table False table)) -> "{ " ++ List.intercalate "; "
    [renderValueAt (depth+1) x ++ " => " ++ renderValueAt (depth+1) y | (x, ys) <- Map.toList table, y <- ys] ++ " }"
  RelationValue (TableRelation (Table True exceptions))
    | Map.null exceptions -> "{ ?x => ?x }"
    | otherwise -> "((unless " ++ renderValueAt depth (RelationValue (TableRelation
        (Tables.canonical False (Map.map (const [Tuple []]) exceptions))))
        ++ ") else " ++ renderValueAt depth (RelationValue (TableRelation (Tables.canonical False exceptions))) ++ ")"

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

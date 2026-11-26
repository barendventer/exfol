{-# LANGUAGE GADTs #-}

-- | Eager evaluation of finite/cofinite tables and first-order symbolic rules.
-- Structural unification is supported; residual exclusions remain unsupported.
-- All recursion descends through finite source/data or folds finite tables;
-- names resolve to already evaluated values, never recursive definition thunks.
module Exfol.Evaluator
  ( Value, ValueView (..), TermView (..), inspectValue, Environment, EvaluationError (..)
  , evaluateProgram, evaluateProgramWith, evaluateExpression, evaluateExpressionWith
  , EqualityResult (..), compareValues, compareResults
  , lookupName, renderValue, renderError
  ) where

import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.Except as Except
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.Functor.Identity as Identity
import qualified Data.UUID as UUID
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Core as Core
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Exfol.Syntax as Syntax
import qualified Exfol.Pattern as Pattern
import qualified Data.Maybe as Maybe

-- | Values of the supported evaluator fragment. Constructors are private.
-- Eq/Ord compare representations for storage and deduplication. This is exact
-- extensional equality for ground finite/cofinite tables only; symbolic rule
-- equality is alpha-normalized syntax, not general semantic equality. Logical
-- IDs identify shared unknowns, rather than deciding equality of their solutions.
data Value where
  Boolean :: Bool -> Value
  Integer :: Integer -> Value
  Text :: String -> Value
  Tag :: Core.TagId -> Value
  Tuple :: [Value] -> Value
  Logical :: Int -> Value
  RelationValue :: Relation -> Value
  deriving (Eq, Ord, Show)

-- | Read-only structural inspection without exposing unchecked constructors.
-- In 'RelationTable', True denotes an identity background. Each exception gives
-- the complete outputs at that input, including [] for an excluded input.
data ValueView where
  BooleanValue :: Bool -> ValueView
  IntegerValue :: Integer -> ValueView
  TextValue :: String -> ValueView
  TagValue :: Core.TagId -> ValueView
  TupleValues :: [Value] -> ValueView
  LogicalVariable :: Int -> ValueView
  SymbolicRules :: [(TermView, TermView)] -> ValueView
  RelationTable :: Bool -> [(Value, [Value])] -> ValueView
  deriving (Eq, Show)

-- | Structural rule inspection. Parameter IDs are local to each association;
-- all occurrences with the same ID share its binder, including output-only IDs.
data TermView where
  ParameterTerm :: Int -> TermView
  GroundTerm :: Value -> TermView
  TupleTerms :: [TermView] -> TermView
  deriving (Eq, Show)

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
  RelationValue (Rules rules) -> SymbolicRules [(inspectTerm x, inspectTerm y) | r <- rules, let (x, y) = Pattern.sides r]
  RelationValue (Relation diagonal table) -> RelationTable diagonal (Map.toAscList table)

-- The default is either no associations or x=>x. Exceptions store the complete
-- finite output set at that input, including [] to remove a default association.
-- This is association data, not a deferred composition/evaluation graph.
data Relation where
  Relation :: Bool -> Map.Map Value [Value] -> Relation
  Rules :: [Pattern.Rule Value] -> Relation
  deriving (Eq, Ord, Show)

-- | Already evaluated lexical bindings, each with a set of possible values.
data Environment = Environment (Map.Map [String] [Value]) (Set.Set [String]) (Set.Set UUID.UUID) Int
  deriving (Show)

-- | A located diagnostic. Unsupported is reported explicitly, not as no match.
data EvaluationError where
  EvaluationError :: Syntax.Span -> String -> EvaluationError
  deriving (Eq, Show)

-- | Evaluate every declaration eagerly. There is no implicit prelude: source
-- programs can define @yes = { ?x => ?x }@ and @empty no@ themselves.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> let Right program = Parser.parseProgram "demo" "not = { true => false; false => true }\nmain = not(true)"
-- >>> fmap (map renderValue) (evaluateProgram program >>= \env -> lookupName env ["main"])
-- Right ["false"]
--
-- >>> let Right variables = Parser.parseProgram "demo" "dup = { ?x => [?x, ?x] } main = dup(5)"
-- >>> fmap (map renderValue) (evaluateProgram variables >>= \env -> lookupName env ["main"])
-- Right ["[5, 5]"]
evaluateProgram :: Syntax.Program -> Either EvaluationError Environment
evaluateProgram program = Identity.runIdentity (evaluateProgramWith Fresh.unavailable program)

-- | Evaluate with an explicit UUID effect. Each executed @new@ requests one
-- candidate, and duplicate candidates fail without retrying. Aliases allocate
-- nothing. All UUIDs allocated in the program are retained in the environment.
evaluateProgramWith :: Monad m => Fresh.Source m -> Syntax.Program
                    -> m (Either EvaluationError Environment)
evaluateProgramWith source (Syntax.Program declarations) = do
  result <- runEvaluation (Set.empty, 0)
    (declarationsIn source [] (Environment Map.empty Set.empty Set.empty 0) declarations)
  pure (fmap (\(environment, issued) -> withEvaluationState issued environment) result)

-- | Pure inspection/evaluation with allocation disabled. Failed lookup returns
-- []; a returned false or empty relation is a successful value. No AST is mutated.
evaluateExpression :: Environment -> Syntax.Located Syntax.Expression -> Either EvaluationError [Value]
evaluateExpression environment expression = fmap fst $ Identity.runIdentity
  (evaluateExpressionWith Fresh.unavailable environment expression)

-- | Evaluate an expression with allocation. Return the updated environment too:
-- thread it into subsequent calls to retain collision detection and fresh logical
-- IDs across calls.
-- The injected source likewise owns and threads its own supply state.
evaluateExpressionWith :: Monad m => Fresh.Source m -> Environment
                       -> Syntax.Located Syntax.Expression
                       -> m (Either EvaluationError ([Value], Environment))
evaluateExpressionWith source environment@(Environment _ _ issued nextVariable) expression = do
  result <- runEvaluation (issued, nextVariable) (expressionIn source [] environment expression)
  pure (fmap (\(values, nextIssued) -> (values, withEvaluationState nextIssued environment)) result)

type Evaluation m = State.StateT (Set.Set UUID.UUID, Int) (Except.ExceptT EvaluationError m)

runEvaluation :: Monad m => (Set.Set UUID.UUID, Int) -> Evaluation m a
              -> m (Either EvaluationError (a, (Set.Set UUID.UUID, Int)))
runEvaluation issued action = Except.runExceptT (State.runStateT action issued)

withEvaluationState :: (Set.Set UUID.UUID, Int) -> Environment -> Environment
withEvaluationState (issued, nextVariable) (Environment bindings declared _ _) = Environment bindings declared issued nextVariable

-- | Read an exit binding or another evaluated definition by qualified name.
lookupName :: Environment -> [String] -> Either EvaluationError [Value]
lookupName (Environment environment _ _ _) name = case Map.lookup name environment of
  Just values -> Right values
  Nothing -> Left (EvaluationError (Syntax.Span "<exit>" (Syntax.Position 1 1) (Syntax.Position 1 1))
    ("Unknown exit binding: " ++ List.intercalate "." name))

declarationsIn :: Monad m => Fresh.Source m -> [String] -> Environment -> [Syntax.Located Syntax.Declaration]
               -> Evaluation m Environment
declarationsIn source scope = foldDeclarations
  where
    foldDeclarations environment [] = pure environment
    foldDeclarations environment (node:rest) = do
      next <- case Syntax.contents node of
        Syntax.AssertEqual left right -> do
          first <- expressionIn source scope environment left
          if null first then failure left "Equality assertion has no left result; failed lookup is not a value"
          else do
            second <- expressionIn source scope environment right
            if null second then failure right "Equality assertion has no right result; failed lookup is not a value"
            else case compareResults first second of
              ProvenEqual -> pure environment
              ProvenDifferent -> failure node ("Equality assertion disproved: operands are unequal" ++ operands first second)
              Undetermined reason -> failure node ("Equality assertion unproved: " ++ reason ++ operands first second)
        Syntax.Module name children -> declare environment node name $ \marked ->
          declarationsIn source (scope ++ [name]) marked children
        Syntax.Empty name Nothing -> declare environment node name $ \marked ->
          pure (insertBinding name [RelationValue empty] marked)
        Syntax.Empty name (Just body) -> declare environment node name $ \marked -> do
          values <- expressionIn source scope environment body
          if values == [RelationValue empty]
            then pure (insertBinding name values marked)
            else failure body "An empty assertion requires an empty relation value; failed lookup is not that value"
        Syntax.Define name body -> declare environment node name $ \marked -> do
          values <- expressionIn source scope environment body
          if null values then failure body "Definition has no result (lookup outside the domain)"
          else if all (== RelationValue empty) values
            then failure body "Empty relation definition requires an explicit empty declaration"
            else pure (insertBinding name values marked)
      foldDeclarations next rest
    declare environment node name action =
      let key = scope ++ [name]
          Environment bindings declared issued nextVariable = environment
      in if Set.member key declared
        then failure node ("Duplicate declaration: " ++ List.intercalate "." key)
        else action (Environment bindings (Set.insert key declared) issued nextVariable)
    insertBinding name values (Environment bindings declared issued nextVariable) =
      Environment (Map.insert (scope ++ [name]) values bindings) declared issued nextVariable
    operands first second = "\n  left outputs: " ++ rendered first ++ "\n  right outputs: " ++ rendered second
    rendered values = "[" ++ List.intercalate ", " (map renderValue values) ++ "]"

-- | A proof result, not an equality constraint. Undetermined never means unequal.
-- Logical IDs are meaningful only within a single evaluation session; comparisons
-- involving unknowns quantify over all assignments admitted by that session.
data EqualityResult where
  ProvenEqual :: EqualityResult
  ProvenDifferent :: EqualityResult
  Undetermined :: String -> EqualityResult
  deriving (Eq, Show)

-- | Sound, terminating equality for the implemented fragment. Ground canonical
-- tables have exact extensional equality. Identical normalized symbolic rules
-- prove equality, but differing rules need not denote different relations.
-- Unknowns are never unified or instantiated by comparison.
--
-- >>> import qualified Exfol.Parser as Parser
-- >>> let Right p = Parser.parseProgram "assertions" "assert { 1 => 2; 1 => 2 } == { 1 => 2 }"
-- >>> fmap (const "checked") (evaluateProgram p)
-- Right "checked"
compareValues :: Value -> Value -> EqualityResult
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
  (RelationValue (Relation a xs), RelationValue (Relation b ys)) -> concrete (a == b && xs == ys)
  (RelationValue (Rules xs), RelationValue (Rules ys))
    | xs == ys -> ProvenEqual
    | otherwise -> Undetermined "semantic equality of differing symbolic rule sets is not implemented"
  (RelationValue (Rules _), RelationValue (Relation False table)) | Map.null table -> ProvenDifferent
  (RelationValue (Relation False table), RelationValue (Rules _)) | Map.null table -> ProvenDifferent
  (RelationValue _, RelationValue _) -> Undetermined "semantic equality across symbolic and table representations is not implemented"
  _ -> ProvenDifferent
  where
    concrete True = ProvenEqual
    concrete False = ProvenDifferent
    unknownVariable = Undetermined "equality depends on unresolved logical variables"

-- | Compare complete alternative sets, without choosing one favorable pair.
-- A provably unmatched member disproves equality; otherwise every member on both
-- sides needs a proven equal counterpart. Uncertain membership remains unproved.
-- Assertions separately require each operand to have a successful result.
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

expressionIn :: Monad m => Fresh.Source m -> [String] -> Environment -> Syntax.Located Syntax.Expression
             -> Evaluation m [Value]
expressionIn source scope environment node = fmap unique $ case Syntax.contents node of
  Syntax.Boolean value -> pure [Boolean value]
  Syntax.Integer value -> pure [Integer value]
  Syntax.Text value -> pure [Text value]
  Syntax.Name parts -> resolve parts
  Syntax.Parameter _ -> failure node "Unsupported: unresolved symbolic parameter outside an association"
  Syntax.Fresh -> do
    candidate <- Trans.lift (Trans.lift source)
    case candidate of
      Left problem -> failure node ("Fresh allocation failed: " ++ problem)
      Right uuid -> do
        (issued, nextVariable) <- State.get
        if Set.member uuid issued
          then failure node "Fresh allocation failed: UUID source returned a previously allocated identity"
          else State.put (Set.insert uuid issued, nextVariable) >> pure [Tag (Core.TagId uuid)]
  Syntax.Tuple elements -> map Tuple . sequence <$> traverse evaluate elements
  Syntax.Relation rows -> do
    pieces <- traverse association rows
    case traverse asRules pieces of
      Just rows | any isSymbolic pieces -> pure [RelationValue (fromRules (concat rows))]
      _ -> pure [RelationValue (foldl union empty pieces)]
  Syntax.Apply target argument -> do
    targets <- evaluate target
    inputs <- evaluate argument
    relations <- traverse asRelation targets
    if any hasLogical inputs then failure node "Unsupported: lookup on a symbolic input needs residual constraints"
    else if any hasSymbolicRelation inputs then failure node "Unsupported: equality of symbolic relations as inputs"
    else concat <$> traverse (\(relation, input) -> lookupResult relation input) [(r, x) | r <- relations, x <- inputs]
  Syntax.Unary operator operand -> do
    values <- evaluate operand >>= traverse asRelation
    traverse (\r -> case (operator, r) of
      (Syntax.If, Rules rules) -> pure (RelationValue (fromRules [Pattern.rule x x | rule <- rules, let (x, _) = Pattern.sides rule]))
      (Syntax.Converse, Rules rules) -> pure (RelationValue (fromRules [Pattern.rule y x | rule <- rules, let (x, y) = Pattern.sides rule]))
      (_, Rules _) -> failure node "Unsupported: symbolic domain guard needs residual exclusions"
      _ -> pure (RelationValue (unary operator r))) values
  Syntax.Binary operator left right -> do
    first <- evaluate left >>= traverse asRelation
    second <- evaluate right >>= traverse asRelation
    traverse (\(f, g) -> case (f, g, operator) of
      (Relation _ _, Relation _ _, _) -> pure (RelationValue (binary operator f g))
      (_, _, Syntax.Then) -> case (asRules f, asRules g) of
        (Just fs, Just gs) -> pure (RelationValue (fromRules [r | a <- fs, b <- gs, Just r <- [Pattern.compose a b]]))
        _ -> failure node "Unsupported: symbolic composition with identity exceptions needs residual exclusions"
      _ -> failure node "Unsupported: symbolic overlay needs residual domain exclusions") [(f, g) | f <- first, g <- second]
  where
    evaluate = expressionIn source scope environment
    resolve parts =
      let Environment bindings _ _ _ = environment
          candidates = [take depth scope ++ parts | depth <- reverse [0 .. length scope]]
      in case [values | key <- candidates, Just values <- [Map.lookup key bindings]] of
        values:_ -> pure values
        [] -> failure node ("Unbound name (forward/recursive definitions are not supported): " ++ List.intercalate "." parts)
    asRelation value = case value of
      RelationValue relation -> pure relation
      _ -> failure node "Expected a relation"
    lookupResult (Relation diagonal table) input = pure (outputs (Relation diagonal table) input)
    lookupResult (Rules rules) input = concat <$> traverse instantiate
      (Maybe.mapMaybe (\r -> Pattern.match r (groundTerm input)) rules)
    instantiate term = do
      (issued, nextVariable) <- State.get
      let ids = Pattern.variableIds term
          replacements = Map.fromList (zip ids [nextVariable ..])
          materialize t = case t of
            Pattern.Variable v -> Logical (replacements Map.! v)
            Pattern.Atom value -> value
            Pattern.Product xs -> Tuple (map materialize xs)
      State.put (issued, nextVariable + length ids)
      pure [materialize term]
    association row = case Syntax.contents row of
      Syntax.Association input output -> do
        let names = List.nub (parameters input ++ parameters output)
            variables = Map.fromList (zip names [0 ..])
            patternOf expression = case Syntax.contents expression of
              Syntax.Parameter name -> pure [Pattern.Variable (variables Map.! name)]
              Syntax.Tuple xs -> map Pattern.Product . sequence <$> traverse patternOf xs
              _ | null (parameters expression) -> do
                    values <- evaluate expression
                    if any hasLogical values || any hasSymbolicRelation values
                      then failure expression "Unsupported: symbolic captures need an explicit constraint context"
                      else pure (map groundTerm values)
                | otherwise -> failure expression "Unsupported: parameterized expressions beyond structural patterns"
        inputs <- patternOf input
        results <- patternOf output
        pure (fromRules [Pattern.rule x y | x <- inputs, y <- results])

-- All parameter occurrences belong to their association. Nested relations have
-- their own scopes and are evaluated separately; parameterized calls are not
-- silently interpreted as ground values.
parameters :: Syntax.Located Syntax.Expression -> [String]
parameters node = case Syntax.contents node of
  Syntax.Parameter name -> [name]
  Syntax.Tuple xs -> concatMap parameters xs
  Syntax.Apply f x -> parameters f ++ parameters x
  Syntax.Unary _ x -> parameters x
  Syntax.Binary _ x y -> parameters x ++ parameters y
  _ -> []

groundTerm :: Value -> Pattern.Term Value
groundTerm (Tuple xs) = Pattern.Product (map groundTerm xs)
groundTerm value = Pattern.Atom value

isSymbolic :: Relation -> Bool
isSymbolic (Rules _) = True
isSymbolic _ = False

hasLogical :: Value -> Bool
hasLogical (Logical _) = True
hasLogical (Tuple xs) = any hasLogical xs
hasLogical _ = False

hasSymbolicRelation :: Value -> Bool
hasSymbolicRelation (RelationValue (Rules _)) = True
hasSymbolicRelation (Tuple xs) = any hasSymbolicRelation xs
hasSymbolicRelation (RelationValue (Relation _ table)) = any hasSymbolicRelation (Map.keys table ++ concat (Map.elems table))
hasSymbolicRelation _ = False

-- Convert the exact table fragment when no negative exceptions are necessary.
asRules :: Relation -> Maybe [Pattern.Rule Value]
asRules (Rules rules) = Just rules
asRules (Relation diagonal table)
  | not diagonal = Just [Pattern.rule (groundTerm x) (groundTerm y) | (x, ys) <- Map.toList table, y <- ys]
  | Map.null table = Just [Pattern.rule (Pattern.Variable 0) (Pattern.Variable 0)]
  | otherwise = Nothing

fromRules :: [Pattern.Rule Value] -> Relation
fromRules rules
  | Just rows <- traverse groundRow rules = canonical False (Map.fromListWith (++) rows)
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

renderTerm :: Pattern.Term Value -> String
renderTerm term = case term of
  Pattern.Variable v -> "?p" ++ show v
  Pattern.Atom value -> renderValue value
  Pattern.Product xs -> "[" ++ List.intercalate ", " (map renderTerm xs) ++ "]"

failure :: Monad m => Syntax.Located a -> String -> Evaluation m b
failure node = Trans.lift . Except.throwE . EvaluationError (Syntax.location node)

unique :: Ord a => [a] -> [a]
unique = Set.toAscList . Set.fromList

empty :: Relation
empty = Relation False Map.empty

identity :: Relation
identity = Relation True Map.empty

outputs :: Relation -> Value -> [Value]
outputs (Rules _) _ = error "outputs: symbolic lookup must instantiate scoped variables"
outputs (Relation diagonal exceptions) input =
  Map.findWithDefault (if diagonal then [input] else []) input exceptions

canonical :: Bool -> Map.Map Value [Value] -> Relation
canonical diagonal entries = Relation diagonal $ Map.mapMaybeWithKey normalize entries
  where
    normalize input values =
      let normalized = unique values
          background = if diagonal then [input] else []
      in if normalized == background then Nothing else Just normalized

-- The only possible deviations from the background occur at these finitely many
-- inputs. This makes eager overlay/composition closed in this fragment.
combine :: (Bool -> Bool -> Bool) -> (Relation -> Relation -> Value -> [Value])
        -> Relation -> Relation -> Relation
combine background at first@(Relation a xs) second@(Relation b ys) =
  canonical (background a b) (Map.fromList [(x, at first second x) | x <- unique (Map.keys xs ++ Map.keys ys)])

union :: Relation -> Relation -> Relation
union first second = combine (||) (\f g x -> outputs f x ++ outputs g x) first second

binary :: Syntax.Binary -> Relation -> Relation -> Relation
binary Syntax.Else = combine (||) $ \f g x -> case outputs f x of
  [] -> outputs g x
  values -> values
binary Syntax.Then = combine (&&) $ \f g x -> concatMap (outputs g) (outputs f x)

unary :: Syntax.Unary -> Relation -> Relation
unary _ (Rules _) = error "unary: checked symbolic operation"
unary Syntax.If relation@(Relation diagonal exceptions) = canonical diagonal $
  Map.fromList [(x, if null (outputs relation x) then [] else [x]) | x <- Map.keys exceptions]
unary Syntax.Unless relation = case unary Syntax.If relation of
  Relation diagonal exceptions -> canonical (not diagonal) $
    Map.mapWithKey (\x values -> if null values then [x] else []) exceptions
unary Syntax.Converse (Relation diagonal exceptions) = canonical diagonal $
  Map.fromList [(y, backward y) | y <- unique (Map.keys exceptions ++ concat (Map.elems exceptions))]
  where backward y = [x | (x, values) <- Map.toList exceptions, y `elem` values]
          ++ [y | diagonal && Map.notMember y exceptions]

-- | Source-like rendering. An infinite diagonal background is shown explicitly
-- as one symbolic identity rule plus finite exceptional input rows (including
-- holes). This is not a serialization or a new accepted parser syntax.
renderValue :: Value -> String
renderValue value = case value of
  Boolean True -> "true"
  Boolean False -> "false"
  Integer number -> show number
  Text text -> show text
  Tag (Core.TagId uuid) -> "<tag " ++ UUID.toString uuid ++ ">"
  Tuple elements -> "[" ++ List.intercalate ", " (map renderValue elements) ++ "]"
  Logical identifier -> "?v" ++ show identifier ++ " (unrestricted)"
  RelationValue (Rules rules) -> "{ " ++ List.intercalate "; " [renderTerm x ++ " => " ++ renderTerm y | r <- rules, let (x, y) = Pattern.sides r] ++ " }"
  RelationValue (Relation False table) | Map.null table -> "{}"
  RelationValue (Relation False table) -> "{ " ++ List.intercalate "; "
    [renderValue x ++ " => " ++ renderValue y | (x, ys) <- Map.toList table, y <- ys] ++ " }"
  RelationValue (Relation True exceptions)
    | Map.null exceptions -> "{ ?x => ?x }"
    | otherwise -> "identity with exceptions { " ++ List.intercalate "; "
        [renderValue x ++ " => outputs [" ++ List.intercalate ", " (map renderValue ys) ++ "]"
        | (x, ys) <- Map.toList exceptions] ++ " }"

-- | Render an evaluator diagnostic with the same source coordinates as parsing.
renderError :: EvaluationError -> String
renderError (EvaluationError spanOfError message) =
  Syntax.file spanOfError ++ ":" ++ show (Syntax.line (Syntax.start spanOfError)) ++ ":"
    ++ show (Syntax.column (Syntax.start spanOfError)) ++ ": " ++ message

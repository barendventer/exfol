{-# LANGUAGE GADTs #-}

-- | Eager evaluation of ground, finite relations and finite modifications of
-- identity. Arbitrary constrained symbolic rows are deliberately unsupported.
-- All recursion descends through finite source/data or folds finite tables;
-- names resolve to already evaluated values, never recursive definition thunks.
module Exfol.Evaluator
  ( Value, ValueView (..), inspectValue, Environment, EvaluationError (..)
  , evaluateProgram, evaluateProgramWith, evaluateExpression, evaluateExpressionWith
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

-- | Ground values of the supported evaluator fragment. Constructors are private
-- so relation canonicalization cannot be bypassed. Equality is extensional for
-- these canonical finite/cofinite tables, not for arbitrary Core terms.
data Value where
  Boolean :: Bool -> Value
  Integer :: Integer -> Value
  Text :: String -> Value
  Tag :: Core.TagId -> Value
  Tuple :: [Value] -> Value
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
  RelationTable :: Bool -> [(Value, [Value])] -> ValueView
  deriving (Eq, Show)

-- | Inspect evaluated data; the view contains no suspended operator expressions.
inspectValue :: Value -> ValueView
inspectValue value = case value of
  Boolean boolean -> BooleanValue boolean
  Integer number -> IntegerValue number
  Text text -> TextValue text
  Tag uuid -> TagValue uuid
  Tuple elements -> TupleValues elements
  RelationValue (Relation diagonal table) -> RelationTable diagonal (Map.toAscList table)

-- The default is either no associations or x=>x. Exceptions store the complete
-- finite output set at that input, including [] to remove a default association.
-- This is association data, not a deferred composition/evaluation graph.
data Relation where
  Relation :: Bool -> Map.Map Value [Value] -> Relation
  deriving (Eq, Ord, Show)

-- | Already evaluated lexical bindings, each with a set of possible values.
data Environment = Environment (Map.Map [String] [Value]) (Set.Set [String]) (Set.Set UUID.UUID)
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
evaluateProgram :: Syntax.Program -> Either EvaluationError Environment
evaluateProgram program = Identity.runIdentity (evaluateProgramWith Fresh.unavailable program)

-- | Evaluate with an explicit UUID effect. Each executed @new@ requests one
-- candidate, and duplicate candidates fail without retrying. Aliases allocate
-- nothing. All UUIDs allocated in the program are retained in the environment.
evaluateProgramWith :: Monad m => Fresh.Source m -> Syntax.Program
                    -> m (Either EvaluationError Environment)
evaluateProgramWith source (Syntax.Program declarations) = do
  result <- runEvaluation Set.empty
    (declarationsIn source [] (Environment Map.empty Set.empty Set.empty) declarations)
  pure (fmap (\(environment, issued) -> withIssued issued environment) result)

-- | Pure inspection/evaluation with allocation disabled. Failed lookup returns
-- []; a returned false or empty relation is a successful value. No AST is mutated.
evaluateExpression :: Environment -> Syntax.Located Syntax.Expression -> Either EvaluationError [Value]
evaluateExpression environment expression = fmap fst $ Identity.runIdentity
  (evaluateExpressionWith Fresh.unavailable environment expression)

-- | Evaluate an expression with allocation. Return the updated environment too:
-- thread it into subsequent calls to retain collision detection across calls.
-- The injected source likewise owns and threads its own supply state.
evaluateExpressionWith :: Monad m => Fresh.Source m -> Environment
                       -> Syntax.Located Syntax.Expression
                       -> m (Either EvaluationError ([Value], Environment))
evaluateExpressionWith source environment@(Environment _ _ issued) expression = do
  result <- runEvaluation issued (expressionIn source [] environment expression)
  pure (fmap (\(values, nextIssued) -> (values, withIssued nextIssued environment)) result)

type Evaluation m = State.StateT (Set.Set UUID.UUID) (Except.ExceptT EvaluationError m)

runEvaluation :: Monad m => Set.Set UUID.UUID -> Evaluation m a
              -> m (Either EvaluationError (a, Set.Set UUID.UUID))
runEvaluation issued action = Except.runExceptT (State.runStateT action issued)

withIssued :: Set.Set UUID.UUID -> Environment -> Environment
withIssued issued (Environment bindings declared _) = Environment bindings declared issued

-- | Read an exit binding or another evaluated definition by qualified name.
lookupName :: Environment -> [String] -> Either EvaluationError [Value]
lookupName (Environment environment _ _) name = case Map.lookup name environment of
  Just values -> Right values
  Nothing -> Left (EvaluationError (Syntax.Span "<exit>" (Syntax.Position 1 1) (Syntax.Position 1 1))
    ("Unknown exit binding: " ++ List.intercalate "." name))

declarationsIn :: Monad m => Fresh.Source m -> [String] -> Environment -> [Syntax.Located Syntax.Declaration]
               -> Evaluation m Environment
declarationsIn source scope = foldDeclarations
  where
    foldDeclarations environment [] = pure environment
    foldDeclarations environment (node:rest) = do
      let name = case Syntax.contents node of
            Syntax.Define n _ -> n
            Syntax.Empty n _ -> n
            Syntax.Module n _ -> n
          key = scope ++ [name]
          Environment bindings declared issued = environment
          occupied = Set.member key declared
          marked = Environment bindings (Set.insert key declared) issued
      if occupied then failure node ("Duplicate declaration: " ++ List.intercalate "." key)
      else do
        next <- case Syntax.contents node of
          Syntax.Module _ children -> declarationsIn source key marked children
          Syntax.Empty _ Nothing -> pure (Environment (Map.insert key [RelationValue empty] bindings) (Set.insert key declared) issued)
          Syntax.Empty _ (Just body) -> do
            values <- expressionIn source scope environment body
            if values == [RelationValue empty]
              then pure (Environment (Map.insert key values bindings) (Set.insert key declared) issued)
              else failure body "An empty assertion requires an empty relation value; failed lookup is not that value"
          Syntax.Define _ body -> do
            values <- expressionIn source scope environment body
            if null values then failure body "Definition has no result (lookup outside the domain)"
            else if all (== RelationValue empty) values
              then failure body "Empty relation definition requires an explicit empty declaration"
              else pure (Environment (Map.insert key values bindings) (Set.insert key declared) issued)
        foldDeclarations next rest

expressionIn :: Monad m => Fresh.Source m -> [String] -> Environment -> Syntax.Located Syntax.Expression
             -> Evaluation m [Value]
expressionIn source scope environment node = fmap unique $ case Syntax.contents node of
  Syntax.Boolean value -> pure [Boolean value]
  Syntax.Integer value -> pure [Integer value]
  Syntax.Text value -> pure [Text value]
  Syntax.Name parts -> resolve parts
  Syntax.Parameter _ -> failure node "Unsupported: unresolved symbolic parameter outside an identity row"
  Syntax.Fresh -> do
    candidate <- Trans.lift (Trans.lift source)
    case candidate of
      Left problem -> failure node ("Fresh allocation failed: " ++ problem)
      Right uuid -> do
        issued <- State.get
        if Set.member uuid issued
          then failure node "Fresh allocation failed: UUID source returned a previously allocated identity"
          else State.put (Set.insert uuid issued) >> pure [Tag (Core.TagId uuid)]
  Syntax.Tuple elements -> map Tuple . sequence <$> traverse evaluate elements
  Syntax.Relation rows -> do
    pieces <- traverse association rows
    pure [RelationValue (foldl union empty pieces)]
  Syntax.Apply target argument -> do
    targets <- evaluate target
    inputs <- evaluate argument
    relations <- traverse asRelation targets
    pure (concat [outputs relation input | relation <- relations, input <- inputs])
  Syntax.Unary operator operand -> do
    values <- evaluate operand >>= traverse asRelation
    pure (map (RelationValue . unary operator) values)
  Syntax.Binary operator left right -> do
    first <- evaluate left >>= traverse asRelation
    second <- evaluate right >>= traverse asRelation
    pure [RelationValue (binary operator f g) | f <- first, g <- second]
  where
    evaluate = expressionIn source scope environment
    resolve parts =
      let Environment bindings _ _ = environment
          candidates = [take depth scope ++ parts | depth <- reverse [0 .. length scope]]
      in case [values | key <- candidates, Just values <- [Map.lookup key bindings]] of
        values:_ -> pure values
        [] -> failure node ("Unbound name (forward/recursive definitions are not supported): " ++ List.intercalate "." parts)
    asRelation value = case value of
      RelationValue relation -> pure relation
      _ -> failure node "Expected a relation"
    association row = case Syntax.contents row of
      Syntax.Association input output -> case (Syntax.contents input, Syntax.contents output) of
        (Syntax.Parameter x, Syntax.Parameter y) | x == y -> pure identity
        _ -> do
          inputs <- evaluate input
          results <- evaluate output
          pure (canonical False (Map.fromListWith (++) [(x, [y]) | x <- inputs, y <- results]))

failure :: Monad m => Syntax.Located a -> String -> Evaluation m b
failure node = Trans.lift . Except.throwE . EvaluationError (Syntax.location node)

unique :: Ord a => [a] -> [a]
unique = Set.toAscList . Set.fromList

empty :: Relation
empty = Relation False Map.empty

identity :: Relation
identity = Relation True Map.empty

outputs :: Relation -> Value -> [Value]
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
union = combine (||) (\f g x -> outputs f x ++ outputs g x)

binary :: Syntax.Binary -> Relation -> Relation -> Relation
binary Syntax.Else = combine (||) $ \f g x -> case outputs f x of
  [] -> outputs g x
  values -> values
binary Syntax.Then = combine (&&) $ \f g x -> concatMap (outputs g) (outputs f x)

unary :: Syntax.Unary -> Relation -> Relation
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

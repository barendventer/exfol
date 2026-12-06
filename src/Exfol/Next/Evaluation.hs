{-# LANGUAGE GADTs #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Bootstrap pure evaluator. Grammar algorithms live in Exfol source.
-- Symbolic recursion is data until an explicit fueled interpreter is requested.
module Exfol.Next.Evaluation (Value (..), prepareValue, bounded, apply, single, probeValues, reconstructValue, prepareValueWith, prepareBindingsWith, boundedWith, probeValuesWith, reconstructValueIn, reconstructValuesIn, hasLogicalContext, Inspection (..), SavedLookup, inspectValuesWith, reconstructLookupIn) where

import Control.Monad (foldM)
import qualified Control.Monad.Trans.Reader as Reader
import qualified Control.Monad.Trans.Except as Except
import qualified Data.Functor.Identity as Identity
import qualified Data.Set as Set
import qualified Data.UUID.Types as UUID
import qualified Exfol.Fresh.Source as Fresh
import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Exfol.Next.Syntax as Syntax
import qualified Exfol.Next.Core as Core
import qualified Exfol.Next.XML as XML

data Key = Conditions | Required | Refinement [Int] | LogicalBinding Int | Source [String] | Generated Int | ModuleScope deriving (Eq, Ord, Show)
type Environment = Map.Map Key [Value]
data Value where
  Solved :: [(Int, Value)] -> Value -> Value
  Logical :: Int -> Value
  Restricted :: [(Value, Value)] -> Value -> Value
  Symbol :: UUID.UUID -> Value
  StringValue :: String -> Value
  IntegerValue :: Integer -> Value
  Row :: Value -> Value -> Value
  Cloud :: [Value] -> Value
  Rule :: Core.Expression -> Core.Expression -> Environment -> Value
  Operation :: String -> [Value] -> Value
  Sealed :: Value -> Value

-- | Inspection completion is separate from successful language values. A saved
-- lookup is not an argument, cloud member, or logical-variable solution.
data Inspection where
  CompleteInspection :: [Value] -> Inspection
  StoppedInspection :: SavedLookup -> Inspection
  deriving (Show)

-- | A finite application continuation. Evaluated leaves are successful values;
-- the tree itself is inspection machinery and is never an admitted value.
data Work where
  Evaluated :: Value -> Work
  Application :: Work -> Work -> Work
  deriving (Eq, Show)

data SavedLookup where
  SavedLookup :: Work -> Environment -> SavedLookup
  deriving (Show)

-- Clouds denote sets; rule equality here only recognizes identical scoped syntax.
instance Eq Value where
  Solved a x == Solved b y = a == b && x == y
  Logical a == Logical b = a == b
  Restricted a x == Restricted b y = a == b && x == y
  Symbol a == Symbol b = a == b
  StringValue a == StringValue b = a == b
  IntegerValue a == IntegerValue b = a == b
  Row k v == Row l w = k == l && v == w
  Cloud a == Cloud b
    | Just ka <- rowKeys a, Just kb <- rowKeys b,
      ka == kb, length ka == length (List.nub ka) = a == b
    | otherwise = a == b || (all (`elem` b) a && all (`elem` a) b)
  Rule p r e == Rule q s f = p == q && r == s && e == f
  Operation n a == Operation m b = n == m && a == b
  Sealed a == Sealed b = a == b
  Sealed a == b = a == b
  a == Sealed b = a == b
  _ == _ = False
deriving instance Show Value

-- Ordered unique-key tables have only one possible correspondence. Avoid
-- repeatedly comparing their nested values through general set membership.
rowKeys :: [Value] -> Maybe [Value]
rowKeys = mapM key
  where
    key (Row k _) = Just k
    key _ = Nothing

data EvaluationState = EvaluationState { nextLogical :: Int, logicalNames :: Map.Map Int String, fuel :: Int, identities :: Set.Set UUID.UUID, symbolNames :: Map.Map UUID.UUID [String], reservedNames :: Set.Set String }
type Evaluation m = State.StateT EvaluationState (Reader.ReaderT (Fresh.Source m) (Except.ExceptT String m))

tick :: Monad m => Evaluation m ()
tick = do
  state <- State.get
  if fuel state <= 0 then reject "evaluation reduction budget exhausted; unresolved work was not executed"
    else State.put state { fuel = fuel state - 1 }

reject :: Monad m => String -> Evaluation m a
reject = Trans.lift . Trans.lift . Except.throwE

bounded :: Evaluation Identity.Identity a -> Either String a
bounded action = Identity.runIdentity (boundedWith Fresh.unavailable action)

-- | Supply nominal allocation explicitly. Allocation is construction, not an
-- external effect handler; duplicate candidates are rejected without retry.
boundedWith :: Monad m => Fresh.Source m -> Evaluation m a -> m (Either String a)
boundedWith source action = Except.runExceptT (Reader.runReaderT
  (State.evalStateT action (EvaluationState 0 Map.empty 20000000 Set.empty Map.empty Set.empty)) source)

allocate :: Monad m => Evaluation m Value
allocate = do
  source <- Trans.lift Reader.ask
  candidate <- Trans.lift (Trans.lift (Trans.lift source)) >>= either reject pure
  state <- State.get
  if Set.member candidate (identities state) then reject "UUID source repeated a nominal identity"
    else do
      State.put state { identities = Set.insert candidate (identities state) }
      pure (Symbol candidate)

-- | Compile top-level nonrecursive bindings. No handler is available here.
-- The shared budget bounds syntax traversal, matching and beta reduction,
-- including alternative exploration. Unsupported syntax is refusal, not absence.
--
-- >>> import qualified Exfol.Next.Parser as Parser
-- >>> fmap (const "prepared") (either (Left . show) prepareValue (Parser.parseProgram "example" "main = IO.done;"))
-- Right "prepared"
prepareValue :: Syntax.Program -> Either String Value
prepareValue program = Identity.runIdentity (prepareValueWith Fresh.unavailable program)

prepareValueWith :: Monad m => Fresh.Source m -> Syntax.Program -> m (Either String Value)
prepareValueWith source program = fmap (fmap snd) (prepareBindingsWith source program)

-- | One preparation pass exposes driver-selected bindings alongside main.
-- The driver registers the actual symbols from this same evaluated environment.
prepareBindingsWith :: Monad m => Fresh.Source m -> Syntax.Program -> m (Either String ([([String], [Value])], Value))
prepareBindingsWith source program = boundedWith source $ do
  environment <- bindProgram program
  mainValue <- case Map.lookup (Source ["main"]) environment of
    Nothing -> reject "missing main binding"
    Just values -> concatMapM (refineStored environment) values >>= single
  pure ([(name, values) | (Source name, values) <- Map.toList environment], mainValue)

-- | Evaluate a query in sequential source scope, without requiring @main@ or
-- running external effect handlers. The source and query share one finite budget.
probeValues :: Syntax.Program -> Syntax.Expression -> Either String [Value]
probeValues program expression = fmap snd (Identity.runIdentity
  (probeValuesWith Fresh.unavailable program expression))

probeValuesWith :: Monad m => Fresh.Source m -> Syntax.Program -> Syntax.Expression -> m (Either String ([([String], [Value])], [Value]))
probeValuesWith source program expression = boundedWith source $ do
  environment <- bindProgram program
  (queryScope, query) <- prepareQuery environment expression
  values <- evaluate queryScope query >>= fmap List.nub . mapM materialize
  observed <- concatMapM (observeRefinements queryScope) values
  normalized <- concatMapM (normalizeContext Map.empty) observed
  let projected = List.nub (map project normalized)
  pure ([(name, members) | (Source name, members) <- Map.toList environment], projected)

-- | Inspect a result-position lookup without inventing a result value. Operands
-- become cached successful leaves or finite application continuations. Guards
-- and lexical sharing can expose result-position checkpoints; products, clouds,
-- unresolved guard conditions and mixed alternatives still refuse because their
-- continuation forms are not supplied by this slice.
-- Following a tail rule decreases the same finite reduction budget as ordinary
-- beta reduction. Reconstruction later visits saved finite values and does not
-- execute this lookup, replay allocation, or run an external handler.
inspectValuesWith :: Monad m => Fresh.Source m -> Syntax.Program -> Syntax.Expression
  -> m (Either String ([([String], [Value])], Inspection))
inspectValuesWith allocator program expression = boundedWith allocator $ do
  environment <- bindProgram program
  (queryScope, query) <- prepareQuery environment expression
  result <- inspectTail queryScope query
  normalized <- case result of
    CompleteInspection values -> do
      expanded <- mapM materialize values >>= concatMapM (observeRefinements queryScope)
        >>= concatMapM (normalizeContext Map.empty)
      pure (CompleteInspection (List.nub (map project expanded)))
    StoppedInspection lookupValue -> pure (StoppedInspection lookupValue)
  pure ([(name,members) | (Source name,members) <- Map.toList environment], normalized)

-- | Introductions in the submitted expression belong to a fresh query scope,
-- rather than an association pattern. Allocate each once before evaluation so
-- references in separate alternatives retain identity. Association/module and
-- quotation boundaries remain untouched; annotation arguments are inert.
-- Both traversals descend finite syntax, and allocation is bounded by the finite
-- number of introductions. Source bindings are immutable and are returned to
-- reconstruction separately, so query-local spellings never become assumed
-- extraction-scope names.
prepareQuery :: Monad m => Environment -> Syntax.Expression -> Evaluation m (Environment, Core.Expression)
prepareQuery environment expression = do
  (rewritten, introductions) <- visit expression
  scope <- foldM introduce environment introductions
  pure (scope, Core.lower rewritten)
  where
    introduce :: Monad n => Environment -> String -> Evaluation n Environment
    introduce scope name
      | Map.member (Source [name]) scope = reject ("parameter would shadow an existing name: " ++ name)
      | otherwise = do
          values <- evaluateBare scope Core.Free
          pure (Map.insert (Source [name]) values scope)
    visit :: Monad n => Syntax.Expression -> Evaluation n (Syntax.Expression, [String])
    visit node = do
      tick
      case node of
        Syntax.Introduce name -> pure (Syntax.Name [name], [name])
        Syntax.Array fields -> children Syntax.Array fields
        Syntax.Complete fields -> children Syntax.Complete fields
        Syntax.Choice members -> children Syntax.Choice members
        Syntax.Apply function argument -> binary Syntax.Apply function argument
        Syntax.Guard target _ | association target -> pure (node, [])
        Syntax.Guard target condition -> binary Syntax.Guard target condition
        Syntax.Not condition -> unary Syntax.Not condition
        Syntax.Select operand -> unary Syntax.Select operand
        Syntax.Import fresh target -> unary (Syntax.Import fresh) target
        Syntax.Annotated annotations target -> unary (Syntax.Annotated annotations) target
        _ -> pure (node, [])
    association :: Syntax.Expression -> Bool
    association (Syntax.Associate {}) = True
    association (Syntax.Annotated _ target) = association target
    association _ = False
    children :: Monad n => ([Syntax.Expression] -> Syntax.Expression) -> [Syntax.Expression]
      -> Evaluation n (Syntax.Expression, [String])
    children constructor nodes = do
      results <- mapM visit nodes
      pure (constructor (map fst results), concatMap snd results)
    unary :: Monad n => (Syntax.Expression -> Syntax.Expression) -> Syntax.Expression
      -> Evaluation n (Syntax.Expression, [String])
    unary constructor node = do
      (rewritten,names) <- visit node
      pure (constructor rewritten,names)
    binary :: Monad n => (Syntax.Expression -> Syntax.Expression -> Syntax.Expression)
      -> Syntax.Expression -> Syntax.Expression -> Evaluation n (Syntax.Expression, [String])
    binary constructor left right = do
      (first,firstNames) <- visit left
      (second,secondNames) <- visit right
      pure (constructor first second, firstNames ++ secondNames)

inspectTail :: Monad m => Environment -> Core.Expression -> Evaluation m Inspection
inspectTail environment _ | Just [] <- Map.lookup Required environment = pure (CompleteInspection [])
inspectTail environment expression = do
  tick
  case expression of
    Core.Apply function argument -> do
      allocating <- case Map.lookup Required environment of
        Just contexts | length contexts > 1 -> mayAllocate (Map.delete Required environment) expression
        _ -> pure False
      if allocating then CompleteInspection <$> evaluate environment expression else do
        functions <- inspectTail environment function
        arguments <- inspectTail environment argument
        case arguments of
          CompleteInspection values -> checkCallAllocation environment function values
          _ -> pure ()
        inspectApplication functions arguments
    Core.Guard (Core.Associate input _) _ | binds input ->
      CompleteInspection <$> evaluate environment expression
    Core.Guard target condition -> do
      admitted <- evaluate environment condition
      scopes <- concatMapM (admit environment) admitted
      case scopes of
        [] -> pure (CompleteInspection [])
        [scope] -> inspectTail scope target >>= attachInspection scope
        _ -> inspectTail (Map.insert Required [scopeResult scope (Cloud []) | scope <- scopes] environment) target
    Core.Share identifier computation body -> do
      values <- evaluate environment computation
      inspectTail (Map.insert (Generated identifier) values environment) body
    _ -> CompleteInspection <$> evaluate environment expression

inspectApply :: Monad m => Value -> Value -> Evaluation m Inspection
inspectApply function argument = do
  tick
  scopes <- admit Map.empty function >>= concatMapM (`admit` argument)
  mapM (\scope -> inspectBare (resolve scope (bare function)) (resolve scope (bare argument))
    >>= attachInspection scope) scopes >>= combineInspection
  where
    inspectBare target actual = case target of
      Logical _ -> pure (StoppedInspection (SavedLookup (Application (Evaluated target) (Evaluated actual)) Map.empty))
      Sealed interface -> inspectApply interface actual
      Cloud members -> mapM (`inspectApply` actual) members >>= combineInspection
      Rule input output captured -> do
        scopes <- match captured input actual
        allocating <- if length scopes > 1 then mayAllocate captured output else pure False
        if allocating then do
          let readsParameters = referencesToParameters (localNames input) output /= output
          if readsParameters then reject "allocation under distinct parameter matches requires structural occurrence sharing"
            else inspectTail (Map.insert Required [scopeResult scope (Cloud []) | scope <- scopes] captured) output
        else mapM (\scope -> inspectTail scope output >>= attachInspection scope) scopes >>= combineInspection
      _ -> CompleteInspection <$> applyBare target actual

-- | Build the remaining application around a pending operand. Obtaining no
-- values at either position proves absence; a pending operand supplies no value
-- that could be passed to an ignoring function. Multiple alternative worlds need
-- a separate outcome-combination representation and remain an honest refusal.
inspectApplication :: Monad m => Inspection -> Inspection -> Evaluation m Inspection
inspectApplication (CompleteInspection []) _ = pure (CompleteInspection [])
inspectApplication _ (CompleteInspection []) = pure (CompleteInspection [])
inspectApplication (CompleteInspection functions) (CompleteInspection arguments) =
  sequence [inspectApply f a | f <- functions, a <- arguments] >>= combineInspection
inspectApplication (StoppedInspection saved) (CompleteInspection [argument]) =
  continueApplication FunctionPosition saved argument
inspectApplication (CompleteInspection [function]) (StoppedInspection saved) =
  continueApplication ArgumentPosition saved function
inspectApplication _ _ = reject "multiple pending application operands or alternatives require joint continuation composition"

data Position where
  FunctionPosition :: Position
  ArgumentPosition :: Position

continueApplication :: Monad m => Position -> SavedLookup -> Value -> Evaluation m Inspection
continueApplication position (SavedLookup work saved) value = do
  scopes <- admit saved value
  mapM (\scope -> do
    refreshed <- refreshWork scope work
    let actual = resolve scope (bare value)
        assemble pending operand = case position of
          FunctionPosition -> Application pending (Evaluated operand)
          ArgumentPosition -> Application (Evaluated operand) pending
    case refreshed of
      StoppedInspection (SavedLookup pending next) -> pure (StoppedInspection
        (SavedLookup (assemble pending (resolve next actual)) next))
      CompleteInspection values -> case position of
        FunctionPosition -> inspectApplication (CompleteInspection values) (CompleteInspection [scopeResult scope actual])
        ArgumentPosition -> inspectApplication (CompleteInspection [scopeResult scope actual]) (CompleteInspection values)) scopes
    >>= combineInspection

-- A later operand can refine a previously unknown callee. Resume only if the
-- immutable substitution actually changes saved leaves; unchanged checkpoints
-- must not trigger a resume/build loop. Evaluated leaves are never re-executed.
-- Traversal consumes a finite Work tree; any newly enabled beta reduction uses
-- the existing common reduction budget and occurs-checked finite substitutions.
refreshWork :: Monad m => Environment -> Work -> Evaluation m Inspection
refreshWork scope work =
  let resolved = resolveWork scope work
  in if resolved == work then pure (StoppedInspection (SavedLookup resolved scope))
    else resumeWork scope resolved

resumeWork :: Monad m => Environment -> Work -> Evaluation m Inspection
resumeWork scope work = do
  tick
  case work of
    Evaluated value -> pure (CompleteInspection [scopeResult scope (resolve scope value)])
    Application function argument -> do
      functions <- resumeWork scope function
      arguments <- resumeWork scope argument
      inspectApplication functions arguments

resolveWork :: Environment -> Work -> Work
resolveWork scope work = case work of
  Evaluated value -> Evaluated (resolve scope value)
  Application function argument -> Application (resolveWork scope function) (resolveWork scope argument)

workValues :: Work -> [Value]
workValues work = case work of
  Evaluated value -> [value]
  Application function argument -> workValues function ++ workValues argument

attachInspection :: Monad m => Environment -> Inspection -> Evaluation m Inspection
attachInspection scope result = case result of
  CompleteInspection values -> CompleteInspection <$> concatMapM (attach scope) values
  StoppedInspection (SavedLookup work saved) -> do
    scopes <- admit scope (scopeResult saved (Cloud []))
    mapM (\next -> refreshWork next work) scopes >>= combineInspection

combineInspection :: Monad m => [Inspection] -> Evaluation m Inspection
combineInspection results = case [saved | StoppedInspection saved <- results] of
  [] -> pure (CompleteInspection (List.nub (concat [values | CompleteInspection values <- results])))
  [saved] | null (concat [values | CompleteInspection values <- results]) -> pure (StoppedInspection saved)
  _ -> reject "mixed or multiple stopped alternatives require a reusable continuation representation"

-- | Reconstruct an interrupted application from evaluated operands in one shared
-- lexical scope. Nominal identities must already have names in the extraction
-- scope; anonymous allocation cannot be represented by replaying @new@.
reconstructLookupIn :: [([String], [Value])] -> SavedLookup -> Either String Syntax.Expression
reconstructLookupIn bindings (SavedLookup work scope) = bounded $ do
  registerBindings bindings
  values <- normalizeContext Map.empty (scopeResult scope
    (Cloud [Row (IntegerValue index) value | (index,value) <- zip [0..] (workValues work)]))
  packaged <- case values of
    [value] -> pure (project value)
    _ -> reject "stopped computation has no unique joint context"
  names <- logicalScope packaged
  body <- workSource names packaged
  pure (bindLogicalScope names body)
  where
    workSource occupied value = case value of
      Solved equations result -> do
        body <- workSource occupied result
        tests <- mapM (\(identifier,target) -> equalitySource occupied (Logical identifier,target)) equations
        pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice (map Syntax.Not tests)))))
      Restricted conditions result -> do
        body <- workSource occupied result
        tests <- mapM (equalitySource occupied) conditions
        pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice tests))))
      Cloud members -> do
        let operands = [operand | Row _ operand <- members]
            expected = [IntegerValue index | index <- [0..toInteger (length (workValues work)) - 1]]
        if rowKeys members /= Just expected then reject "invalid stopped computation operand representation" else do
          (source,remaining) <- emit occupied work operands
          if null remaining then pure source else reject "unused stopped computation operands"
      _ -> reject "invalid stopped computation context"
    emit occupied node operands = case (node,operands) of
      (Evaluated _,value:remaining) -> do
        source <- sourceIn occupied value
        pure (source,remaining)
      (Application function argument,_) -> do
        (functionSource,afterFunction) <- emit occupied function operands
        (argumentSource,remaining) <- emit occupied argument afterFunction
        pure (Syntax.Apply functionSource argumentSource,remaining)
      _ -> reject "missing stopped computation operand"
    equalitySource occupied (left,right) = do
      key <- sourceIn occupied left
      input <- sourceIn occupied right
      pure (Syntax.Apply (Syntax.Associate key (Syntax.Choice [])) input)

-- | Reconstruction is relative to the extraction scope. Existing nominal names
-- are references, never UUID literals or fresh allocation replay.
reconstructValueIn :: [([String], [Value])] -> Value -> Either String Syntax.Expression
reconstructValueIn bindings value = bounded $ do
  registerBindings bindings
  valueSource value

registerBindings :: Monad m => [([String], [Value])] -> Evaluation m ()
registerBindings bindings = State.modify' (\state -> state { symbolNames = Map.fromList
  (concat [concatMap (namedSymbols path) members | (path, members) <- bindings]),
    reservedNames = Set.union (reservedNames state) (Set.fromList [root | (root:_,_) <- bindings]) })
  where
    namedSymbols path (Symbol identifier) = [(identifier, path)]
    namedSymbols path (Sealed interface) = namedSymbols path interface
    namedSymbols path (Cloud members) = concat
      [namedSymbols (path ++ [name]) member | Row (StringValue name) member <- members]
    namedSymbols path (Solved _ result) = namedSymbols path result
    namedSymbols path (Restricted _ result) = namedSymbols path result
    namedSymbols _ _ = []

-- | Reconstruct alternative results inside one lexical allocation scope.
-- This preserves correlations carried by variables shared between alternatives.
reconstructValuesIn :: [([String], [Value])] -> [Value] -> Either String Syntax.Expression
reconstructValuesIn bindings values = bounded $ do
  registerBindings bindings
  names <- logicalScope (Cloud values)
  body <- case values of
    [value] -> sourceIn names value
    _ -> Syntax.Select . Syntax.Choice <$> mapM (sourceIn names) values
  pure (bindLogicalScope names body)

hasLogicalContext :: Value -> Bool
hasLogicalContext = not . null . logicalIds

-- | Reconstruct closed data and scoped closures. Nominal values require the
-- extraction-scope variant; runtime constructors refuse rather than invent names.
reconstructValue :: Value -> Either String Syntax.Expression
reconstructValue = bounded . valueSource

-- Closed module interfaces retain captured environments in their rule values.
-- Logical exports are refused until whole-context import freshening is available.
-- Local free expressions are supported, but retained logical contexts
-- cannot cross sealing yet; nominal allocation requires an injected source.
bindProgram :: Monad m => Syntax.Program -> Evaluation m Environment
bindProgram (Syntax.Program declarations) = fst <$> bindDeclarations Map.empty declarations

bindDeclarations :: Monad m => Environment -> [Syntax.Declaration] -> Evaluation m (Environment, [Value])
bindDeclarations initial declarations = do
  (environment, exports) <- foldM bind (initial, []) declarations
  retained <- concatMapM (refineStored environment) exports
  pure (environment, retained)
  where
    bind (environment, exports) declaration = do
      tick
      case declaration of
        Syntax.Bind name expression -> do
          values <- evaluate environment (Core.lower expression) >>= mapM materialize
          let previous = [result | Row (StringValue key) result <- exports, key == name]
              combined = List.nub (previous ++ values)
          let next = Map.insert (Source [name]) combined environment
              contexts = [scopeResult scope (Cloud []) | value <- values,
                scope <- contextsPure value]
              inputs = expressionLogicalIds environment (Core.lower expression)
              dependencies = List.nub (if null inputs then concatMap logicalIds values else inputs)
              required
                | not (null dependencies) && (null values || any contextual values) =
                    retainRefinement dependencies contexts next
                | otherwise = next
          pure (required,
            exports ++ [Row (StringValue name) value | value <- values])
        Syntax.Namespace name children -> do
          let previous = case Map.lookup (Source [name]) environment of
                Just [Cloud members] -> members
                _ -> []
              scope = foldl (\current (key, values) -> Map.insert (Source [key]) values current)
                environment [(key, [result | Row (StringValue other) result <- previous, other == key])
                  | key <- List.nub [key | Row (StringValue key) _ <- previous]]
          (_, members) <- bindDeclarations scope children
          let value = Cloud (List.nub (previous ++ members))
          pure (Map.insert (Source [name]) [value] environment,
            exports ++ [Row (StringValue name) value])
        Syntax.Spread expression -> do
          values <- evaluate environment (Core.lower expression)
          members <- fmap concat (mapM interfaceMembers values)
          pure (environment, List.nub (exports ++ members))
        Syntax.AnnotatedDeclaration _ target -> bind (environment, exports) target
    interfaceMembers row@Row {} = pure [row]
    interfaceMembers rule@Rule {} = pure [rule]
    interfaceMembers (Cloud members) = pure members
    interfaceMembers (Sealed value) = interfaceMembers value
    interfaceMembers _ = reject "namespace spread requires an interface relation"

single :: Monad m => [Value] -> Evaluation m Value
single values = do
  normalized <- concatMapM (normalizeContext Map.empty) values
  case List.nub (map project normalized) of
    [value] | not (null (logicalIds value)) -> reject "strict value-only API cannot retain a logical context"
            | otherwise -> pure value
    [] -> reject "I/O computation produced no request or result"
    _ -> reject "ambiguous I/O: multiple results require an explicit branch policy"

evaluate :: Monad m => Environment -> Core.Expression -> Evaluation m [Value]
evaluate environment expression = do
  case Map.lookup Required environment of
    Just [] -> pure []
    Just contexts -> do
      let lexical = Map.delete Required environment
      if independent lexical expression then do
        outputs <- evaluateBare lexical expression
        fmap List.nub $ concatMapM (\context -> do
          scopes <- admit lexical context
          concatMapM (\scope -> concatMapM (attach scope) outputs) scopes) contexts
      else do
        allocating <- mayAllocate lexical expression
        if allocating && length contexts > 1 then sharedConstruction environment lexical contexts expression
        else fmap (List.nub . concat) $ mapM (\context -> do
          scopes <- admit lexical context
          fmap concat (mapM (\scope -> map (scopeResult scope) <$> evaluateBare scope expression) scopes)) contexts
    Nothing -> evaluateBare environment expression

-- | Distribute construction over immutable logical worlds without replaying its
-- source occurrences. Each child expression is evaluated once with the joint
-- context; only saved values are then combined. Recursion descends finite syntax.
-- Dependent calls that themselves allocate are refused: duplicating their body
-- per world, or replaying a positional effect trace, would change nominal identity.
sharedConstruction :: Monad m => Environment -> Environment -> [Value] -> Core.Expression -> Evaluation m [Value]
sharedConstruction environment lexical contexts expression = do
  outputs <- case expression of
    Core.Choice _ -> evaluateBare environment expression
    Core.Associate input _ | not (binds input) -> evaluateBare environment expression
    Core.Guard target condition -> do
      admitted <- evaluate environment condition
      scopes <- concatMapM (admit lexical) admitted
      if null scopes then pure [] else
        evaluate (Map.insert Required [scopeResult scope (Cloud []) | scope <- scopes] lexical) target
    Core.Share identifier computation body -> do
      values <- evaluate environment computation
      evaluate (Map.insert (Generated identifier) values environment) body
    Core.Select operand -> do
      values <- evaluate environment operand
      concatMapM (precipitate lexical) values
    Core.Apply function _ -> do
      pureCall <- stableExpression lexical function
      if pureCall then evaluateBare environment expression
        else reject "allocation in a call under distinct logical contexts requires structural occurrence sharing"
    Core.Not condition -> do
      admitted <- evaluate environment condition
      scopes <- negateResults lexical admitted
      pure [scopeResult scope (Cloud []) | scope <- scopes]
    Core.Name _ -> evaluateBare lexical expression
    Core.Local _ -> evaluateBare lexical expression
    _ -> reject "allocation under distinct required contexts needs structural occurrence sharing"
  fmap List.nub $ concatMapM (\context -> do
    scopes <- admit lexical context
    concatMapM (\scope -> concatMapM (attach scope) outputs) scopes) contexts

evaluateBare :: Monad m => Environment -> Core.Expression -> Evaluation m [Value]
evaluateBare environment expression = do
  tick
  case expression of
    Core.Free -> do
      state <- State.get
      State.put state { nextLogical = nextLogical state + 1 }
      pure [Logical (nextLogical state)]
    Core.Text text -> pure [StringValue text]
    Core.New -> (:[]) <$> allocate
    Core.Number number -> pure [IntegerValue number]
    Core.Name name -> case Map.lookup (Source name) environment of
      Just values -> concatMapM (refineStored environment . resolve environment) values
      Nothing | root:_:_ <- name, Map.member (Source [root]) environment -> qualifiedName environment name
      Nothing -> case name of
        ["Rec", operation] | elem operation ["return", "call", "bind", "or", "run", "runWith"] -> pure [Operation ("Rec." ++ operation) []]
        ["Text", operation] | elem operation ["characters", "fromCharacters"] -> pure [Operation ("Text." ++ operation) []]
        ["Data", "source"] -> pure [Operation "Data.source" []]
        ["XML", operation] | elem operation ["rename", "setAttribute", "deleteAttribute", "extract", "requireTag", "updateAttribute", "attributeValue"] -> pure [Operation ("XML." ++ operation) []]
        ["IO", operation] | operation `elem` operations -> pure [Operation operation []]
        _ -> qualifiedName environment name
    Core.Module _ declarations -> do
      (_, exports) <- bindDeclarations (Map.insert ModuleScope [] environment) declarations
      if any hasLogicalContext exports then reject "logical module sealing requires whole-context freshening" else pure ()
      pure [Sealed (Cloud (List.nub exports))]
    Core.Import fresh target -> do
      if Map.member ModuleScope environment then pure () else reject "import requires an enclosing module boundary"
      values <- evaluate environment target
      if fresh then reject "generative import requires nominal ownership support" else
        mapM importClosed values
    Core.Local identifier -> maybe (reject "unbound elaborator reference") pure
      (Map.lookup (Generated identifier) environment)
    Core.Share identifier value body -> do
      values <- evaluate environment value
      evaluate (Map.insert (Generated identifier) values environment) body
    Core.Guard (Core.Associate input output) condition | binds input ->
      pure [Rule input (Core.Guard output condition) environment]
    Core.Guard target condition -> do
      admitted <- evaluate environment condition
      scopes <- concatMapM (admit environment) admitted
      case scopes of
        [] -> pure []
        [scope] -> map (scopeResult scope) <$> evaluate scope target
        _ -> evaluate (Map.insert Required [scopeResult scope (Cloud []) | scope <- scopes] environment) target
    Core.Not condition -> do
      admitted <- evaluate environment condition
      scopes <- negateResults environment admitted
      pure [scopeResult scope (Cloud []) | scope <- scopes]
    Core.Choice expressions -> do
      members <- List.nub . concat <$> mapM (evaluate environment) expressions
      (:[]) <$> materialize (Cloud members)
    Core.Select operand -> do
      values <- evaluate environment operand
      fmap (List.nub . concat) $ mapM (precipitate environment) values
    Core.Associate inputPattern outputExpression
      | binds inputPattern -> pure [Rule inputPattern outputExpression environment]
      | otherwise -> do
          keys <- evaluate environment inputPattern >>= mapM materialize
          results <- evaluate environment outputExpression >>= mapM materialize
          fmap concat $ sequence [do
            scopes <- admit environment key >>= concatMapM (`admit` result)
            pure [scopeResult scope (Row (resolve scope (bare key)) (resolve scope (bare result))) | scope <- scopes]
            | key <- keys, result <- results]
    Core.Apply function argument -> do
      functions <- evaluate environment function
      arguments <- evaluate environment argument
      checkCallAllocation environment function arguments
      fmap (List.nub . concat) $ sequence [apply f a | f <- functions, a <- arguments]
    _ -> reject "unresolved expression: the I/O prototype is not the general family evaluator"
  where
    operations :: [String]
    operations = ["done", "readLine", "readText", "readFile", "write", "writeLine", "writeError", "writeFile", "appendFile", "transaction", "fail"]

-- | Selection keeps the existence obligations of its cloud. The raw-cloud
-- fast path preserves large ground parser streams; wrapper admission only
-- combines immutable contexts and never re-evaluates the operand.
precipitate :: Monad m => Environment -> Value -> Evaluation m [Value]
precipitate _ (Cloud members) = pure members
precipitate environment value = do
  scopes <- admit environment value
  concatMapM (\scope -> case resolve scope (bare value) of
    Cloud members -> concatMapM (attach scope) members
    _ -> reject "precipitation requires a cloud") scopes

-- Qualification traverses ordinary interface associations. The sealed wrapper
-- records import eligibility; it does not alter relational application behavior.
qualifiedName :: Monad m => Environment -> [String] -> Evaluation m [Value]
qualifiedName environment (root:members@(_:_)) = case Map.lookup (Source [root]) environment of
  Nothing -> reject ("unresolved name: " ++ List.intercalate "." (root:members))
  Just roots -> do
    retained <- concatMapM (refineStored environment) roots
    foldM (\values member -> fmap (List.nub . concat)
      (mapM (`apply` StringValue member) values)) retained members
qualifiedName _ name = reject ("unresolved name: " ++ List.intercalate "." name)

importClosed :: Monad m => Value -> Evaluation m Value
importClosed value@(Sealed _) = pure value
importClosed _ = reject "import requires a sealed module definition"

apply :: Monad m => Value -> Value -> Evaluation m [Value]
apply function argument = do
  tick
  scopes <- admit Map.empty function >>= concatMapM (`admit` argument)
  fmap (List.nub . concat) $ mapM (\scope -> do
    outputs <- applyBare (resolve scope (bare function)) (resolve scope (bare argument))
    fmap concat (mapM (attach scope) outputs)) scopes

applyBare :: Monad m => Value -> Value -> Evaluation m [Value]
applyBare function argument =
  case function of
    Sealed interface -> apply interface argument
    Row key result -> do
      scopes <- unify Map.empty key argument
      pure [scopeResult scope (resolve scope result) | scope <- scopes]
    Operation operation arguments -> construct operation (arguments ++ [argument])
    Rule inputPattern outputExpression environment -> do
      scopes <- match environment inputPattern argument
      allocating <- if length scopes > 1 then mayAllocate environment outputExpression else pure False
      if allocating then do
        let readsParameters = referencesToParameters (localNames inputPattern) outputExpression /= outputExpression
        if readsParameters then reject "allocation under distinct parameter matches requires structural occurrence sharing"
        else evaluate (Map.insert Required [scopeResult scope (Cloud []) | scope <- scopes] environment) outputExpression
      else fmap (List.nub . concat) (mapM (\scope -> evaluate scope outputExpression >>= mapM materialize >>= pure . map (scopeResult scope)) scopes)
    Cloud members -> fmap (List.nub . concat) (mapM (`apply` argument) members)
    Logical _ -> reject "application of an unresolved logical variable remains unresolved"
    _ -> pure []

-- Pure XML bridge. Documents do not become a new family value kind.
-- Required matches are logical failure; malformed XML is refusal.
construct :: Monad m => String -> [Value] -> Evaluation m [Value]
construct operation arguments = case (operation, arguments) of
  ("Text.characters", [StringValue text]) -> pure [foldr cons (Cloud []) (map (StringValue . pure) text)]
  ("Text.fromCharacters", [list]) -> do
    characters <- listValues list
    text <- mapM character characters
    pure [StringValue text]
  ("Data.source", [value]) -> do
    expression <- valueSource value
    pure [StringValue (Syntax.renderExpression expression)]
  ("Rec.run", [machine, entry, argument]) -> invoke machine entry argument
  ("Rec.runWith", [IntegerValue budget, machine, entry, argument]) -> do
    state <- State.get
    let available = fuel state
    if budget < 0 then reject "negative evaluator budget" else do
      let allocated = fromInteger (min budget (toInteger available))
      (answers, remaining) <- Trans.lift (State.runStateT (invoke machine entry argument) state { fuel = allocated })
      State.put remaining { fuel = available - (allocated - fuel remaining) }
      pure answers
  ("XML.rename", [StringValue old, StringValue new, StringValue source]) ->
    edit source (XML.rename old new)
  ("XML.setAttribute", [StringValue tag, StringValue key, StringValue value, StringValue source]) ->
    edit source (XML.setAttribute tag key value)
  ("XML.updateAttribute", [StringValue tag, StringValue key, StringValue value, StringValue source]) ->
    edit source (XML.updateAttribute tag key value)
  ("XML.attributeValue", [StringValue tag, StringValue key, StringValue source]) -> do
    document <- either reject pure (XML.parse source)
    pure [StringValue (XML.attributeValue tag key document)]
  ("XML.deleteAttribute", [StringValue tag, StringValue key, StringValue source]) ->
    edit source (Right . XML.deleteAttribute tag key)
  ("XML.extract", [StringValue tag, StringValue source]) -> do
    document <- either reject pure (XML.parse source)
    pure [StringValue (XML.extract tag document)]
  ("XML.requireTag", [StringValue tag, StringValue source]) -> do
    document <- either reject pure (XML.parse source)
    pure (if XML.hasTag tag document then [StringValue source] else [])
  _ -> pure [Operation operation arguments]
  where
    edit source transform = do
      document <- either reject pure (XML.parse source)
      result <- either reject pure (transform document)
      pure [StringValue (XML.render result)]

binds :: Core.Expression -> Bool
binds expression = case expression of
  Core.Introduce _ -> True
  Core.Choice xs -> any binds xs
  Core.Apply f a -> binds f || binds a
  Core.Associate p r -> binds p || binds r
  Core.Guard v c -> binds v || binds c
  Core.Not x -> binds x
  Core.Select x -> binds x
  Core.Share _ x y -> binds x || binds y
  _ -> False

-- Temporary text marshalling observes indexed cons cells independently of row
-- order. Pattern matching below does not use this host representation adapter.
arrayFields :: Monad m => Value -> Evaluation m (Maybe [Value])
arrayFields (Cloud rows) | all isRow rows = do
  let indexed = [(key, result) | Row key result <- rows]
      keys = map fst indexed
      expected = map IntegerValue [0 .. toInteger (length indexed) - 1]
  if length (List.nub keys) /= length keys then reject "character-list observation requires single-valued indices"
    else pure (if all (\key -> elem key keys) expected then mapM (\key -> lookup key indexed) expected else Nothing)
  where
    isRow Row {} = True
    isRow _ = False
arrayFields (Cloud _) = reject "non-table character-list observation remains unresolved"
arrayFields _ = pure Nothing

-- | Lists are ordinary indexed relations: {} or (head, tail). These helpers
-- marshal the temporary host string representation; they contain no lexical
-- classes, token recognition, grammar productions or application algorithms.
cons :: Value -> Value -> Value
cons headValue tailValue = Cloud [Row (IntegerValue 0) headValue, Row (IntegerValue 1) tailValue]

listValues :: Monad m => Value -> Evaluation m [Value]
listValues value = do
  tick
  fields <- arrayFields value
  case fields of
    Just [] -> pure []
    Just [h,t] -> (h:) <$> listValues t
    _ -> reject "expected a finite cons-list relation"

character :: Monad m => Value -> Evaluation m Char
character (StringValue [c]) = pure c
character _ = reject "expected a single-character text value"

-- Names emitted for logical binders must avoid nominal extraction references.
-- These names are source binders, whereas reserved roots denote existing values.
logicalScope :: Monad m => Value -> Evaluation m [String]
logicalScope value = do
  reserved <- reservedNames <$> State.get
  let ids = List.nub (logicalIds value)
      candidates = ["free" ++ show n | n <- [(0::Int)..]]
      names = take (length ids) (filter (`Set.notMember` reserved) candidates)
  State.modify' (\state -> state { logicalNames = Map.fromList (zip ids names) })
  pure names

bindLogicalScope :: [String] -> Syntax.Expression -> Syntax.Expression
bindLogicalScope names body = foldr (\name result ->
  Syntax.Apply (Syntax.Associate (Syntax.Introduce name) result) Syntax.Free) body names

valueSource :: Monad m => Value -> Evaluation m Syntax.Expression
valueSource original = do
  value <- materialize original
  names <- logicalScope value
  body <- sourceIn names value
  pure (bindLogicalScope names body)

-- Reconstruction substitutes immutable captures and alpha-renames every local
-- binder away from its enclosing scope. It never resolves a capture using the
-- inspection caller's environment. Generated sharing is expanded only in this
-- pure fragment; unknown/runtime constructors remain explicit refusals.
sourceIn :: Monad m => [String] -> Value -> Evaluation m Syntax.Expression
sourceIn occupied value = do
  tick
  case value of
    Solved bindings result -> do
      body <- sourceIn occupied result
      tests <- mapM (\(identifier, target) -> do
        left <- sourceIn occupied (Logical identifier)
        right <- sourceIn occupied target
        pure (Syntax.Apply (Syntax.Associate left (Syntax.Choice [])) right)) bindings
      pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice (map Syntax.Not tests)))))
    Logical identifier -> do
      names <- logicalNames <$> State.get
      maybe (reject "logical variable escaped reconstruction scope") (pure . Syntax.Name . pure) (Map.lookup identifier names)
    Restricted conditions result -> do
      body <- sourceIn occupied result
      tests <- mapM (\(a,b) -> do
        left <- sourceIn occupied a
        right <- sourceIn occupied b
        pure (Syntax.Apply (Syntax.Associate left (Syntax.Choice [])) right)) conditions
      pure (Syntax.Guard body (Syntax.Not (Syntax.Select (Syntax.Choice tests))))
    Symbol identifier -> do
      names <- symbolNames <$> State.get
      maybe (reject "nominal source reconstruction requires its extraction-scope binding")
        (pure . Syntax.Name) (Map.lookup identifier names)
    StringValue text -> pure (Syntax.Text text)
    IntegerValue number -> pure (Syntax.Number number)
    Cloud members -> Syntax.Choice <$> mapM (sourceIn occupied) members
    Row key result -> Syntax.Associate <$> sourceIn occupied key <*> sourceIn occupied result
    Operation _ _ -> reject "use the source plan to reconstruct symbolic runtime operations"
    Sealed (Cloud members) -> Syntax.Module "Reconstructed" <$> mapM memberSource members
    Sealed _ -> reject "invalid sealed interface"
    Rule input output captured -> do
      reserved <- reservedNames <$> State.get
      ruleSource (Set.toList reserved ++ occupied) captured Map.empty Map.empty input output
  where
    memberSource (Row (StringValue name) result) = Syntax.Bind name <$> sourceIn occupied result
    memberSource _ = reject "module interface has a non-name export key"

ruleSource :: Monad m => [String] -> Environment -> Map.Map String String -> Map.Map Int Syntax.Expression -> Core.Expression -> Core.Expression -> Evaluation m Syntax.Expression
ruleSource occupied captured enclosing shared input output = do
  let locals = List.nub (localNames input)
      candidates = ["q" ++ show n | n <- [(0::Int)..]]
      names = take (length locals) (filter (`notElem` occupied) candidates)
      renaming = Map.union (Map.fromList (zip locals names)) enclosing
      used = occupied ++ names
  Syntax.Associate <$> coreSource used captured renaming shared True input
    <*> coreSource used captured renaming shared False output

coreSource :: Monad m => [String] -> Environment -> Map.Map String String -> Map.Map Int Syntax.Expression -> Bool -> Core.Expression -> Evaluation m Syntax.Expression
coreSource occupied captured renaming shared patternContext expression = do
  tick
  let recur = coreSource occupied captured renaming shared patternContext
      capturedSource values = case values of
        [value] -> sourceIn occupied value
        _ -> Syntax.Select . Syntax.Choice <$> mapM (sourceIn occupied) values
  case expression of
    Core.Name [name] | Just renamed <- Map.lookup name renaming -> pure (Syntax.Name [renamed])
    Core.Name name -> case Map.lookup (Source name) captured of
      Just values -> capturedSource values
      Nothing -> qualifiedName captured name >>= capturedSource
    Core.Local identifier -> case Map.lookup identifier shared of
      Just source -> pure source
      Nothing -> maybe (reject "missing captured generated reference") capturedSource
        (Map.lookup (Generated identifier) captured)
    Core.Introduce name -> case Map.lookup name renaming of
      Just renamed -> pure (Syntax.Introduce renamed)
      Nothing -> reject "missing association binder during reconstruction"
    Core.Number number -> pure (Syntax.Number number)
    Core.Text text -> pure (Syntax.Text text)
    Core.New -> reject "cannot replay nominal allocation during reconstruction"
    Core.Free -> pure Syntax.Free
    Core.Choice members -> Syntax.Choice <$> mapM recur members
    Core.Apply f x -> Syntax.Apply <$> recur f <*> recur x
    Core.Associate input output
      | patternContext -> Syntax.Associate <$> recur input <*> recur output
      | otherwise -> ruleSource occupied captured renaming shared input output
    Core.Guard target condition -> Syntax.Guard <$> recur target <*> recur condition
    Core.Not condition -> Syntax.Not <$> recur condition
    Core.Select operand -> Syntax.Select <$> recur operand
    Core.Share identifier computation body -> do
      source <- recur computation
      coreSource occupied captured renaming (Map.insert identifier source shared) patternContext body
    -- Preserve a nested module's lexical declarations by resolving it before
    -- emitting source. Parameter-dependent module bodies require the elaborator.
    Core.Module _ _ -> evaluate captured expression >>= capturedSource
    Core.Import _ _ -> evaluate captured expression >>= capturedSource
    Core.Unsupported _ -> reject "unsupported expression during closure reconstruction"

-- | Generic relational request interpreter. Rec.call constructs data; only an
-- explicit Rec.run interprets it. Every transition/application consumes the
-- same finite reduction budget. Exhaustion refuses evaluation, never proves
-- failure. No grammar or input-specific decrease test is built into this engine.
invoke :: Monad m => Value -> Value -> Value -> Evaluation m [Value]
invoke machine entry argument = do
  tick
  targets <- apply machine entry
  requestsToRun <- fmap concat (mapM (\target -> apply target argument) targets)
  fmap (List.nub . concat) (mapM (drive machine) requestsToRun)

drive :: Monad m => Value -> Value -> Evaluation m [Value]
drive machine request = do
  tick
  case request of
    Operation "Rec.return" [value] -> pure [value]
    Operation "Rec.call" [entry, argument] -> invoke machine entry argument
    Operation "Rec.bind" [pending, continuation] -> do
      answers <- drive machine pending
      following <- fmap concat (mapM (apply continuation) answers)
      fmap (List.nub . concat) (mapM (drive machine) following)
    Operation "Rec.or" [Cloud alternatives] -> fmap (List.nub . concat) (mapM (drive machine) alternatives)
    _ -> reject "expected a symbolic recursive computation"

-- | Exact unordered relation-pattern matching. Each association consumes one
-- candidate member; all finite correspondences are explored. Binders in row
-- outputs extend the same scope as binders in keys. The recursion decreases the
-- remaining pattern/member count; the shared budget also bounds permutations.
match :: Monad m => Environment -> Core.Expression -> Value -> Evaluation m [Environment]
match environment patternExpression value = do
  tick
  case value of
    Solved {} -> admit environment value >>= concatMapM (\scope -> match scope patternExpression (resolve scope (bare value)))
    Restricted {} -> admit environment value >>= concatMapM (\scope -> match scope patternExpression (resolve scope (bare value)))
    _ -> matchBare environment patternExpression value

matchBare :: Monad m => Environment -> Core.Expression -> Value -> Evaluation m [Environment]
matchBare environment patternExpression value =
  case patternExpression of
    Core.Introduce name
      | Map.member (Source [name]) environment -> reject ("parameter would shadow an existing name: " ++ name)
      | otherwise -> pure [Map.insert (Source [name]) [value] environment]
    Core.Apply function inputPattern -> do
      relations <- evaluate environment function
      candidates <- fmap (List.nub . concat) (mapM (`preimages` value) relations)
      fmap concat (mapM (match environment inputPattern) candidates)
    Core.Share identifier computation body -> do
      values <- evaluate environment computation
      match (Map.insert (Generated identifier) values environment) body value
    Core.Choice patterns -> case resolve environment value of
      Cloud members -> do
        expanded <- fmap concat (mapM (expandPattern environment) patterns)
        matchMembers environment (List.nub expanded) (List.nub members)
      _ -> pure []
    Core.Associate key result -> case resolve environment value of
      Row actualKey actualResult -> do
        scopes <- match environment key actualKey
        fmap concat (mapM (\scope -> match scope result actualResult) scopes)
      Rule {} -> reject "matching symbolic association structure remains unresolved"
      _ -> pure []
    Core.Guard target condition -> do
      scopes <- match environment target value
      fmap concat $ mapM (\scope -> do
        admitted <- evaluate scope condition
        fmap concat (mapM (admit scope) admitted)) scopes
    _ -> do
      expected <- evaluate environment patternExpression
      fmap concat (mapM (unify environment value) expected)

-- Finite relational inversion explores all stored associations. Symbolic rules
-- reverse their output pattern, then evaluate the now-determined input. Cases
-- whose inputs remain undetermined refuse; no arbitrary witness is selected.
-- Every recursive preimage and match consumes the common finite budget.
preimages :: Monad m => Value -> Value -> Evaluation m [Value]
preimages relation result = do
  tick
  case relation of
    Row key output -> do
      equal <- literalEqual output result
      pure (if equal then [key] else [])
    Cloud members -> fmap (List.nub . concat) (mapM (`preimages` result) members)
    Sealed interface -> preimages interface result
    Rule input output captured -> do
      let names = localNames input
          reversed = referencesToParameters names output
      scopes <- match captured reversed result
      fmap (List.nub . concat) (mapM (\scope -> evaluate scope (parametersToReferences input)) scopes)
    StringValue _ -> pure []
    IntegerValue _ -> pure []
    Symbol _ -> pure []
    _ -> reject "reverse solving requires a relation"

localNames :: Core.Expression -> [String]
localNames node = case node of
  Core.Introduce name -> [name]
  Core.Choice xs -> concatMap localNames xs
  Core.Apply f x -> localNames f ++ localNames x
  -- Association structure in an input pattern contributes local binders.
  Core.Associate input output -> localNames input ++ localNames output
  Core.Guard v c -> localNames v ++ localNames c
  Core.Not x -> localNames x
  Core.Select x -> localNames x
  Core.Share _ x y -> localNames x ++ localNames y
  _ -> []

parametersToReferences :: Core.Expression -> Core.Expression
parametersToReferences = mapExpression replace
  where
    replace (Core.Introduce name) = Core.Name [name]
    replace node = node

referencesToParameters :: [String] -> Core.Expression -> Core.Expression
referencesToParameters names expression = State.evalState (visit expression) names
  where
    visit :: Core.Expression -> State.State [String] Core.Expression
    visit node = do
      remaining <- State.get
      case node of
        Core.Name [name] | elem name remaining -> do
          State.put (filter (/= name) remaining)
          pure (Core.Introduce name)
        Core.Choice xs -> Core.Choice <$> mapM visit xs
        Core.Associate p r -> Core.Associate <$> visit p <*> visit r
        Core.Apply f x -> Core.Apply <$> visit f <*> visit x
        Core.Guard v c -> Core.Guard <$> visit v <*> visit c
        Core.Not x -> Core.Not <$> visit x
        Core.Select x -> Core.Select <$> visit x
        Core.Share i x y -> Core.Share i <$> visit x <*> visit y
        _ -> pure node

-- Structural input patterns traverse association members as well as keys.
-- Inversion only succeeds once every required input reference is determined.
mapExpression :: (Core.Expression -> Core.Expression) -> Core.Expression -> Core.Expression
mapExpression transform node = transform $ case node of
  Core.Choice xs -> Core.Choice (map recur xs)
  Core.Associate p r -> Core.Associate (recur p) (recur r)
  Core.Apply f x -> Core.Apply (recur f) (recur x)
  Core.Guard v c -> Core.Guard (recur v) (recur c)
  Core.Not x -> Core.Not (recur x)
  Core.Select x -> Core.Select (recur x)
  Core.Share i x y -> Core.Share i (recur x) (recur y)
  _ -> node
  where recur = mapExpression transform

-- Reduce closed members before matching the set. A failed association contributes
-- no member, exactly as in construction; parameter-bearing members remain patterns.
-- Names unavailable until a preceding pattern binds them are deliberately deferred.
expandPattern :: Monad m => Environment -> Core.Expression -> Evaluation m [Core.Expression]
expandPattern scope patternExpression
  | binds patternExpression || not (available patternExpression) =
      if oneMember patternExpression then pure [patternExpression]
      else reject "relation-pattern membership depends on unresolved computation"
  | otherwise = do
      values <- evaluate scope patternExpression
      mapM (fmap Core.lower . valueSource) values
  where
    -- A computed row may disappear or multiply. Until the solver can determine
    -- that shape, counting its syntax as one member would prove false failures.
    oneMember node = case node of
      Core.Introduce _ -> True
      Core.Name _ -> True
      Core.Local identifier -> maybe False ((== 1) . length) (Map.lookup (Generated identifier) scope)
      Core.Number _ -> True
      Core.Text _ -> True
      Core.Choice _ -> True
      Core.Associate p r -> oneMember p && oneMember r
      _ -> False
    available node = case node of
      Core.Name name -> Map.member (Source name) scope
      Core.Local identifier -> Map.member (Generated identifier) scope
      Core.Choice xs -> all available xs
      Core.Associate p r -> available p && available r
      Core.Apply f x -> available f && available x
      Core.Guard v c -> available v && available c
      Core.Not x -> available x
      Core.Select x -> available x
      Core.Share _ _ _ -> False
      Core.Unsupported _ -> False
      _ -> True

matchMembers :: Monad m => Environment -> [Core.Expression] -> [Value] -> Evaluation m [Environment]
matchMembers scope [] members = negateResults scope members
matchMembers _ _ [] = pure []
matchMembers scope (patternExpression:patterns) members = do
  tick
  if not (any contextual members) && length patterns + 1 /= length members then pure [] else
    fmap concat $ mapM (\(candidate, rest) -> do
      scopes <- match scope patternExpression candidate
      fmap concat (mapM (\next -> matchMembers next patterns rest) scopes)) (picks members)
  where
    picks [] = []
    picks (x:xs) = (x,xs) : [(y,x:ys) | (y,ys) <- picks xs]


-- | Materialize only rules with a proved finite candidate domain. Candidate
-- sets may overapproximate the domain: ordinary application removes unsuccessful
-- keys. No witness is chosen for an unrestricted parameter. Traversal follows
-- finite syntax and captured, nonrecursive bindings. Syntax-only bound discovery
-- decreases the expression size; captured-domain exploration, transformations
-- and every candidate application consume the common reduction budget.
materialize :: Monad m => Value -> Evaluation m Value
materialize value =
  case value of
    rule@(Rule input output captured) -> do
      domain <- patternDomain captured input
      candidates <- case domain of
        Just keys -> pure (Just keys)
        Nothing -> case input of
          Core.Introduce name -> successDomain captured name output
          _ -> pure Nothing
      case candidates of
        Nothing -> pure rule
        Just keys | any (not . null . logicalIds) keys -> pure rule
        Just keys -> do
          tick
          stable <- (&&) <$> stableExpression captured input <*> stableExpression captured output
          if not stable then pure rule else do
            rows <- fmap concat $ mapM (\key -> do
              outputs <- apply rule key
              pure [Row key result | result <- outputs]) (List.nub keys)
            pure (Cloud (List.nub rows))
    -- Construction boundaries already normalized ordinary table members.
    -- Re-running set equality over deep immutable tables here is redundant;
    -- only newly encountered Rule members can change this cloud's members.
    Cloud members | not (any isRule members) -> pure value
    Cloud members -> do
      expanded <- mapM (\member -> case member of
        Rule {} -> do
          result <- materialize member
          pure (case result of Cloud rows -> (True, rows); _ -> (False, [result]))
        _ -> pure (False, [member])) members
      pure (if any fst expanded then Cloud (List.nub (concatMap snd expanded)) else value)
    Sealed interface -> Sealed <$> materialize interface
    Solved bindings result -> Solved bindings <$> materialize result
    Restricted conditions result -> Restricted conditions <$> materialize result
    _ -> pure value
  where
    isRule Rule {} = True
    isRule _ = False

-- Allocation cannot be replayed while converting a rule into a table: its
-- identity belongs to each actual call. Only structurally allocation-free
-- computations qualify for this optimization. Check referenced closures rather
-- than the whole capture environment, which may contain unrelated definitions.
stableExpression :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
stableExpression captured expression = do
  tick
  let allStable = fmap and . mapM (stableExpression captured)
  case expression of
    Core.New -> pure False
    Core.Free -> pure False
    Core.Name name -> case Map.lookup (Source name) captured of
      Just values -> and <$> mapM stableValue values
      Nothing -> pure (length name == 1)
    Core.Local identifier -> maybe (pure False) (fmap and . mapM stableValue)
      (Map.lookup (Generated identifier) captured)
    Core.Apply f x -> allStable [f,x]
    Core.Associate p r -> allStable [p,r]
    Core.Choice xs -> allStable xs
    Core.Guard v c -> allStable [v,c]
    Core.Not x -> allStable [x]
    Core.Select x -> allStable [x]
    Core.Share _ x y -> allStable [x,y]
    Core.Module _ _ -> pure False
    Core.Import _ _ -> pure False
    Core.Unsupported _ -> pure False
    _ -> pure True
  where
    stableValue (Rule input output environment) =
      (&&) <$> stableExpression environment input <*> stableExpression environment output
    stableValue (Cloud members) = and <$> mapM stableValue members
    stableValue (Row key result) = (&&) <$> stableValue key <*> stableValue result
    stableValue (Sealed interface) = stableValue interface
    stableValue (Solved _ _) = pure False
    stableValue (Restricted _ _) = pure False
    stableValue (Operation _ arguments) = and <$> mapM stableValue arguments
    stableValue (Logical _) = pure False
    stableValue _ = pure True

-- A syntactically closed reference is safe to inspect without replaying fresh
-- allocation or speculative evaluation. Other computations remain symbolic.
knownRelation :: Environment -> Core.Expression -> Maybe Value
knownRelation environment expression = case expression of
  Core.Name name -> case Map.lookup (Source name) environment of
    Just [value] -> Just value
    _ -> Nothing
  Core.Local identifier -> case Map.lookup (Generated identifier) environment of
    Just [value] -> Just value
    _ -> Nothing
  _ -> Nothing

closedDomain :: Monad m => Value -> Evaluation m (Maybe [Value])
closedDomain value = do
  tick
  case value of
    Row key _ | null (logicalIds key) -> pure (Just [key])
    Cloud members -> fmap (fmap (List.nub . concat) . sequence) (mapM closedDomain members)
    Sealed interface -> closedDomain interface
    Rule {} -> do
      reduced <- materialize value
      case reduced of
        Rule {} -> pure Nothing
        _ -> closedDomain reduced
    StringValue _ -> pure (Just [])
    IntegerValue _ -> pure (Just [])
    Symbol _ -> pure (Just [])
    _ -> pure Nothing

patternDomain :: Monad m => Environment -> Core.Expression -> Evaluation m (Maybe [Value])
patternDomain captured input =
  case input of
    Core.Apply function _ | Just relation <- knownRelation captured function -> do
      domain <- closedDomain relation
      case domain of
        Nothing -> pure Nothing
        Just keys -> do
          stable <- stableExpression captured function
          if stable then Just . List.nub . concat <$> mapM (apply relation) keys
            else pure Nothing
    _ -> pure Nothing

-- Bound the successful inputs of an expression with respect to one parameter.
-- A choice needs a bound for every branch. A guard needs a bound from either
-- its result or its positive condition; negation alone never bounds a domain.
-- For nested application, success requires the argument computation to succeed.
successDomain :: Monad m => Environment -> String -> Core.Expression -> Evaluation m (Maybe [Value])
successDomain captured name expression =
  case expression of
    Core.Apply function (Core.Name [parameter])
      | parameter == name, Just relation <- knownRelation captured function -> closedDomain relation
    Core.Apply function argument -> do
      bound <- successDomain captured name argument
      case bound of
        Just _ -> pure bound
        Nothing -> case (knownRelation captured function, argument) of
          (Just downstream, Core.Apply inner (Core.Name [parameter]))
            | parameter == name, Just upstream <- knownRelation captured inner -> do
                domain <- closedDomain downstream
                case domain of
                  Just keys -> identityPreimages upstream keys
                  Nothing -> pure Nothing
          _ -> pure Nothing
    Core.Select (Core.Choice members) -> fmap (fmap (List.nub . concat) . sequence)
      (mapM (successDomain captured name) members)
    Core.Select operand -> successDomain captured name operand
    -- A cloud itself succeeds even when every member expression fails.
    Core.Choice _ -> pure Nothing
    Core.Guard target condition -> do
      resultBound <- successDomain captured name target
      case resultBound of
        Just _ -> pure resultBound
        Nothing -> successDomain captured name condition
    _ -> pure Nothing

-- An unrestricted identity is an exact, terminating inverse even though its
-- domain is not enumerable. This is a syntax-level proof, not a name special
-- case; other unbounded rules retain their symbolic representation.
identityPreimages :: Monad m => Value -> [Value] -> Evaluation m (Maybe [Value])
identityPreimages relation keys = do
  tick
  case relation of
    Rule (Core.Introduce parameter) (Core.Name [reference]) _
      | parameter == reference -> pure (Just keys)
    Sealed interface -> identityPreimages interface keys
    _ -> pure Nothing

-- Refusal preserves unknown higher-order comparison rather than refuting it.
literalEqual :: Monad m => Value -> Value -> Evaluation m Bool
literalEqual left right = do
  a <- materialize left
  b <- materialize right
  if a == b then pure True
    else if hasRule a || hasRule b then reject "higher-order literal comparison remains unresolved"
    else pure False
  where
    hasRule (Rule _ _ _) = True
    hasRule (Sealed x) = hasRule x
    hasRule (Row k v) = hasRule k || hasRule v
    hasRule (Cloud xs) = any hasRule xs
    hasRule (Operation _ xs) = any hasRule xs
    hasRule _ = False


-- Logical substitutions live in immutable branch scopes, never a global store.
-- Ordered lookup skips context metadata and finds whether logical bindings
-- exist. Without substitutions all values are already resolved; preserve large
-- immutable parser streams by reference.
resolve :: Environment -> Value -> Value
resolve scope value = case Map.lookupGE (LogicalBinding minBound) scope of
  Just (LogicalBinding _,_) -> visit value
  _ -> value
  where
    visit current = case current of
      Solved bindings x ->
        let remaining = [(i, visit v) | (i,v) <- bindings, visit (Logical i) /= visit v]
            result = visit x
        in if null remaining then result else Solved remaining result
      Rule p r captured -> Rule p r (Map.map (map visit) (usedCapture p r captured))
      Sealed x -> Sealed (visit x)
      Operation n xs -> Operation n (map visit xs)
      Logical identifier -> case Map.lookup (LogicalBinding identifier) scope of
        Just (resolved:_) -> visit resolved
        _ -> current
      Row a b -> Row (visit a) (visit b)
      Cloud xs -> Cloud (List.nub (map visit xs))
      Restricted cs x -> Restricted [(visit a, visit b) | (a,b) <- cs] (visit x)
      _ -> current

logicalIds :: Value -> [Int]
logicalIds value = case value of
  Solved bindings result -> logicalIds result ++ concat [i:logicalIds v | (i,v) <- bindings]
  Logical identifier -> [identifier]
  Row a b -> logicalIds a ++ logicalIds b
  Cloud xs -> concatMap logicalIds xs
  Restricted cs x -> logicalIds x ++ concat [logicalIds a ++ logicalIds b | (a,b) <- cs]
  Rule input output captured -> concatMap (concatMap logicalIds) (Map.elems (usedCapture input output captured))
  Operation _ xs -> concatMap logicalIds xs
  Sealed x -> logicalIds x
  _ -> []

-- | Finite structural unification. Each descent consumes syntax or a stored
-- member. Substitutions are acyclic (occurs checked) immutable branch values;
-- conditional members are checked after each candidate correspondence.
unify :: Monad m => Environment -> Value -> Value -> Evaluation m [Environment]
unify scope left right = do
  scopes <- admit scope left >>= concatMapM (`admit` right)
  concatMapM (\next -> unifyBare next (resolve next (bare left)) (resolve next (bare right))) scopes

unifyBare :: Monad m => Environment -> Value -> Value -> Evaluation m [Environment]
unifyBare scope a b = do
  let bind identifier value
        | value == Logical identifier = pure [scope]
        | identifier `elem` logicalIds value = pure []
        | otherwise = validate (Map.insert (LogicalBinding identifier) [value] scope)
  case (a,b) of
    (Logical identifier, value) -> tick >> bind identifier value
    (value, Logical identifier) -> tick >> bind identifier value
    (Row k v, Row l w) -> unify scope k l >>= concatMapM (\next -> unify next v w)
    (Cloud xs, Cloud ys)
      | null (logicalIds a ++ logicalIds b) -> closed
      | otherwise -> unifyMembers scope xs ys
    _ | not (null (logicalIds a ++ logicalIds b)) -> reject "symbolic structural unification remains unresolved"
      | otherwise -> closed
  where
    closed = do
      equal <- literalEqual a b
      pure (if equal then [scope] else [])

unifyMembers :: Monad m => Environment -> [Value] -> [Value] -> Evaluation m [Environment]
unifyMembers scope xs ys = do
  forward <- subset scope xs ys
  concatMapM (\next -> subset next ys xs) forward
  where
    -- Set members can collapse after substitution; consume syntax, not target
    -- members. Two finite inclusion proofs preserve idempotence and symmetry.
    subset next [] _ = pure [next]
    subset next (value:rest) candidates = do
      tick
      absent <- negateResults next [value]
      skipped <- concatMapM (\branch -> subset branch rest candidates) absent
      matched <- concatMapM (\candidate -> do
        branches <- unify next value candidate
        concatMapM (\branch -> subset branch rest candidates) branches) candidates
      pure (List.nub (skipped ++ matched))

concatMapM :: Monad m => (a -> m [b]) -> [a] -> m [b]
concatMapM action xs = concat <$> mapM action xs

-- Contexts belong to alternatives, including conditional relation members.
-- They are never installed in a mutable substitution store.
admit :: Monad m => Environment -> Value -> Evaluation m [Environment]
admit scope value = case value of
  Solved bindings result -> do
    scopes <- foldM (\branches (identifier,target) ->
      concatMapM (\next -> unify next (Logical identifier) target) branches) [scope] bindings
    concatMapM (`admit` result) scopes
  Restricted conditions result -> do
    let existing = contextRestrictions scope
        next = Map.insert Conditions [Restricted (List.nub (existing ++ conditions)) (Cloud [])] scope
    validate next >>= concatMapM (`admit` result)
  _ -> validate scope

contextRestrictions :: Environment -> [(Value,Value)]
contextRestrictions scope = concatMap restrictionsOf (Map.findWithDefault [] Conditions scope)

validate :: Monad m => Environment -> Evaluation m [Environment]
validate scope = do
  possible <- and <$> mapM check (contextRestrictions scope)
  pure (if possible then [scope] else [])
  where
    check (a,b) = do
      let left = resolve scope a
          right = resolve scope b
      if left == right then pure False
        else if null (logicalIds left ++ logicalIds right) then not <$> literalEqual left right
        else pure True

scopeResult :: Environment -> Value -> Value
scopeResult scope value =
  let assignments = [(identifier, resolve scope target) | (LogicalBinding identifier,[target]) <- Map.toList scope]
      result = restrict (contextRestrictions scope) value
  in if null assignments then result else Solved assignments result

attach :: Monad m => Environment -> Value -> Evaluation m [Value]
attach scope value = do
  scopes <- admit scope value
  pure [scopeResult next (resolve next (bare value)) | next <- scopes]


restrictionsOf :: Value -> [(Value, Value)]
restrictionsOf (Solved _ x) = restrictionsOf x
restrictionsOf (Restricted cs x) = cs ++ restrictionsOf x
restrictionsOf _ = []

bare :: Value -> Value
bare (Solved _ x) = bare x
bare (Restricted _ x) = bare x
bare x = x

restrict :: [(Value, Value)] -> Value -> Value
restrict [] x = x
restrict cs (Restricted ds x) = Restricted (List.nub (cs ++ ds)) x
restrict cs x = Restricted (List.nub cs) x

-- | Only references used by a closure are semantic captures; an unrelated
-- lexical variable must not trigger an occurs check or appear in inspection.
usedCapture :: Core.Expression -> Core.Expression -> Environment -> Environment
usedCapture input output = Map.filterWithKey wanted
  where
    locals = localNames input
    references = names input ++ names output
    wanted (Source [name]) _ = name `notElem` locals && any ((== [name]) . take 1) references
    wanted (Source path) _ = path `elem` references || any (\reference -> take 1 reference == path) references
    wanted (Generated identifier) _ = identifier `elem` (generated input ++ generated output)
    wanted _ _ = False
    generated node = case node of
      Core.Local identifier -> [identifier]
      Core.Associate p r -> generated p ++ generated r
      Core.Apply f a -> generated f ++ generated a
      Core.Choice xs -> concatMap generated xs
      Core.Guard x c -> generated x ++ generated c
      Core.Not x -> generated x
      Core.Select x -> generated x
      Core.Share identifier x y -> generated x ++ filter (/= identifier) (generated y)
      Core.Import _ target -> generated target
      _ -> []
    names node = case node of
      Core.Name path -> [path]
      Core.Associate p r -> filter (\path -> take 1 path `notElem` map pure (localNames p)) (names p ++ names r)
      Core.Apply f a -> names f ++ names a
      Core.Choice xs -> concatMap names xs
      Core.Guard x c -> names x ++ names c
      Core.Not x -> names x
      Core.Select x -> names x
      Core.Share _ x y -> names x ++ names y
      Core.Import _ target -> names target
      Core.Module _ declarations -> declarationNames [] declarations
      _ -> []
    declarationNames _ [] = []
    declarationNames local (declaration:rest) =
      let visible paths = filter (\path -> take 1 path `notElem` map pure local) paths
          remaining bound = declarationNames (bound ++ local) rest
      in case declaration of
        Syntax.Bind name expression -> visible (names (Core.lower expression)) ++ remaining [name]
        Syntax.Namespace name children -> visible (declarationNames [] children) ++ remaining [name]
        Syntax.Spread expression -> visible (names (Core.lower expression)) ++ remaining []
        Syntax.AnnotatedDeclaration _ target -> declarationNames local (target:rest)

-- Project proof substitutions away only after the query, retaining conditional
-- members and all variables that still occur in successful result data.
project :: Value -> Value
project value = case value of
  Solved bindings result ->
    let scope = Map.fromList [(LogicalBinding i,[v]) | (i,v) <- bindings]
        resolved = project (resolve scope result)
    in resolved
  Restricted conditions result ->
    let pending = [(a,b) | (a,b) <- conditions, not (null (logicalIds a ++ logicalIds b))]
    in restrict pending (project result)
  Row a b -> Row (project a) (project b)
  Cloud xs -> Cloud (List.nub (map projectMember xs))
  Sealed x -> Sealed (project x)
  _ -> value
  where
    -- A member's substitution may constrain variables elsewhere in its cloud.
    -- Keep it until the cloud is specialized by an actual lookup or match.
    projectMember x@(Solved _ _) = x
    projectMember x@(Restricted _ _) = x
    projectMember (Row a b) = Row (project a) (project b)
    projectMember x = project x

contextual :: Value -> Bool
contextual Solved {} = True
contextual Restricted {} = True
contextual _ = False

contextsPure :: Value -> [Environment]
contextsPure value = [collect value]
  where
    collect (Solved bindings result) = Map.union
      (Map.fromList [(LogicalBinding identifier,[target]) | (identifier,target) <- bindings]) (collect result)
    collect (Restricted conditions result) = Map.insert Conditions [Restricted conditions (Cloud [])] (collect result)
    collect _ = Map.empty

-- | Complement a finite disjunction of successful joint contexts. A negative
-- obligation is a disequality of whole tuples, not a list of coordinatewise
-- exclusions. Distributing complements over alternatives is finite; every
-- unification consumes the common mandatory budget.
negateResults :: Monad m => Environment -> [Value] -> Evaluation m [Environment]
negateResults scope answers = foldM complement [scope] answers
  where
    complement branches answer = concatMapM (\branch -> negateAnswer branch answer) branches

negateAnswer :: Monad m => Environment -> Value -> Evaluation m [Environment]
negateAnswer _ answer | not (contextual answer) = pure []
negateAnswer scope answer = do
  tick
  let contexts = contextsPure answer
      equations context = [(resolve scope (Logical i), resolve scope v)
        | (LogicalBinding i,[v]) <- Map.toList context,
          resolve scope (Logical i) /= resolve scope v]
      negative context = [(resolve scope a, resolve scope b) | (a,b) <- contextRestrictions context]
      negateContext context = do
        let eqs = equations context
            neq = negative context
        unequal <- if null eqs then pure [] else do
          let tuple values = Cloud [Row (IntegerValue i) value | (i,value) <- zip [0..] values]
              condition = (tuple (map fst eqs), tuple (map snd eqs))
          admit scope (Restricted [condition] (Cloud []))
        equal <- concatMapM (\(a,b) -> unify scope a b) neq
        pure (unequal ++ equal)
  concatMapM negateContext contexts

-- Independent construction is evaluated once before distributing immutable
-- worlds. This is a dependency proof, not positional replay of effect traces.
independent :: Environment -> Core.Expression -> Bool
independent environment expression = all (null . logicalIds) (concat (Map.elems (usedCapture (Core.Choice []) expression environment)))

-- | Retain a requirement's direct support separately from ambient facts used
-- to derive its alternatives. Overlapping supports are not merged: doing so
-- would make an independent disjunct depend on the existence of its sibling.
retainRefinement :: [Int] -> [Value] -> Environment -> Environment
retainRefinement identifiers contexts = Map.insert (Refinement (List.sort (List.nub identifiers))) contexts

expressionLogicalIds :: Environment -> Core.Expression -> [Int]
expressionLogicalIds environment expression = List.nub
  (concatMap logicalIds (concat (Map.elems (usedCapture (Core.Choice []) expression environment))))

-- | At an observation boundary, specialize conditional members jointly against
-- the surviving worlds. During construction these facts stay on individual
-- contributions, so later contradictions cannot erase independent members.
observeRefinements :: Monad m => Environment -> Value -> Evaluation m [Value]
observeRefinements environment value = do
  refineContexts Map.empty (refinementEntries environment) value

refinementEntries :: Environment -> [([Int], [Value])]
refinementEntries environment = [(ids,contexts) | (Refinement ids,contexts) <- Map.toList environment]

-- | Follow directed supports separately in each alternative. Every descent
-- consumes one requirement record, and structural admission uses the existing
-- finite budget. No branch is replaced by a chosen satisfiability witness.
refineContexts :: Monad m => Environment -> [([Int], [Value])] -> Value -> Evaluation m [Value]
refineContexts scope pending value =
  let identifiers = logicalIds value
      relevant = [(ids,contexts) | (ids,contexts) <- pending, any (`elem` identifiers) ids]
  in case relevant of
    [] -> attach scope value
    (ids,contexts):_ -> concatMapM (\context -> do
      next <- admit scope context
      concatMapM (\branch -> do
        answers <- attach branch value
        concatMapM (refineContexts branch (filter ((/= ids) . fst) pending)) answers) next) contexts

-- | Specialize saved data at its contribution boundaries. A cloud retains its
-- surviving members and a rule retains its interface until a captured value is
-- actually demanded. Proof wrappers retain existence dependencies even when
-- their payload has become a ground value.
refineStored :: Monad m => Environment -> Value -> Evaluation m [Value]
refineStored environment value | not (hasRefinements environment) = pure [scopeResult environment value]
refineStored environment value = do
  tick
  case value of
    Cloud members -> do
      retained <- concatMapM (refineStored environment) members
      pure [Cloud (List.nub retained)]
    Row key result -> do
      keys <- refineStored environment key
      results <- refineStored environment result
      concatMapM (\(left,right) -> do
        scopes <- admit environment left >>= concatMapM (`admit` right)
        pure [scopeResult scope (Row (resolve scope (bare left)) (resolve scope (bare right)))
          | scope <- scopes]) [(left,right) | left <- keys, right <- results]
    Rule input output captured -> do
      let updated = Map.union refinements captured
      specialized <- mapM (concatMapM (refineStored updated)) (usedCapture input output captured)
      pure [Rule input output specialized]
    Sealed interface -> map Sealed <$> refineStored environment interface
    _ -> do
      refineContexts environment (refinementEntries environment) value
  where
    refinements = Map.filterWithKey (\key _ -> case key of Refinement _ -> True; _ -> False) environment

hasRefinements :: Environment -> Bool
hasRefinements environment = case Map.lookupGE (Refinement []) environment of
  Just (Refinement _, _) -> True
  _ -> False

-- A single source call under several logical worlds must not replay nominal
-- allocation. Until structural occurrence sharing covers dependent calls,
-- retain the existing refusal boundary before invoking any alternative.
checkCallAllocation :: Monad m => Environment -> Core.Expression -> [Value] -> Evaluation m ()
checkCallAllocation environment function arguments
  | length arguments > 1 && any contextual arguments = do
      allocating <- callMayAllocate environment function
      if allocating then reject "allocation in a call under distinct logical contexts requires structural occurrence sharing"
        else pure ()
  | otherwise = pure ()

mayAllocate :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
mayAllocate environment expression = do
  tick
  let children = fmap or . mapM (mayAllocate environment)
      value (Rule p r captured) = (||) <$> mayAllocate captured p <*> mayAllocate captured r
      value (Cloud xs) = or <$> mapM value xs
      value (Row a b) = (||) <$> value a <*> value b
      value (Sealed x) = value x
      value (Solved _ x) = value x
      value (Restricted _ x) = value x
      value (Operation _ arguments) = or <$> mapM value arguments
      value _ = pure False
  case expression of
    Core.New -> pure True
    Core.Free -> pure True
    Core.Name name -> case Map.lookup (Source name) environment of
      Just values -> or <$> mapM value values
      Nothing -> pure (length name > 1)
    Core.Local identifier -> or <$> mapM value (Map.findWithDefault [] (Generated identifier) environment)
    Core.Associate p r | binds p -> pure False
                       | otherwise -> children [p,r]
    Core.Apply f a -> do
      constructing <- children [f,a]
      calling <- callMayAllocate environment f
      pure (constructing || calling)
    Core.Choice xs -> children xs
    Core.Guard x c -> children [x,c]
    Core.Not x -> children [x]
    Core.Select x -> children [x]
    Core.Share _ x y -> children [x,y]
    Core.Module _ _ -> pure True
    Core.Import _ _ -> pure True
    _ -> pure False

-- Construction purity and call purity differ: returning a Rule is not executing
-- its body, while a literal table lookup never executes a stored output value.
callMayAllocate :: Monad m => Environment -> Core.Expression -> Evaluation m Bool
callMayAllocate environment expression = case expression of
  Core.Associate input output | binds input -> mayAllocate environment output
                              | otherwise -> pure False
  Core.Choice members -> or <$> mapM (callMayAllocate environment) members
  Core.Select operand -> callMayAllocate environment operand
  Core.Guard target _ -> callMayAllocate environment target
  Core.Name name -> maybe (pure True) (fmap or . mapM callable) (Map.lookup (Source name) environment)
  Core.Local identifier -> maybe (pure True) (fmap or . mapM callable) (Map.lookup (Generated identifier) environment)
  Core.Number _ -> pure False
  Core.Text _ -> pure False
  _ -> not <$> stableExpression environment expression
  where
    callable value = case value of
      Rule _ output captured -> mayAllocate captured output
      Cloud members -> or <$> mapM callable members
      Sealed x -> callable x
      Solved _ x -> callable x
      Restricted _ x -> callable x
      Logical _ -> pure True
      Operation _ arguments -> or <$> mapM argumentMayAllocate arguments
      _ -> pure False
    argumentMayAllocate value = case value of
      Rule input output captured -> (||) <$> mayAllocate captured input <*> mayAllocate captured output
      Cloud members -> or <$> mapM argumentMayAllocate members
      Row a b -> (||) <$> argumentMayAllocate a <*> argumentMayAllocate b
      Solved _ x -> argumentMayAllocate x
      Restricted _ x -> argumentMayAllocate x
      Sealed x -> argumentMayAllocate x
      Operation _ arguments -> or <$> mapM argumentMayAllocate arguments
      _ -> pure False

-- | Normalize proof contexts relative to their lexical ancestors. Contexts on
-- cloud members describe conditional presence, so contradictions remove that
-- member, not the enclosing cloud. Ancestor facts are not copied into children:
-- this is essential for stable reconstruction after guards are evaluated again.
-- The traversal decreases the finite value tree; admitting an acyclic context
-- uses the existing budgeted structural unifier. No evaluation or allocation is
-- replayed here.
normalizeContext :: Monad m => Environment -> Value -> Evaluation m [Value]
normalizeContext inherited value = do
  tick
  scopes <- admit inherited value
  concatMapM (\scope -> do
    normalized <- normalizeBare scope (resolve scope (bare value))
    pure (map (contextDelta inherited scope) normalized)) scopes

normalizeBare :: Monad m => Environment -> Value -> Evaluation m [Value]
normalizeBare scope value = case value of
  Cloud members -> do
    normalized <- concatMapM (normalizeContext scope) members
    pure [Cloud (List.nub normalized)]
  Row key result -> do
    keys <- normalizeContext scope key
    concatMapM (\normalizedKey -> do
      keyScopes <- admit scope normalizedKey
      concatMapM (\keyScope -> do
        results <- normalizeContext keyScope result
        concatMapM (\normalizedResult -> do
          resultScopes <- admit keyScope normalizedResult
          pure [contextDelta scope next (Row (resolve next (bare normalizedKey)) (resolve next (bare normalizedResult)))
            | next <- resultScopes]) results) keyScopes) keys
  Sealed interface -> map Sealed <$> normalizeContext scope interface
  Rule input output captured -> do
    normalized <- mapM (concatMapM (normalizeContext scope)) (usedCapture input output captured)
    pure [Rule input output normalized]
  Operation name arguments -> do
    -- Runtime descriptions are inert values. Contexts in their arguments stay
    -- attached; the strict driver remains responsible for rejecting them.
    normalized <- mapM (normalizeContext scope) arguments
    case mapM one normalized of
      Just xs -> pure [Operation name xs]
      Nothing -> reject "runtime argument normalization has multiple joint alternatives"
  _ -> pure [value]
  where
    one [x] = Just x
    one _ = Nothing

contextDelta :: Environment -> Environment -> Value -> Value
contextDelta inherited scope value =
  let assignments = [(identifier, resolve scope target)
        | (LogicalBinding identifier,[target]) <- Map.toList scope,
          resolve inherited (Logical identifier) /= resolve scope target]
      before = [(resolve scope a, resolve scope b) | (a,b) <- contextRestrictions inherited]
      conditions = List.nub [(resolve scope a, resolve scope b)
        | (a,b) <- contextRestrictions scope,
          let left = resolve scope a,
          let right = resolve scope b,
          not (null (logicalIds left ++ logicalIds right)),
          (left,right) `notElem` before, (right,left) `notElem` before]
      result = restrict conditions value
  in if null assignments then result else Solved assignments result

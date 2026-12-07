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
-- | Immutable lexical bindings have separate successful and pending stores.
-- Pending work is evaluator machinery, never a language Value. Every stored
-- continuation captures only earlier bindings, giving a finite acyclic graph.
data Environment = Environment
  { successfulBindings :: Map.Map Key [Value]
  , pendingBindings :: Map.Map Key Work
  , bindingOrigins :: Map.Map Key Int
  , completedBindings :: Map.Map Int [Value]
  } deriving (Eq, Show)

emptyEnvironment :: Environment
emptyEnvironment = Environment Map.empty Map.empty Map.empty Map.empty

envLookup :: Key -> Environment -> Maybe [Value]
envLookup key = Map.lookup key . successfulBindings

envInsert :: Key -> [Value] -> Environment -> Environment
envInsert key values environment = environment
  { successfulBindings = Map.insert key values (successfulBindings environment)
  , pendingBindings = Map.delete key (pendingBindings environment)
  , completedBindings = case Map.lookup key (bindingOrigins environment) of
      Nothing -> completedBindings environment
      Just origin -> Map.insert origin values (completedBindings environment) }

envPending :: Key -> Work -> Environment -> Environment
envPending key work environment = environment
  { successfulBindings = Map.delete key (successfulBindings environment)
  , pendingBindings = Map.insert key work (pendingBindings environment)
  , completedBindings = case Map.lookup key (bindingOrigins environment) of
      Nothing -> completedBindings environment
      Just origin -> Map.delete origin (completedBindings environment) }

envDelete :: Key -> Environment -> Environment
envDelete key environment = environment
  { successfulBindings = Map.delete key (successfulBindings environment)
  , pendingBindings = Map.delete key (pendingBindings environment)
  , bindingOrigins = Map.delete key (bindingOrigins environment) }

envMember :: Key -> Environment -> Bool
envMember key environment = Map.member key (successfulBindings environment)
  || Map.member key (pendingBindings environment)

envToList :: Environment -> [(Key,[Value])]
envToList = Map.toList . successfulBindings

envElems :: Environment -> [[Value]]
envElems = Map.elems . successfulBindings

envFromList :: [(Key,[Value])] -> Environment
envFromList values = Environment (Map.fromList values) Map.empty Map.empty Map.empty

envUnion :: Environment -> Environment -> Environment
envUnion left right = Environment
  (Map.union (successfulBindings left) (Map.filterWithKey (\key _ -> not (envMember key left)) (successfulBindings right)))
  (Map.union (pendingBindings left) (Map.filterWithKey (\key _ -> not (envMember key left)) (pendingBindings right)))
  (Map.union (bindingOrigins left) (bindingOrigins right))
  (Map.union (completedBindings left) (completedBindings right))

envFilter :: (Key -> [Value] -> Bool) -> Environment -> Environment
envFilter predicate environment = Environment
  (Map.filterWithKey predicate (successfulBindings environment))
  (Map.filterWithKey (\key _ -> predicate key []) (pendingBindings environment))
  (Map.filterWithKey (\key _ -> predicate key []) (bindingOrigins environment))
  (completedBindings environment)

envFind :: [Value] -> Key -> Environment -> [Value]
envFind fallback key = Map.findWithDefault fallback key . successfulBindings

envLookupGE :: Key -> Environment -> Maybe (Key,[Value])
envLookupGE key = Map.lookupGE key . successfulBindings


mapEnvironment :: (Value -> Value) -> Environment -> Environment
mapEnvironment transform environment = Environment
  (Map.map (map transform) (successfulBindings environment))
  (Map.map (mapWork transform) (pendingBindings environment))
  (bindingOrigins environment)
  -- Completion entries are immutable execution snapshots, not semantic
  -- captures. Substituting through them can manufacture a cycle when a cached
  -- logical value resolves to a closure carrying that same cache. Resolve a
  -- snapshot only when its occurrence is demanded, in the caller's scope.
  (completedBindings environment)

traverseEnvironment :: Monad m => ([Value] -> m [Value]) -> Environment -> m Environment
traverseEnvironment transform environment = do
  values <- mapM transform (successfulBindings environment)
  pure environment { successfulBindings = values }

resolveEnvironment :: Environment -> Environment -> Environment
resolveEnvironment scope captured = (mapEnvironment (resolve scope) captured)
  { completedBindings = Map.union (completedBindings scope)
      (completedBindings captured) }

mapWork :: (Value -> Value) -> Work -> Work
mapWork transform work = case work of
  BindingOccurrence origin support target -> BindingOccurrence origin support (recur target)
  Evaluated value -> Evaluated (transform value)
  Application f x -> Application (recur f) (recur x)
  Alternatives xs -> Alternatives (map recur xs)
  ConstructCloud xs -> ConstructCloud (map recur xs)
  ConstructRow k v -> ConstructRow (recur k) (recur v)
  Precipitation x -> Precipitation (recur x)
  Guarded x c -> Guarded (recur x) (recur c)
  Complement x -> Complement (recur x)
  Scoped scope x -> Scoped (mapEnvironment transform scope) (recur x)
  Shared bindings body captured -> Shared [(i,recur x) | (i,x) <- bindings]
    body (mapEnvironment transform captured)
  ModuleExports name keys captured -> ModuleExports name keys (mapEnvironment transform captured)
  Deferred expression captured -> Deferred expression (mapEnvironment transform captured)
  where recur = mapWork transform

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
  MixedInspection :: [Value] -> SavedLookup -> Inspection
  deriving (Show)

-- | Finite structural continuations. Evaluated leaves are successful values;
-- the tree itself is inspection machinery and is never an admitted value.
-- ModuleExports closes one immutable export context without pretending that its
-- unfinished interface is already a successful relation.
data Work where
  Evaluated :: Value -> Work
  Application :: Work -> Work -> Work
  Alternatives :: [Work] -> Work
  ConstructCloud :: [Work] -> Work
  ConstructRow :: Work -> Work -> Work
  Precipitation :: Work -> Work
  Guarded :: Work -> Work -> Work
  Complement :: Work -> Work
  Scoped :: Environment -> Work -> Work
  Shared :: [(Int, Work)] -> Core.Expression -> Environment -> Work
  ModuleExports :: String -> [String] -> Environment -> Work
  BindingOccurrence :: Int -> [Int] -> Work -> Work
  Deferred :: Core.Expression -> Environment -> Work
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
  -- Execution caches/owner maps do not change a closure's representation.
  -- Retain its actual syntax, pending occurrence IDs and semantic captures;
  -- this does not claim alpha or extensional equality of differing rules.
  Rule p r e == Rule q s f = p == q && r == s && semanticEnvironment e == semanticEnvironment f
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

data EvaluationState = EvaluationState
  { nextLogical :: Int
  , logicalNames :: Map.Map Int String
  , fuel :: Int
  , identities :: Set.Set UUID.UUID
  , symbolNames :: Map.Map UUID.UUID [String]
  , reservedNames :: Set.Set String
  , sourceOccurrences :: Map.Map Int Syntax.Expression
  , occurrenceCompletions :: Map.Map Int [Completion]
  -- Shared leaf occurrences selected before rendering. References and their
  -- definitions are private lexical source binders, never public module keys.
  , sourceSharedWork :: Map.Map Int Work
  , sourceThunkReferences :: Map.Map Int Syntax.Expression
  , sourceThunkDefinitions :: [(String,Syntax.Expression)]
  }

-- | An operational memo is applicable only in the same logical world. Its
-- support is recorded independently of normalized results, which may erase the
-- assignments that justified completion. It never enters semantic values or
-- source reconstruction.
data CompletionContext = CompletionContext [(Int,Value)] [(Value,Value)] [([Int],[Value])] Work
  deriving (Eq, Show)
data Completion = Completion CompletionContext Inspection deriving (Show)

-- | Finite dependency closure: every growth step adds an ID from the finite
-- scope/work graph. Saved-work fingerprints retain inner scoped facts; raw
-- caches are excluded without traversing them, preserving the OOM invariant.
completionContext :: Environment -> [Int] -> Work -> CompletionContext
completionContext scope original work =
  let initial = List.nub original
      assignments = [(i,v) | (LogicalBinding i,vs) <- envToList scope, v <- vs]
      restrictions = contextRestrictions scope
      refinements = refinementEntries scope
      edges = [i:logicalIds v | (i,v) <- assignments]
        ++ [logicalIds a ++ logicalIds b | (a,b) <- restrictions]
        ++ [ids ++ concatMap logicalIds values | (ids,values) <- refinements]
      connected ids = let more = List.nub (ids ++ concat [edge | edge <- edges, any (`elem` ids) edge])
                      in if more == ids then ids else connected more
      support = connected initial
      touches = any (`elem` support)
  in CompletionContext [(i,semanticValue (resolve scope (Logical i))) | i <- List.sort support]
       [(semanticValue a,semanticValue b) | (a,b) <- restrictions, touches (logicalIds a ++ logicalIds b)]
       [(ids,map semanticValue values) | (ids,values) <- refinements, touches ids] (semanticWork work)

-- | Memoize complete results or explicit progress, preserving their distinction.
-- Occurrence IDs are private, freshened together with each imported context;
-- this state is initialized per probe and never installs solver substitutions.
memoOccurrence :: Monad m => Environment -> Int -> [Int] -> Work -> Evaluation m Inspection -> Evaluation m Inspection
memoOccurrence scope origin support work action = do
  state <- State.get
  let context = completionContext scope support work
      cached = [result | Completion saved result <- Map.findWithDefault [] origin (occurrenceCompletions state), saved == context]
  result <- case cached of
    previous:_ -> attachInspection scope previous >>= retainOccurrence origin support
    [] -> action
  let checkpoint = completionCheckpoint scope context origin result
  State.modify (\current -> current
    { occurrenceCompletions = Map.alter
        (Just . (Completion context checkpoint :) . filter (\(Completion saved _) -> saved /= context) . maybe [] id)
        origin (occurrenceCompletions current) })
  pure result

-- | Progress retains its stopped/mixed status and already evaluated leaves.
-- Remove the current occurrence wrapper inside its own saved checkpoint to
-- avoid a memo-hit/resume cycle; callers receive that wrapper again on return.
completionCheckpoint :: Environment -> CompletionContext -> Int -> Inspection -> Inspection
completionCheckpoint scope context origin result = case result of
  CompleteInspection values -> CompleteInspection (map value values)
  StoppedInspection saved -> StoppedInspection (savedCheckpoint saved)
  MixedInspection values saved -> MixedInspection (map value values) (savedCheckpoint saved)
  where
    value = completionPayload scope context
    savedCheckpoint (SavedLookup target saved) = SavedLookup
      (completionWork scope context (withoutSelf target)) (completionEnvironment scope context saved)
    withoutSelf (BindingOccurrence current _ target) | current == origin = target
    withoutSelf target = target

completionRetains :: Environment -> CompletionContext -> Int -> Bool
completionRetains scope (CompletionContext inputs _ _ _) i =
  i `elem` map fst inputs || i `notElem` ambient
  where ambient = List.nub ([j | (LogicalBinding j,_) <- envToList scope]
          ++ logicalIds (scopeResult scope (Cloud [])))

completionEnvironment :: Environment -> CompletionContext -> Environment -> Environment
completionEnvironment scope context saved = (mapEnvironment (completionPayload scope context) (envFilter keep saved))
  { pendingBindings = Map.map (completionWork scope context) (pendingBindings saved) }
  where
    keep (LogicalBinding i) _ = completionRetains scope context i
    keep (Refinement ids) _ = null ids || any (completionRetains scope context) ids
    keep _ _ = True

completionWork :: Environment -> CompletionContext -> Work -> Work
completionWork scope context target = case target of
  Scoped saved inner -> Scoped (environment saved) (work inner)
  Deferred expression saved -> Deferred expression (environment saved)
  Shared bindings body saved -> Shared [(i,work inner) | (i,inner) <- bindings] body (environment saved)
  ModuleExports name keys saved -> ModuleExports name keys (environment saved)
  BindingOccurrence current ids inner -> BindingOccurrence current ids (work inner)
  Evaluated actual -> Evaluated (completionPayload scope context actual)
  Application f x -> Application (work f) (work x)
  Alternatives members -> Alternatives (map work members)
  ConstructCloud members -> ConstructCloud (map work members)
  ConstructRow key actual -> ConstructRow (work key) (work actual)
  Precipitation inner -> Precipitation (work inner)
  Guarded inner condition -> Guarded (work inner) (work condition)
  Complement inner -> Complement (work inner)
  where
    work = completionWork scope context
    environment = completionEnvironment scope context

-- Operational maps do not participate in applicability. Saved lexical values,
-- substitutions and remaining expression structure do: two specialized copies
-- of the same source occurrence can retain different inner worlds.
semanticWork :: Work -> Work
semanticWork work = case work of
  BindingOccurrence origin support target -> BindingOccurrence origin support (recur target)
  Evaluated value -> Evaluated (semanticValue value)
  Application f x -> Application (recur f) (recur x)
  Alternatives members -> Alternatives (map recur members)
  ConstructCloud members -> ConstructCloud (map recur members)
  ConstructRow key result -> ConstructRow (recur key) (recur result)
  Precipitation target -> Precipitation (recur target)
  Guarded target condition -> Guarded (recur target) (recur condition)
  Complement target -> Complement (recur target)
  Scoped saved target -> Scoped (semanticEnvironment saved) (recur target)
  Shared bindings body saved -> Shared [(i,recur target) | (i,target) <- bindings] body (semanticEnvironment saved)
  ModuleExports name keys saved -> ModuleExports name keys (semanticEnvironment saved)
  Deferred expression saved -> Deferred expression (semanticEnvironment saved)
  where recur = semanticWork

semanticEnvironment :: Environment -> Environment
semanticEnvironment scope = Environment
  (Map.map (map semanticValue) (successfulBindings scope))
  (Map.map semanticWork (pendingBindings scope)) Map.empty Map.empty

semanticValue :: Value -> Value
semanticValue value = case value of
  Rule input output captured -> Rule input output (semanticEnvironment captured)
  Solved bindings result -> Solved [(i,semanticValue target) | (i,target) <- bindings] (semanticValue result)
  Restricted conditions result -> Restricted [(semanticValue a,semanticValue b) | (a,b) <- conditions] (semanticValue result)
  Row key result -> Row (semanticValue key) (semanticValue result)
  Cloud members -> Cloud (map semanticValue members)
  Operation name operands -> Operation name (map semanticValue operands)
  Sealed interface -> Sealed (semanticValue interface)
  _ -> value

-- Strip caller-only proof facts from memoized outputs, then reattach the
-- current caller on a hit. Otherwise an irrelevant branch-local assignment can
-- leak from the first caller to another caller of the same binding.
completionPayload :: Environment -> CompletionContext -> Value -> Value
completionPayload scope context@(CompletionContext _ _ _ _) = prune
  where
    retained = completionRetains scope context
    prune value = case value of
      Solved bindings result ->
        let kept = [(i,prune target) | (i,target) <- bindings, retained i]
            next = prune result
        in if null kept then next else Solved kept next
      Restricted conditions result -> restrict
        [(prune a,prune b) | (a,b) <- conditions,
          let ids = logicalIds a ++ logicalIds b,
          null ids || any retained ids] (prune result)
      Rule input output captured -> Rule input output (completionEnvironment scope context captured)
      Row key result -> Row (prune key) (prune result)
      Cloud members -> Cloud (map prune members)
      Operation name operands -> Operation name (map prune operands)
      Sealed interface -> Sealed (prune interface)
      _ -> value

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
  (State.evalStateT action (EvaluationState 0 Map.empty 20000000 Set.empty Map.empty Set.empty Map.empty Map.empty Map.empty Map.empty [])) source)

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
  mainValue <- case envLookup (Source ["main"]) environment of
    Nothing -> reject "missing main binding"
    Just values -> concatMapM (refineStored environment) values >>= single
  pure (inspectionBindings environment, mainValue)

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
  normalized <- concatMapM (normalizeContext emptyEnvironment) observed
  let projected = List.nub (map project normalized)
  pure (inspectionBindings environment, projected)

-- | Inspect a result-position lookup without inventing a result value. Operands
-- become cached successful leaves or finite structural continuations. Clouds,
-- association fields, guards, complements and shared complete products retain
-- pending work without claiming success or absence. Precipitation may expose
-- known alternatives together with one reconstructible whole computation.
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
        >>= concatMapM (normalizeContext emptyEnvironment)
      pure (CompleteInspection (List.nub (map project expanded)))
    StoppedInspection lookupValue -> pure (StoppedInspection lookupValue)
    MixedInspection values lookupValue -> do
      expanded <- mapM materialize values >>= concatMapM (observeRefinements queryScope)
        >>= concatMapM (normalizeContext emptyEnvironment)
      pure (MixedInspection (List.nub (map project expanded)) lookupValue)
  pure (inspectionBindings environment, normalized)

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
      | envMember (Source [name]) scope = reject ("parameter would shadow an existing name: " ++ name)
      | otherwise = do
          values <- evaluateBare scope Core.Free
          pure (envInsert (Source [name]) values scope)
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
inspectTail environment expression = case envLookup Required environment of
  Nothing -> inspectTailBare environment expression
  Just [] -> pure (CompleteInspection [])
  Just contexts -> do
    let lexical = envDelete Required environment
    allocating <- mayAllocate lexical expression
    if allocating && length contexts > 1 then
      CompleteInspection <$> evaluate environment expression
    else mapM (\context -> do
      admitted <- admit lexical context
      scopes <- mapM refreshBindings admitted
      mapM (\scope -> inspectTailBare scope expression >>= attachInspection scope) scopes
        >>= combineInspection) contexts >>= combineInspection

inspectTailBare :: Monad m => Environment -> Core.Expression -> Evaluation m Inspection
inspectTailBare environment expression = do
  tick
  case expression of
    Core.Local identifier | Map.member (Generated identifier) (pendingBindings environment) ->
      inspectBinding environment (Generated identifier)
    Core.Name name | envMember (Source name) environment -> inspectBinding environment (Source name)
    Core.Name (root:members@(_:_)) | envMember (Source [root]) environment ->
      inspectBinding environment (Source [root]) >>= inspectMembers environment members
    Core.Module name declarations -> do
      (scope, exports) <- bindDeclarations (envInsert ModuleScope [] environment) declarations
      let keys = List.nub (declarationKeys declarations ++ [key | Row (StringValue key) _ <- exports])
      if any (\key -> Map.member (Source [key]) (pendingBindings scope)) keys
        then pure (StoppedInspection (SavedLookup (ModuleExports name keys scope) emptyEnvironment))
        else pure (CompleteInspection [Sealed (Cloud (List.nub exports))])
    Core.Import fresh target -> do
      if envMember ModuleScope environment then pure () else reject "import requires an enclosing module boundary"
      if fresh then reject "generative import requires nominal ownership support" else do
        result <- inspectTail environment target
        importInspection result
    Core.Apply function argument -> do
      allocating <- case envLookup Required environment of
        Just contexts | length contexts > 1 -> mayAllocate (envDelete Required environment) expression
        _ -> pure False
      if allocating then CompleteInspection <$> evaluate environment expression else do
        functions <- inspectTail environment function
        arguments <- inspectTail environment argument
        case arguments of
          CompleteInspection values -> checkCallAllocation environment function values
          MixedInspection values _ -> checkCallAllocation environment function values
          _ -> pure ()
        inspectApplication functions arguments
    Core.Guard (Core.Associate input _) _ | binds input ->
      CompleteInspection <$> evaluate environment expression
    Core.Guard target condition -> do
      admitted <- inspectTail environment condition
      case admitted of
        CompleteInspection values -> inspectGuard environment target values
        _ -> do
          deferred <- suspendAllocations environment target
          pure (StoppedInspection (SavedLookup
            (Guarded deferred (inspectionWork admitted)) emptyEnvironment))
    Core.Share identifier computation body -> do
      result <- inspectTail environment computation
      case result of
        CompleteInspection values -> inspectTail (envInsert (Generated identifier) values environment) body
        _ -> inspectSharing environment [(identifier,inspectionWork result)] body
    Core.Choice members -> do
      results <- mapM (inspectTail environment) members
      constructCloud (map inspectionWork results)
    Core.Associate input output | not (binds input) -> do
      keys <- inspectTail environment input
      values <- inspectTail environment output
      inspectRow keys values
    Core.Select operand -> inspectTail environment operand >>= inspectPrecipitation
    Core.Not condition -> inspectTail environment condition >>= inspectComplement environment
    _ -> CompleteInspection <$> evaluate environment expression


-- | Give future nominal constructions a stable execution occurrence before a
-- guard suspends them. Refinement can move facts between saved environments and
-- syntax; that must not replay an allocation which already succeeded in another
-- result of the same binding. Private elaborator references keep allocation
-- identity separate from world-sensitive result memoization.
--
-- The traversal is finite and does not enter association binder bodies or module
-- declarations: those create new activations when invoked or instantiated. IDs
-- are negative to remain disjoint from the nonnegative IDs emitted by Core.lower.
-- Their pending occurrences use the ordinary whole-context freshening machinery.
suspendAllocations :: Monad m => Environment -> Core.Expression -> Evaluation m Work
suspendAllocations captured expression = do
  (lowered, scope) <- visit captured expression
  pure (Deferred lowered scope)
  where
    visit scope node = case node of
      Core.New -> do
        state <- State.get
        let origin = nextLogical state
            identifier = negate (origin + 1)
            key = Generated identifier
        State.put state { nextLogical = origin + 1 }
        pure (Core.Local identifier, envPending key
          (BindingOccurrence origin [] (Deferred Core.New emptyEnvironment)) scope)
      Core.Associate input _ | binds input -> pure (node,scope)
      Core.Guard (Core.Associate input _) _ | binds input -> pure (node,scope)
      Core.Associate input output -> binary Core.Associate scope input output
      Core.Apply function argument -> binary Core.Apply scope function argument
      Core.Guard target condition -> binary Core.Guard scope target condition
      Core.Share identifier computation body -> binary (Core.Share identifier) scope computation body
      Core.Choice members -> do
        (reversed, next) <- foldM (\(values,current) member -> do
          (value,updated) <- visit current member
          pure (value:values,updated)) ([],scope) members
        pure (Core.Choice (reverse reversed),next)
      Core.Select target -> unary Core.Select scope target
      Core.Not target -> unary Core.Not scope target
      Core.Import fresh target -> unary (Core.Import fresh) scope target
      _ -> pure (node,scope)
    unary constructor scope target = do
      (updated,next) <- visit scope target
      pure (constructor updated,next)
    binary constructor scope left right = do
      (first,next) <- visit scope left
      (second,final) <- visit next right
      pure (constructor first second,final)


-- | A pending binding is specialized against the caller's immutable refinement
-- records. No source definition is replayed: only saved finite Work is resumed.
inspectBinding :: Monad m => Environment -> Key -> Evaluation m Inspection
inspectBinding environment key = case Map.lookup key (pendingBindings environment) of
  Just work -> specializeWork environment work
  Nothing -> case envLookup key environment of
    Just values -> CompleteInspection <$> concatMapM (refineStored environment . resolve environment) values
    Nothing -> pure (CompleteInspection [])

specializeWork :: Monad m => Environment -> Work -> Evaluation m Inspection
specializeWork environment occurrence@(BindingOccurrence origin support work) = case Map.lookup origin (completedBindings environment) of
  Just values -> CompleteInspection <$> concatMapM (refineStored environment . resolve environment) values
  Nothing -> case work of
    ModuleExports {} -> specializeWork environment work >>= retainOccurrence origin support
    _ -> do
      worlds <- refineContexts (contextEnvironment environment) (refinementEntries environment) (Cloud (workValues work))
      mapM (\world -> mapM (\scope -> resumeWork scope occurrence) (contextsPure world)
        >>= combineInspection) worlds >>= combineInspection

specializeWork environment (ModuleExports name keys captured) =
  resumeModule name keys (envUnion (contextEnvironment environment) captured)
specializeWork environment work = do
  worlds <- refineContexts (contextEnvironment environment) (refinementEntries environment) (Cloud (workValues work))
  mapM (\world -> mapM (\scope -> resumeWork scope work) (contextsPure world)
    >>= combineInspection) worlds >>= combineInspection

contextEnvironment :: Environment -> Environment
contextEnvironment = envFilter (\key _ -> case key of
  Source _ -> False
  Generated _ -> False
  ModuleScope -> False
  _ -> True)


-- Direct branch facts specialize data before export; their restrictions must
-- not make unrelated exports conditional. Directed requirements remain available
-- and are applied only to contributions with matching support.
withoutDirectContext :: Environment -> Environment
withoutDirectContext = envFilter (\key _ -> case key of
  LogicalBinding _ -> False
  Conditions -> False
  Required -> False
  _ -> True)

inspectMembers :: Monad m => Environment -> [String] -> Inspection -> Evaluation m Inspection
inspectMembers _ [] result = pure result
inspectMembers environment (member:members) (StoppedInspection (SavedLookup (BindingOccurrence _ _ work) scope)) =
  inspectMembers environment (member:members) (StoppedInspection (SavedLookup work scope))
inspectMembers environment (member:members) result = do
  selected <- case result of
    StoppedInspection (SavedLookup (ModuleExports _ keys captured) scope)
      | member `elem` keys -> inspectBinding
          (envUnion (contextEnvironment environment) (envUnion (contextEnvironment scope) captured))
          (Source [member])
      | otherwise -> pure (CompleteInspection [])
    CompleteInspection values -> sequence
      [inspectApply value (StringValue member) | value <- values] >>= combineInspection
    _ -> inspectApplication result (CompleteInspection [StringValue member])
  inspectMembers environment members selected

resumeModule :: Monad m => String -> [String] -> Environment -> Evaluation m Inspection
resumeModule name keys captured = do
  updated <- refreshNamed keys captured
  if any (\key -> Map.member (Source [key]) (pendingBindings updated)) keys
    then pure (StoppedInspection (SavedLookup (ModuleExports name keys updated) emptyEnvironment))
    else do
      members <- concatMapM (\key -> do
        values <- concatMapM (refineStored (withoutDirectContext updated) . resolve updated)
          (envFind [] (Source [key]) updated)
        pure [Row (StringValue key) value | value <- values]) keys
      pure (CompleteInspection [Sealed (Cloud (List.nub members))])

refreshBindings :: Monad m => Environment -> Evaluation m Environment
refreshBindings environment = refreshNamed
  [name | (Source [name],_) <- Map.toList (pendingBindings environment)] environment

refreshNamed :: Monad m => [String] -> Environment -> Evaluation m Environment
refreshNamed keys initial = foldM refresh initial
  (List.sortOn (\name -> Map.findWithDefault maxBound (Source [name]) (bindingOrigins initial)) keys)
  where
    refresh environment name = case Map.lookup (Source [name]) (pendingBindings environment) of
      Nothing -> pure environment
      Just work -> do
        result <- specializeWork environment work
        pure (case result of
          CompleteInspection values -> envInsert (Source [name]) values environment
          _ -> envPending (Source [name]) (inspectionWork result) environment)

declarationKeys :: [Syntax.Declaration] -> [String]
declarationKeys = List.nub . concatMap keys
  where
    keys declaration = case declaration of
      Syntax.Bind name _ -> [name]
      Syntax.Namespace name _ -> [name]
      Syntax.Spread _ -> []
      Syntax.AnnotatedDeclaration _ target -> keys target

bindingWork :: Environment -> Key -> Work
bindingWork environment key = case Map.lookup key (pendingBindings environment) of
  Just work -> work
  Nothing -> alternativeWork (map Evaluated (envFind [] key environment))

bindingValues :: Environment -> Key -> [Value]
bindingValues environment = workValues . bindingWork environment

environmentValues :: Environment -> [Value]
environmentValues environment = concat (envElems environment)
  ++ concatMap workValues (Map.elems (pendingBindings environment))


withoutOccurrence :: Work -> Work
withoutOccurrence (BindingOccurrence _ _ work) = withoutOccurrence work
withoutOccurrence work = work

importInspection :: Monad m => Inspection -> Evaluation m Inspection
importInspection result = case result of
  CompleteInspection values -> CompleteInspection <$> mapM importClosed values
  StoppedInspection (SavedLookup work scope) -> do
    cloned <- freshenWork (Scoped scope (withoutOccurrence work))
    case cloned of
      Scoped freshScope (ModuleExports name keys captured) -> pure (StoppedInspection
        (SavedLookup (ModuleExports name keys (envUnion (contextEnvironment freshScope) captured)) emptyEnvironment))
      _ -> reject "import requires a sealed module definition"
  MixedInspection {} -> reject "import requires a sealed module definition"


-- | Import freshening is one finite renaming for the entire sealed context.
-- Assignment keys, directed dependency supports, saved work and closure captures
-- all use the same map. Nominal UUID identities are intentionally unchanged.
freshenWork :: Monad m => Work -> Evaluation m Work
freshenWork work = do
  state <- State.get
  let identifiers = List.sort (List.nub (allWorkIds work))
      first = nextLogical state
      renaming = Map.fromList (zip identifiers [first..])
  State.put state { nextLogical = first + length identifiers }
  pure (renameWork renaming work)

allEnvironmentIds :: Environment -> [Int]
allEnvironmentIds environment = concatMap keyIds (map fst (envToList environment))
  ++ concatMap allValueIds (concat (envElems environment))
  ++ concatMap allWorkIds (Map.elems (pendingBindings environment))
  ++ Map.elems (bindingOrigins environment) ++ Map.keys (completedBindings environment)
  ++ concatMap allValueIds (concat (Map.elems (completedBindings environment)))
  where
    keyIds (LogicalBinding identifier) = [identifier]
    keyIds (Refinement identifiers) = identifiers
    keyIds _ = []


allValueIds :: Value -> [Int]
allValueIds value = logicalIds value ++ case value of
  Rule _ _ captured -> allEnvironmentIds captured
  Solved bindings result -> allValueIds result ++ concatMap (allValueIds . snd) bindings
  Restricted conditions result -> allValueIds result ++ concat [allValueIds a ++ allValueIds b | (a,b) <- conditions]
  Row key result -> allValueIds key ++ allValueIds result
  Cloud members -> concatMap allValueIds members
  Operation _ values -> concatMap allValueIds values
  Sealed interface -> allValueIds interface
  _ -> []

allWorkIds :: Work -> [Int]
allWorkIds work = concatMap allValueIds (workValues work) ++ case work of
  BindingOccurrence origin support target -> origin : support ++ allWorkIds target
  Scoped scope nested -> allEnvironmentIds scope ++ allWorkIds nested
  Shared bindings _ scope -> allEnvironmentIds scope ++ concatMap (allWorkIds . snd) bindings
  Deferred _ scope -> allEnvironmentIds scope
  ModuleExports _ _ scope -> allEnvironmentIds scope
  Application f x -> allWorkIds f ++ allWorkIds x
  Alternatives xs -> concatMap allWorkIds xs
  ConstructCloud xs -> concatMap allWorkIds xs
  ConstructRow k v -> allWorkIds k ++ allWorkIds v
  Precipitation x -> allWorkIds x
  Guarded x c -> allWorkIds x ++ allWorkIds c
  Complement x -> allWorkIds x
  Evaluated _ -> []

renameEnvironment :: Map.Map Int Int -> Environment -> Environment
renameEnvironment renaming environment = Environment
  (Map.fromList [(key k,map (renameValue renaming) values) | (k,values) <- envToList environment])
  (Map.fromList [(key k,renameWork renaming work) | (k,work) <- Map.toList (pendingBindings environment)])
  (Map.fromList [(key k,identifier origin) | (k,origin) <- Map.toList (bindingOrigins environment)])
  (Map.fromList [(identifier origin,map (renameValue renaming) values) | (origin,values) <- Map.toList (completedBindings environment)])
  where
    identifier old = Map.findWithDefault old old renaming
    key (LogicalBinding old) = LogicalBinding (identifier old)
    key (Refinement olds) = Refinement (map identifier olds)
    key other = other

renameValue :: Map.Map Int Int -> Value -> Value
renameValue renaming value = case value of
  Logical old -> Logical (identifier old)
  Solved bindings result -> Solved [(identifier old,recur target) | (old,target) <- bindings] (recur result)
  Restricted conditions result -> Restricted [(recur a,recur b) | (a,b) <- conditions] (recur result)
  Row key result -> Row (recur key) (recur result)
  Cloud members -> Cloud (map recur members)
  Rule input output captured -> Rule input output (renameEnvironment renaming captured)
  Operation name values -> Operation name (map recur values)
  Sealed interface -> Sealed (recur interface)
  _ -> value
  where
    identifier old = Map.findWithDefault old old renaming
    recur = renameValue renaming

renameWork :: Map.Map Int Int -> Work -> Work
renameWork renaming work = case work of
  BindingOccurrence origin support target -> BindingOccurrence (Map.findWithDefault origin origin renaming) (map (\i -> Map.findWithDefault i i renaming) support) (recur target)
  Evaluated value -> Evaluated (renameValue renaming value)
  Application f x -> Application (recur f) (recur x)
  Alternatives xs -> Alternatives (map recur xs)
  ConstructCloud xs -> ConstructCloud (map recur xs)
  ConstructRow k v -> ConstructRow (recur k) (recur v)
  Precipitation x -> Precipitation (recur x)
  Guarded x c -> Guarded (recur x) (recur c)
  Complement x -> Complement (recur x)
  Scoped scope x -> Scoped (renameEnvironment renaming scope) (recur x)
  Shared bindings body scope -> Shared [(i,recur x) | (i,x) <- bindings] body (renameEnvironment renaming scope)
  Deferred expression scope -> Deferred expression (renameEnvironment renaming scope)
  ModuleExports name keys scope -> ModuleExports name keys (renameEnvironment renaming scope)
  where recur = renameWork renaming

inspectGuard :: Monad m => Environment -> Core.Expression -> [Value] -> Evaluation m Inspection
inspectGuard environment target values = do
  admitted <- concatMapM (admit environment) values
  scopes <- mapM refreshBindings admitted
  case scopes of
    [] -> pure (CompleteInspection [])
    [scope] -> inspectTail scope target >>= attachInspection scope
    _ -> inspectTail (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] environment) target

-- Independent shared computations can be cached before an earlier one finishes.
-- This permits a later empty field to refute a complete-product guard without
-- pretending the earlier field has a successful value.
inspectSharing :: Monad m => Environment -> [(Int,Work)] -> Core.Expression -> Evaluation m Inspection
inspectSharing environment bindings body = case body of
  Core.Share identifier computation rest
    | not (usesGenerated (map fst bindings) computation) -> do
        result <- inspectTail environment computation
        let next = case result of
              CompleteInspection values -> envInsert (Generated identifier) values environment
              _ -> environment
        inspectSharing next (bindings ++ [(identifier,inspectionWork result)]) rest
  _ -> if definitelyAbsent environment body then pure (CompleteInspection [])
    else pure (StoppedInspection (SavedLookup (Shared bindings body environment) emptyEnvironment))

usesGenerated :: [Int] -> Core.Expression -> Bool
usesGenerated identifiers expression = case expression of
  Core.Local identifier -> identifier `elem` identifiers
  Core.Apply f x -> usesGenerated identifiers f || usesGenerated identifiers x
  Core.Associate p r -> usesGenerated identifiers p || usesGenerated identifiers r
  Core.Choice members -> any (usesGenerated identifiers) members
  Core.Guard target condition -> usesGenerated identifiers target || usesGenerated identifiers condition
  Core.Not condition -> usesGenerated identifiers condition
  Core.Select operand -> usesGenerated identifiers operand
  Core.Share identifier computation body -> usesGenerated identifiers computation
    || usesGenerated (filter (/= identifier) identifiers) body
  _ -> False

-- Conservative definedness only: unknown is never absence. In particular the
-- complement of an empty cached result set is unconditional success, which can
-- refute a surrounding complement of a sum without inspecting other branches.
definitelyAbsent :: Environment -> Core.Expression -> Bool
definitelyAbsent environment expression = definition expression == Just False
  where
    definition node = case node of
      Core.Local identifier -> case envLookup (Generated identifier) environment of
        Just [] -> Just False
        Just values | any (not . contextual) values -> Just True
        _ -> Nothing
      Core.Not condition -> not <$> definition condition
      Core.Select (Core.Choice members) ->
        let states = map definition members
        in if Just True `elem` states then Just True
           else if all (== Just False) states then Just False else Nothing
      Core.Choice _ -> Just True
      Core.Guard target condition -> case (definition target,definition condition) of
        (Just False,_) -> Just False
        (_,Just False) -> Just False
        (Just True,Just True) -> Just True
        _ -> Nothing
      _ -> Nothing

inspectApply :: Monad m => Value -> Value -> Evaluation m Inspection
inspectApply function argument = do
  tick
  scopes <- admit emptyEnvironment function >>= concatMapM (`admit` argument)
  mapM (\scope -> inspectBare (resolve scope (bare function)) (resolve scope (bare argument))
    >>= attachInspection scope) scopes >>= combineInspection
  where
    inspectBare target actual = case target of
      Logical _ -> pure (StoppedInspection (SavedLookup (Application (Evaluated target) (Evaluated actual)) emptyEnvironment))
      Sealed interface -> inspectApply interface actual
      Cloud members -> mapM (`inspectApply` actual) members >>= combineInspection
      Rule input output captured -> do
        scopes <- match captured input actual
        allocating <- if length scopes > 1 then mayAllocate captured output else pure False
        if allocating then do
          let readsParameters = referencesToParameters (localNames input) output /= output
          if readsParameters then reject "allocation under distinct parameter matches requires structural occurrence sharing"
            else inspectTail (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] captured) output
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
  case saved of
    SavedLookup work scope | structuralRelation work -> demandRelation scope work argument
    _ -> continueApplication FunctionPosition saved argument
inspectApplication (CompleteInspection [function]) (StoppedInspection saved) =
  continueApplication ArgumentPosition saved function
inspectApplication functions arguments = do
  left <- inspectionBranches functions
  right <- inspectionBranches arguments
  if length left > 1 || length right > 1 then
    sequence [inspectApplication f a | f <- left, a <- right] >>= combineInspection
  else pure (StoppedInspection (SavedLookup
    (Application (inspectionWork functions) (inspectionWork arguments)) emptyEnvironment))

structuralRelation :: Work -> Bool
structuralRelation (BindingOccurrence _ _ work) = structuralRelation work
structuralRelation ModuleExports {} = True
structuralRelation (ConstructCloud _) = True
structuralRelation (ConstructRow _ _) = True
structuralRelation (Scoped _ work) = structuralRelation work
structuralRelation _ = False

-- Known keys can exclude an unfinished association without demanding its
-- output. This is relation lookup, not completion of the containing cloud.
demandRelation :: Monad m => Environment -> Work -> Value -> Evaluation m Inspection
demandRelation scope work argument = do
  tick
  case work of
    BindingOccurrence _ _ target -> demandRelation scope target argument
    ModuleExports _ keys captured -> case argument of
      StringValue key | key `elem` keys -> inspectBinding
        (envUnion (contextEnvironment scope) captured) (Source [key])
      StringValue _ -> pure (CompleteInspection [])
      _ -> pure (StoppedInspection (SavedLookup (Application work (Evaluated argument)) scope))
    ConstructCloud members -> mapM (\member -> demandRelation scope member argument) members >>= combineInspection
    ConstructRow key result -> do
      keys <- resumeWork scope key
      case keys of
        CompleteInspection values -> do
          matches <- concatMapM (\value -> unify scope value argument) values
          mapM (\next -> resumeWork next result >>= attachInspection next) matches >>= combineInspection
        _ -> pure (StoppedInspection (SavedLookup (Application work (Evaluated argument)) scope))
    Scoped saved target -> do
      scopes <- admitSaved scope saved
      mapM (\next -> demandRelation next target argument) scopes >>= combineInspection
    Evaluated value -> inspectApply (scopeResult scope value) (scopeResult scope argument)
    _ -> pure (StoppedInspection (SavedLookup (Application work (Evaluated argument)) scope))

inspectionWork :: Inspection -> Work
inspectionWork result = case result of
  CompleteInspection [value] -> Evaluated value
  CompleteInspection values -> alternativeWork (map Evaluated values)
  StoppedInspection (SavedLookup work scope) -> scopedWork scope work
  MixedInspection _ (SavedLookup work scope) -> scopedWork scope work

scopedWork :: Environment -> Work -> Work
scopedWork scope work | Map.null (successfulBindings scope) && Map.null (pendingBindings scope) = resolveWork scope work
scopedWork scope work = Scoped scope work

alternativeWork :: [Work] -> Work
alternativeWork works = case concatMap alternativeMembers works of
  [work] -> work
  members -> Alternatives members

alternativeMembers :: Work -> [Work]
alternativeMembers (Alternatives members) = concatMap alternativeMembers members
alternativeMembers (Scoped scope target) = map (scopedWork scope) (alternativeMembers target)
alternativeMembers target = [target]

inspectionBranches :: Monad m => Inspection -> Evaluation m [Inspection]
inspectionBranches result = case result of
  CompleteInspection values -> pure [CompleteInspection [value] | value <- values]
  StoppedInspection (SavedLookup work scope) -> split work >>= mapM (attachInspection scope)
  MixedInspection _ (SavedLookup work scope) -> split work >>= mapM (attachInspection scope)
  where
    split (Alternatives works) = concatMapM split works
    split (Scoped scope work) = split work >>= mapM (attachInspection scope)
    split (Evaluated value) = pure [CompleteInspection [value]]
    split work = pure [StoppedInspection (SavedLookup work emptyEnvironment)]

knownValues :: Inspection -> [Value]
knownValues (CompleteInspection values) = values
knownValues (MixedInspection values _) = values
knownValues (StoppedInspection _) = []

inspectRow :: Monad m => Inspection -> Inspection -> Evaluation m Inspection
inspectRow (CompleteInspection []) _ = pure (CompleteInspection [])
inspectRow _ (CompleteInspection []) = pure (CompleteInspection [])
inspectRow (CompleteInspection keys) (CompleteInspection values) = do
  rows <- concatMapM (\(key,value) -> do
    scopes <- admit emptyEnvironment key >>= concatMapM (`admit` value)
    pure [scopeResult scope (Row (resolve scope (bare key)) (resolve scope (bare value)))
      | scope <- scopes]) [(key,value) | key <- keys, value <- values]
  pure (CompleteInspection (List.nub rows))
inspectRow keys values = do
  completed <- inspectRow (CompleteInspection (knownValues keys)) (CompleteInspection (knownValues values))
  let saved = SavedLookup (ConstructRow (inspectionWork keys) (inspectionWork values)) emptyEnvironment
  pure (if null (knownValues completed) then StoppedInspection saved
    else MixedInspection (knownValues completed) saved)

constructCloud :: Monad m => [Work] -> Evaluation m Inspection
constructCloud works = do
  results <- mapM (resumeWork emptyEnvironment) works
  if all complete results then do
    value <- materialize (Cloud (List.nub (concatMap knownValues results)))
    pure (CompleteInspection [value])
  else pure (StoppedInspection (SavedLookup
    (ConstructCloud (concatMap (alternativeMembers . inspectionWork) results)) emptyEnvironment))
  where
    complete (CompleteInspection _) = True
    complete _ = False

inspectPrecipitation :: Monad m => Inspection -> Evaluation m Inspection
inspectPrecipitation (CompleteInspection values) =
  CompleteInspection . List.nub <$> concatMapM (precipitate emptyEnvironment) values
inspectPrecipitation result = case inspectionWork result of
  ConstructCloud members -> mapM (resumeWork emptyEnvironment) members >>= combineInspection
  Scoped scope (ConstructCloud members) -> mapM (resumeWork scope) members >>= combineInspection
  work -> pure (StoppedInspection (SavedLookup (Precipitation work) emptyEnvironment))

inspectComplement :: Monad m => Environment -> Inspection -> Evaluation m Inspection
inspectComplement scope (CompleteInspection values) = do
  scopes <- negateResults scope values
  pure (CompleteInspection [scopeResult branch (Cloud []) | branch <- scopes])
inspectComplement _ result
  | any (not . contextual) (knownValues result) = pure (CompleteInspection [])
  | otherwise = pure (StoppedInspection (SavedLookup (Complement (inspectionWork result)) emptyEnvironment))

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
      result -> case position of
        FunctionPosition -> inspectApplication result (CompleteInspection [scopeResult scope actual])
        ArgumentPosition -> inspectApplication (CompleteInspection [scopeResult scope actual]) result) scopes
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
    BindingOccurrence origin support target -> case Map.lookup origin (completedBindings scope) of
      Just values -> pure (CompleteInspection (map (resolve scope) values))
      Nothing -> memoOccurrence scope origin support target (resumeWork scope target >>= retainOccurrence origin support)
    Evaluated value -> pure (CompleteInspection [scopeResult scope (resolve scope value)])
    Application function argument -> do
      functions <- resumeWork scope function
      arguments <- resumeWork scope argument
      inspectApplication functions arguments
    Alternatives alternatives -> mapM (resumeWork scope) alternatives >>= combineInspection
    ConstructCloud members -> constructCloud (map (scopedWork scope) members)
    ConstructRow key result -> do
      keys <- resumeWork scope key
      values <- resumeWork scope result
      inspectRow keys values
    Precipitation operand -> resumeWork scope operand >>= inspectPrecipitation
    Complement condition -> resumeWork scope condition >>= inspectComplement scope
    Guarded target condition -> do
      admitted <- resumeWork scope condition
      case admitted of
        CompleteInspection values -> do
          scopes <- concatMapM (admit scope) values
          mapM (\next -> resumeWork next target >>= attachInspection next) scopes >>= combineInspection
        _ -> pure (StoppedInspection (SavedLookup (Guarded target (inspectionWork admitted)) scope))
    Scoped saved target -> do
      scopes <- admitSaved scope saved
      mapM (\next -> resumeWork next target) scopes >>= combineInspection
    Shared bindings body captured -> do
      results <- mapM (\(identifier,computation) -> do
        result <- resumeWork scope computation
        pure (identifier,result)) bindings
      let environment = foldl (\current (identifier,result) -> case result of
            CompleteInspection values -> envInsert (Generated identifier) values current
            _ -> current) (resolveEnvironment scope captured) results
      if all (\(_,result) -> case result of CompleteInspection _ -> True; _ -> False) results then
        inspectTail environment body
      else inspectSharing environment [(identifier,inspectionWork result) | (identifier,result) <- results] body
    ModuleExports name keys captured -> resumeModule name keys (envUnion (contextEnvironment scope) captured)
    Deferred expression captured -> inspectTail (resolveEnvironment scope captured) expression


-- Original supports survive specialization; a later contribution to the same
-- public key includes the dependencies of earlier pending occurrences.
occurrenceSupport :: Work -> [Int]
occurrenceSupport work = case work of
  BindingOccurrence _ support _ -> support
  Alternatives alternatives -> concatMap occurrenceSupport alternatives
  Scoped _ target -> occurrenceSupport target
  _ -> concatMap logicalIds (workValues work)

retainOccurrence :: Monad m => Int -> [Int] -> Inspection -> Evaluation m Inspection
retainOccurrence origin support result = pure (case result of
  CompleteInspection _ -> result
  StoppedInspection _ -> StoppedInspection (SavedLookup (BindingOccurrence origin support (inspectionWork result)) emptyEnvironment)
  MixedInspection values _ -> MixedInspection values (SavedLookup (BindingOccurrence origin support (inspectionWork result)) emptyEnvironment))

resolveWork :: Environment -> Work -> Work
resolveWork scope work = case work of
  BindingOccurrence origin support target -> case Map.lookup origin (completedBindings scope) of
    Just values -> alternativeWork (map (Evaluated . resolve scope) values)
    Nothing -> BindingOccurrence origin support (resolveWork scope target)
  Evaluated value -> Evaluated (resolve scope value)
  Application function argument -> Application (resolveWork scope function) (resolveWork scope argument)
  Alternatives alternatives -> Alternatives (map (resolveWork scope) alternatives)
  ConstructCloud members -> ConstructCloud (map (resolveWork scope) members)
  ConstructRow key result -> ConstructRow (resolveWork scope key) (resolveWork scope result)
  Precipitation operand -> Precipitation (resolveWork scope operand)
  Complement operand -> Complement (resolveWork scope operand)
  Guarded target condition -> Guarded (resolveWork scope target) (resolveWork scope condition)
  Scoped saved target -> Scoped (resolveEnvironment scope saved) (resolveWork scope target)
  Shared bindings body captured -> Shared [(identifier,resolveWork scope computation)
    | (identifier,computation) <- bindings] body (resolveEnvironment scope captured)
  ModuleExports name keys captured -> ModuleExports name keys (resolveEnvironment scope captured)
  Deferred expression captured -> Deferred expression (resolveEnvironment scope captured)

workValues :: Work -> [Value]
workValues work = case work of
  BindingOccurrence _ _ target -> workValues target
  Evaluated value -> [value]
  Application function argument -> workValues function ++ workValues argument
  Alternatives alternatives -> concatMap workValues alternatives
  ConstructCloud members -> concatMap workValues members
  ConstructRow key result -> workValues key ++ workValues result
  Precipitation operand -> workValues operand
  Complement operand -> workValues operand
  Guarded target condition -> workValues target ++ workValues condition
  Scoped scope target -> scopeResult scope (Cloud []) : workValues target
  Shared bindings body captured -> concatMap (workValues . snd) bindings ++
    environmentValues (foldr (envDelete . Generated . fst)
      (usedCapture (Core.Choice []) body captured) bindings)
  ModuleExports _ keys captured -> concatMap (bindingValues captured . Source . pure) keys
  Deferred expression captured -> environmentValues (usedCapture (Core.Choice []) expression captured)

attachInspection :: Monad m => Environment -> Inspection -> Evaluation m Inspection
attachInspection scope result = case result of
  CompleteInspection values -> CompleteInspection <$> concatMapM (attach scope) values
  StoppedInspection (SavedLookup work saved) -> do
    scopes <- admitSaved scope saved
    mapM (\next -> refreshWork next work) scopes >>= combineInspection
  MixedInspection _ (SavedLookup work saved) -> do
    scopes <- admitSaved scope saved
    mapM (\next -> resumeWork next work) scopes >>= combineInspection

combineInspection :: Monad m => [Inspection] -> Evaluation m Inspection
combineInspection results = case [saved | StoppedInspection saved <- results] of
  [] | all complete results -> pure (CompleteInspection values)
  [saved] | null values, length results == 1 -> pure (StoppedInspection saved)
  _ -> let saved = SavedLookup (alternativeWork (map inspectionWork results)) emptyEnvironment
       in pure (if null values then StoppedInspection saved else MixedInspection values saved)
  where
    values = List.nub (concatMap knownValues results)
    complete (CompleteInspection _) = True
    complete _ = False


-- Module binders are public keys, so hygiene must rename enclosing generated
-- binders rather than alter those declarations. This finite traversal reserves
-- every future local declaration before allocating reconstruction names.
workBinderNames :: Work -> [String]
workBinderNames work = case work of
  BindingOccurrence _ _ target -> workBinderNames target
  Evaluated value -> valueNames value
  Application f x -> workBinderNames f ++ workBinderNames x
  Alternatives xs -> concatMap workBinderNames xs
  ConstructCloud xs -> concatMap workBinderNames xs
  ConstructRow k v -> workBinderNames k ++ workBinderNames v
  Precipitation x -> workBinderNames x
  Guarded x c -> workBinderNames x ++ workBinderNames c
  Complement x -> workBinderNames x
  Scoped _ x -> workBinderNames x
  Shared bindings body _ -> concatMap (workBinderNames . snd) bindings ++ expressionNames body
  ModuleExports _ keys _ -> keys
  Deferred expression _ -> expressionNames expression
  where
    valueNames value = case value of
      Rule input output captured -> expressionNames input ++ expressionNames output
        ++ concatMap valueNames (environmentValues (usedCapture input output captured))
      Solved _ result -> valueNames result
      Restricted _ result -> valueNames result
      Row key result -> valueNames key ++ valueNames result
      Cloud members -> concatMap valueNames members
      Sealed interface -> valueNames interface
      Operation _ values -> concatMap valueNames values
      _ -> []
    expressionNames expression = case expression of
      Core.Module _ declarations -> concatMap declarationNames declarations
      Core.Apply f x -> expressionNames f ++ expressionNames x
      Core.Associate p r -> expressionNames p ++ expressionNames r
      Core.Choice xs -> concatMap expressionNames xs
      Core.Guard x c -> expressionNames x ++ expressionNames c
      Core.Not x -> expressionNames x
      Core.Select x -> expressionNames x
      Core.Share _ x y -> expressionNames x ++ expressionNames y
      Core.Import _ x -> expressionNames x
      _ -> []
    declarationNames declaration = case declaration of
      Syntax.Bind name value -> name : expressionNames (Core.lower value)
      Syntax.Namespace name children -> name : concatMap declarationNames children
      Syntax.Spread value -> expressionNames (Core.lower value)
      Syntax.AnnotatedDeclaration _ target -> declarationNames target

-- | Reconstruct an interrupted application from evaluated operands in one shared
-- lexical scope. Nominal identities must already have names in the extraction
-- scope; anonymous allocation cannot be represented by replaying @new@.
-- Pending named results are passed as ordinary module-reader closures. A
-- closure is a value even while its private binding remains unfinished.
prepareSourceSharing :: Monad m => Work -> Evaluation m ()
prepareSourceSharing work = State.modify' (\state -> state
  { sourceSharedWork = Map.fromList [(origin,target) | (origin,targets) <- Map.toList grouped,
      length targets > 1, target:_ <- [targets], null (occurrences target),
      all ((== semanticWork target) . semanticWork) targets] })
  where
    grouped = Map.fromListWith (++) [(origin,[target]) | (origin,target) <- occurrences work]
    occurrences node = case node of
      BindingOccurrence origin _ target -> (origin,target) : occurrences target
      Evaluated value -> valueOccurrences value
      Application f x -> occurrences f ++ occurrences x
      Alternatives members -> concatMap occurrences members
      ConstructCloud members -> concatMap occurrences members
      ConstructRow key result -> occurrences key ++ occurrences result
      Precipitation target -> occurrences target
      Complement target -> occurrences target
      Guarded target condition -> occurrences target ++ occurrences condition
      Scoped _ target -> occurrences target
      Shared bindings body saved -> concatMap (occurrences . snd) bindings
        ++ capturedOccurrences (usedCapture (Core.Choice []) body saved)
      ModuleExports _ keys saved -> concatMap (occurrences . bindingWork saved . Source . pure) keys
      Deferred expression saved -> capturedOccurrences (usedCapture (Core.Choice []) expression saved)
    capturedOccurrences saved = concatMap (concatMap valueOccurrences) (envElems saved)
      ++ concat [occurrences pending | (key,pending) <- Map.toList (pendingBindings saved),
           not (privateAllocation key pending)]
    -- A frozen allocation is executed only inside its original guard. Hoisting
    -- a naked @new@ into a module-reader thunk would evaluate it on readback
    -- before that guard succeeds. Share the enclosing guarded occurrence instead.
    privateAllocation (Generated identifier) (BindingOccurrence _ [] (Deferred Core.New saved)) =
      identifier < 0 && saved == emptyEnvironment
    privateAllocation _ _ = False
    valueOccurrences value = case value of
      Solved bindings result -> valueOccurrences result ++ concatMap (valueOccurrences . snd) bindings
      Restricted conditions result -> valueOccurrences result ++ concat [valueOccurrences a ++ valueOccurrences b | (a,b) <- conditions]
      Rule input output saved -> capturedOccurrences (usedCapture input output saved)
      Row key result -> valueOccurrences key ++ valueOccurrences result
      Cloud members -> concatMap valueOccurrences members
      Operation _ operands -> concatMap valueOccurrences operands
      Sealed interface -> valueOccurrences interface
      _ -> []

sourceThunk :: Monad m => [String] -> Int -> Evaluation m Syntax.Expression -> Evaluation m (Maybe Syntax.Expression)
sourceThunk occupied origin produce = do
  state <- State.get
  case Map.lookup origin (sourceThunkReferences state) of
    Just reference -> pure (Just reference)
    Nothing | Map.notMember origin (sourceSharedWork state) -> pure Nothing
    Nothing -> do
      source <- produce
      current <- State.get
      let used = occupied ++ Set.toList (reservedNames current)
            ++ map fst (sourceThunkDefinitions current)
          name = freshSourceName used
          reader = Syntax.Associate (Syntax.Introduce "ignored") (Syntax.Name ["value"])
          definition = Syntax.Apply (Syntax.Module "Saved"
            [Syntax.Bind "value" source,Syntax.Bind "reader" reader]) (Syntax.Text "reader")
          reference = Syntax.Apply (Syntax.Name [name]) (Syntax.Number 0)
      State.put current
        { sourceThunkReferences = Map.insert origin reference (sourceThunkReferences current)
        , sourceThunkDefinitions = sourceThunkDefinitions current ++ [(name,definition)] }
      pure (Just reference)

wrapSourceThunks :: Monad m => Syntax.Expression -> Evaluation m Syntax.Expression
wrapSourceThunks body = do
  definitions <- sourceThunkDefinitions <$> State.get
  pure (foldr (\(name,definition) result -> Syntax.Apply
    (Syntax.Associate (Syntax.Introduce name) result) definition) body definitions)

reconstructLookupIn :: [([String], [Value])] -> SavedLookup -> Either String Syntax.Expression
reconstructLookupIn bindings (SavedLookup work scope) = bounded $ do
  registerBindings bindings
  State.modify' (\state -> state { reservedNames = Set.union (reservedNames state)
    (Set.fromList (workBinderNames work)) })
  -- This package is reconstruction machinery, not a conjunction of operands.
  -- Alternative-local facts must stay inside their branch: normalizing the
  -- package as one relation would make incompatible branch contexts conditional
  -- array rows and could conjoin independent alternatives.
  let packaged = scopeResult scope (Cloud
        [Row (IntegerValue index) (resolve scope value)
          | (index,value) <- zip [0..] (workValues work)])
  names <- logicalScope packaged
  prepareSourceSharing work
  body <- workSource names packaged >>= wrapSourceThunks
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
      (BindingOccurrence origin _ target,_) -> do
        let count = length (workValues target)
        thunk <- sourceThunk occupied origin (sourceWork occupied target)
        case thunk of
          Just reference -> pure (reference,drop count operands)
          Nothing -> do
            references <- sourceOccurrences <$> State.get
            case Map.lookup origin references of
              Just reference -> pure (reference,drop count operands)
              Nothing -> emit occupied target operands
      (Evaluated _,value:remaining) -> do
        source <- sourceIn occupied value
        pure (source,remaining)
      (Application function argument,_) -> do
        (functionSource,afterFunction) <- emit occupied function operands
        (argumentSource,remaining) <- emit occupied argument afterFunction
        pure (Syntax.Apply functionSource argumentSource,remaining)
      (Alternatives alternatives,_) -> do
        (sources,remaining) <- emitMany occupied alternatives operands
        pure (Syntax.Select (Syntax.Choice sources),remaining)
      (ConstructCloud members,_) -> do
        (sources,remaining) <- emitMany occupied members operands
        pure (Syntax.Choice sources,remaining)
      (ConstructRow key result,_) -> do
        (keySource,afterKey) <- emit occupied key operands
        (valueSourceExpression,remaining) <- emit occupied result afterKey
        pure (Syntax.Associate keySource valueSourceExpression,remaining)
      (Precipitation operand,_) -> do
        (source,remaining) <- emit occupied operand operands
        pure (Syntax.Select source,remaining)
      (Complement operand,_) -> do
        (source,remaining) <- emit occupied operand operands
        pure (Syntax.Not source,remaining)
      (Guarded target condition,_) -> do
        (targetSource,afterTarget) <- emit occupied target operands
        (conditionSource,remaining) <- emit occupied condition afterTarget
        pure (Syntax.Guard targetSource conditionSource,remaining)
      (Scoped _ target,context:remaining) -> do
        (source,afterTarget) <- emit occupied target remaining
        condition <- sourceIn occupied context
        pure (Syntax.Guard source condition,afterTarget)
      (ModuleExports name keys captured,_) -> do
        before <- sourceOccurrences <$> State.get
        (declarations,remaining) <- foldM (\(declarations,remaining) key -> do
          let memberWork = bindingWork captured (Source [key])
          (source,rest) <- emit occupied memberWork remaining
          registerSourceOccurrence captured key
          pure (declarations ++ [Syntax.Bind key source],rest)) ([],operands) keys
        State.modify' (\state -> state { sourceOccurrences = before })
        pure (Syntax.Module name declarations, remaining)
      (Deferred expression captured,_) -> do
        let captures = usedCapture (Core.Choice []) expression captured
            count = length (environmentValues captures)
            (values,remaining) = splitAt count operands
        environment <- restoreCaptures captures values
        source <- futureSource occupied environment Map.empty Map.empty expression
        pure (source,remaining)
      (Shared bindingsToShare body captured,_) -> do
        reserved <- reservedNames <$> State.get
        let used = Set.toList reserved ++ occupied
        (computations,afterComputation) <- emitMany used (map snd bindingsToShare) operands
        thunks <- sourceThunkDefinitions <$> State.get
        let captures = foldr (envDelete . Generated . fst) (usedCapture (Core.Choice []) body captured) bindingsToShare
            count = length (environmentValues captures)
            (values,remaining) = splitAt count afterComputation
            binders = sourceNames (map fst thunks ++ used) (length bindingsToShare)
            shared = Map.fromList [(identifier,Syntax.Select (Syntax.Name [binder]))
              | ((identifier,_),binder) <- zip bindingsToShare binders]
        environment <- restoreCaptures captures values
        bodySource <- futureSource (binders ++ used) environment Map.empty shared body
        pure (foldr (\(binder,computationSource) target ->
          Syntax.Apply (Syntax.Associate (Syntax.Introduce binder) target)
            (Syntax.Choice [computationSource])) bodySource (zip binders computations),remaining)
      _ -> reject "missing stopped computation operand"
    emitMany _ [] operands = pure ([],operands)
    emitMany occupied (node:nodes) operands = do
      (source,remaining) <- emit occupied node operands
      (rest,afterRest) <- emitMany occupied nodes remaining
      pure (source:rest,afterRest)
    restoreCaptures captures values = do
      let restore [] remaining = if null remaining then Just [] else Nothing
          restore ((key,old):entries) remaining = do
            let (current,rest) = splitAt (length old) remaining
            if length current /= length old then Nothing
              else ((key,current):) <$> restore entries rest
      let successfulCount = sum (map length (envElems captures))
      restored <- maybe (reject "missing deferred computation captures") (pure . envFromList)
        (restore (envToList captures) (take successfulCount values))
      pure restored { pendingBindings = pendingBindings captures }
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


-- Known extraction paths from an unfinished module are metadata, not a partial
-- successful module value. They let an allocated nominal be named without
-- replaying allocation or claiming its sibling computations have completed.
inspectionBindings :: Environment -> [([String],[Value])]
inspectionBindings environment = [(name,values) | (Source name,values) <- envToList environment]
  ++ concat [pendingPaths name work | (Source name,work) <- Map.toList (pendingBindings environment)]
  where
    pendingPaths path work = case work of
      BindingOccurrence _ _ target -> pendingPaths path target
      ModuleExports _ keys captured -> concatMap (memberPath path captured) keys
      ConstructCloud members -> concatMap (pendingPaths path) members
      ConstructRow (Evaluated (StringValue key)) result -> pendingPaths (path ++ [key]) result
      Evaluated value -> [(path,[value])]
      Alternatives alternatives -> concatMap (pendingPaths path) alternatives
      Scoped _ target -> pendingPaths path target
      _ -> []
    memberPath path captured key = case Map.lookup (Source [key]) (pendingBindings captured) of
      Just work -> pendingPaths (path ++ [key]) work
      Nothing -> [(path ++ [key],envFind [] (Source [key]) captured)]

-- | Reconstruct alternative results inside one lexical allocation scope.
-- This preserves correlations carried by variables shared between alternatives.
reconstructValuesIn :: [([String], [Value])] -> [Value] -> Either String Syntax.Expression
reconstructValuesIn bindings values = bounded $ do
  registerBindings bindings
  names <- logicalScope (Cloud values)
  prepareSourceSharing (Evaluated (Cloud values))
  body <- case values of
    [value] -> sourceIn names value
    _ -> Syntax.Select . Syntax.Choice <$> mapM (sourceIn names) values
  shared <- wrapSourceThunks body
  pure (bindLogicalScope names shared)

hasLogicalContext :: Value -> Bool
hasLogicalContext = not . null . logicalIds

-- | Reconstruct closed data and scoped closures. Nominal values require the
-- extraction-scope variant; runtime constructors refuse rather than invent names.
reconstructValue :: Value -> Either String Syntax.Expression
reconstructValue = bounded . valueSource

-- Module compilation stores successful and pending declarations separately.
-- Sealing retains their shared finite logical context; ordinary import freshens
-- that whole context once while preserving existing nominal identities.
bindProgram :: Monad m => Syntax.Program -> Evaluation m Environment
bindProgram (Syntax.Program declarations) = fst <$> bindDeclarations emptyEnvironment declarations

bindDeclarations :: Monad m => Environment -> [Syntax.Declaration] -> Evaluation m (Environment, [Value])
bindDeclarations initial declarations = do
  (environment, exports) <- foldM bind (initial, []) declarations
  let keys = List.nub [key | Row (StringValue key) _ <- exports] ++ declarationKeys declarations
  retained <- concatMapM (\key -> do
    values <- maybe (pure []) (concatMapM (refineStored environment)) (envLookup (Source [key]) environment)
    pure [Row (StringValue key) value | value <- values]) (List.nub keys)
  pure (environment, List.nub retained)
  where
    bind (environment, exports) declaration = do
      tick
      case declaration of
        Syntax.Bind name expression -> do
          result <- inspectTail environment (Core.lower expression)
          values <- mapM materialize (knownValues result)
          let previous = [resultValue | Row (StringValue key) resultValue <- exports, key == name]
              combined = List.nub (previous ++ values)
          state <- State.get
          let origin = nextLogical state
              originated = environment { bindingOrigins = Map.insert (Source [name]) origin (bindingOrigins environment) }
          State.put state { nextLogical = origin + 1 }
          let next = envInsert (Source [name]) combined originated
              contexts = [scopeResult scope (Cloud []) | value <- values,
                scope <- contextsPure value]
              inputs = expressionLogicalIds environment (Core.lower expression)
              dependencies = List.nub (if null inputs then concatMap logicalIds values else inputs)
              required
                | CompleteInspection _ <- result,
                  not (null dependencies) && (null values || any contextual values) =
                    retainRefinement dependencies contexts next
                | otherwise = next
          let stored = case result of
                CompleteInspection _ -> case Map.lookup (Source [name]) (pendingBindings environment) of
                  Nothing -> required
                  Just old -> envPending (Source [name]) (BindingOccurrence origin (List.nub (dependencies ++ occurrenceSupport (inspectionWork result) ++ occurrenceSupport old)) (alternativeWork (old : map Evaluated values))) required
                _ -> let earlier = case Map.lookup (Source [name]) (pendingBindings environment) of
                           Just old -> [old]
                           Nothing -> map Evaluated previous
                     in envPending (Source [name]) (BindingOccurrence origin (List.nub (dependencies ++ occurrenceSupport (inspectionWork result) ++ concatMap occurrenceSupport earlier)) (alternativeWork (earlier ++ [inspectionWork result]))) required
          updated <- refreshBindings stored
          pure (updated, exports ++ [Row (StringValue name) value | value <- values])
        Syntax.Namespace name children -> do
          let previous = case envLookup (Source [name]) environment of
                Just [Cloud members] -> members
                _ -> []
              scope = foldl (\current (key, values) -> envInsert (Source [key]) values current)
                environment [(key, [result | Row (StringValue other) result <- previous, other == key])
                  | key <- List.nub [key | Row (StringValue key) _ <- previous]]
          (childScope, members) <- bindDeclarations scope children
          let keys = List.nub (declarationKeys children ++ [key | Row (StringValue key) _ <- members])
              unfinished = any (\key -> Map.member (Source [key]) (pendingBindings childScope)) keys
              value = Cloud (List.nub (previous ++ members))
              work = ConstructCloud [ConstructRow (Evaluated (StringValue key)) (bindingWork childScope (Source [key])) | key <- keys]
          pure (if unfinished then envPending (Source [name]) work environment
                else envInsert (Source [name]) [value] environment,
            if unfinished then exports else exports ++ [Row (StringValue name) value])
        Syntax.Spread expression -> do
          values <- evaluate environment (Core.lower expression)
          members <- fmap concat (mapM interfaceMembers values)
          let keys = List.nub [key | Row (StringValue key) _ <- members]
              withMembers = foldl (\current key -> envInsert (Source [key])
                (List.nub (envFind [] (Source [key]) current ++ [value | Row (StringValue other) value <- members, other == key])) current) environment keys
          pure (withMembers, List.nub (exports ++ members))
        Syntax.AnnotatedDeclaration _ target -> bind (environment, exports) target
    interfaceMembers row@Row {} = pure [row]
    interfaceMembers rule@Rule {} = pure [rule]
    interfaceMembers (Cloud members) = pure members
    interfaceMembers (Sealed value) = interfaceMembers value
    interfaceMembers _ = reject "namespace spread requires an interface relation"

single :: Monad m => [Value] -> Evaluation m Value
single values = do
  normalized <- concatMapM (normalizeContext emptyEnvironment) values
  case List.nub (map project normalized) of
    [value] | not (null (logicalIds value)) -> reject "strict value-only API cannot retain a logical context"
            | otherwise -> pure value
    [] -> reject "I/O computation produced no request or result"
    _ -> reject "ambiguous I/O: multiple results require an explicit branch policy"

evaluate :: Monad m => Environment -> Core.Expression -> Evaluation m [Value]
evaluate environment expression = do
  case envLookup Required environment of
    Just [] -> pure []
    Just contexts -> do
      let lexical = envDelete Required environment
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
        evaluate (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] lexical) target
    Core.Share identifier computation body -> do
      values <- evaluate environment computation
      evaluate (envInsert (Generated identifier) values environment) body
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
    Core.Name name | Map.member (Source name) (pendingBindings environment) ->
      inspectBinding environment (Source name) >>= strictInspection
    Core.Name (root:members@(_:_)) | Map.member (Source [root]) (pendingBindings environment) ->
      inspectBinding environment (Source [root]) >>= inspectMembers environment members >>= strictInspection
    Core.Name name -> case envLookup (Source name) environment of
      Just values -> concatMapM (refineStored environment . resolve environment) values
      Nothing | root:_:_ <- name, envMember (Source [root]) environment -> qualifiedName environment name
      Nothing -> case name of
        ["Rec", operation] | elem operation ["return", "call", "bind", "or", "run", "runWith"] -> pure [Operation ("Rec." ++ operation) []]
        ["Text", operation] | elem operation ["characters", "fromCharacters"] -> pure [Operation ("Text." ++ operation) []]
        ["Data", "source"] -> pure [Operation "Data.source" []]
        ["XML", operation] | elem operation ["rename", "setAttribute", "deleteAttribute", "extract", "requireTag", "updateAttribute", "attributeValue"] -> pure [Operation ("XML." ++ operation) []]
        ["IO", operation] | operation `elem` operations -> pure [Operation operation []]
        _ -> qualifiedName environment name
    Core.Module name declarations -> inspectTail environment (Core.Module name declarations) >>= strictInspection
    Core.Import fresh target -> do
      if envMember ModuleScope environment then pure () else reject "import requires an enclosing module boundary"
      values <- evaluate environment target
      if fresh then reject "generative import requires nominal ownership support" else
        mapM importClosed values
    Core.Local identifier | Map.member (Generated identifier) (pendingBindings environment) ->
      inspectBinding environment (Generated identifier) >>= strictInspection
    Core.Local identifier -> maybe (reject "unbound elaborator reference") pure
      (envLookup (Generated identifier) environment)
    Core.Share identifier value body -> do
      values <- evaluate environment value
      evaluate (envInsert (Generated identifier) values environment) body
    Core.Guard (Core.Associate input output) condition | binds input ->
      pure [Rule input (Core.Guard output condition) environment]
    Core.Guard target condition -> do
      admitted <- evaluate environment condition
      scopes <- concatMapM (admit environment) admitted
      case scopes of
        [] -> pure []
        [scope] -> map (scopeResult scope) <$> evaluate scope target
        _ -> evaluate (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] environment) target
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


strictInspection :: Monad m => Inspection -> Evaluation m [Value]
strictInspection (CompleteInspection values) = pure values
strictInspection _ = reject "strict value-only API cannot execute pending work"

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
qualifiedName environment (root:members@(_:_)) = case envLookup (Source [root]) environment of
  Nothing -> reject ("unresolved name: " ++ List.intercalate "." (root:members))
  Just roots -> do
    retained <- concatMapM (refineStored environment) roots
    foldM (\values member -> fmap (List.nub . concat)
      (mapM (`apply` StringValue member) values)) retained members
qualifiedName _ name = reject ("unresolved name: " ++ List.intercalate "." name)

importClosed :: Monad m => Value -> Evaluation m Value
importClosed value@(Sealed _) = do
  cloned <- freshenWork (Evaluated value)
  case cloned of
    Evaluated result -> pure result
    _ -> reject "invalid module freshening result"
importClosed _ = reject "import requires a sealed module definition"

apply :: Monad m => Value -> Value -> Evaluation m [Value]
apply function argument = do
  tick
  scopes <- admit emptyEnvironment function >>= concatMapM (`admit` argument)
  fmap (List.nub . concat) $ mapM (\scope -> do
    outputs <- applyBare (resolve scope (bare function)) (resolve scope (bare argument))
    fmap concat (mapM (attach scope) outputs)) scopes

applyBare :: Monad m => Value -> Value -> Evaluation m [Value]
applyBare function argument =
  case function of
    Sealed interface -> apply interface argument
    Row key result -> do
      scopes <- unify emptyEnvironment key argument
      pure [scopeResult scope (resolve scope result) | scope <- scopes]
    Operation operation arguments -> construct operation (arguments ++ [argument])
    Rule inputPattern outputExpression environment -> do
      scopes <- match environment inputPattern argument
      allocating <- if length scopes > 1 then mayAllocate environment outputExpression else pure False
      if allocating then do
        let readsParameters = referencesToParameters (localNames inputPattern) outputExpression /= outputExpression
        if readsParameters then reject "allocation under distinct parameter matches requires structural occurrence sharing"
        else evaluate (envInsert Required [scopeResult scope (Cloud []) | scope <- scopes] environment) outputExpression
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
  let reservedAll = Set.union reserved (Set.fromList (workBinderNames (Evaluated value)))
      ids = List.nub (logicalIds value)
      candidates = ["free" ++ show n | n <- [(0::Int)..]]
      names = take (length ids) (filter (`Set.notMember` reservedAll) candidates)
  State.modify' (\state -> state { logicalNames = Map.fromList (zip ids names) })
  pure names

bindLogicalScope :: [String] -> Syntax.Expression -> Syntax.Expression
bindLogicalScope names body = foldr (\name result ->
  Syntax.Apply (Syntax.Associate (Syntax.Introduce name) result) Syntax.Free) body names

valueSource :: Monad m => Value -> Evaluation m Syntax.Expression
valueSource original = do
  value <- materialize original
  names <- logicalScope value
  prepareSourceSharing (Evaluated value)
  body <- sourceIn names value >>= wrapSourceThunks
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
      let pending = case output of
            Core.Name path -> Map.lookup (Source path) (pendingBindings captured)
            _ -> Nothing
      constant <- case (input,pending) of
        (Core.Introduce parameter,Just (BindingOccurrence origin _ target))
          | output /= Core.Name [parameter], null (envToList (contextEnvironment captured)) -> do
              thunk <- sourceThunk occupied origin (sourceWork occupied target)
              pure (case thunk of
                Just (Syntax.Apply reference (Syntax.Number 0)) -> Just reference
                _ -> Nothing)
        _ -> pure Nothing
      maybe (ruleSource (Set.toList reserved ++ occupied) captured Map.empty Map.empty input output) pure constant
  where
    memberSource (Row (StringValue name) result) = Syntax.Bind name <$> sourceIn occupied result
    memberSource (Solved bindings result) = memberWrapped (Solved bindings) result
    memberSource (Restricted conditions result) = memberWrapped (Restricted conditions) result
    memberSource _ = reject "module interface has a non-name export key"
    memberWrapped wrapper (Row (StringValue name) result) = Syntax.Bind name <$> sourceIn occupied (wrapper result)
    memberWrapped wrapper (Solved bindings result) = memberWrapped (wrapper . Solved bindings) result
    memberWrapped wrapper (Restricted conditions result) = memberWrapped (wrapper . Restricted conditions) result
    memberWrapped _ _ = reject "module interface has a non-name export key"

ruleSource :: Monad m => [String] -> Environment -> Map.Map String String -> Map.Map Int Syntax.Expression -> Core.Expression -> Core.Expression -> Evaluation m Syntax.Expression
ruleSource occupied captured enclosing shared input output = do
  thunks <- sourceThunkDefinitions <$> State.get
  let locals = List.nub (localNames input)
      candidates = ["q" ++ show n | n <- [(0::Int)..]]
      -- Reader thunks are enclosing binders. A formal parameter must not shadow
      -- one already emitted; thunks emitted later receive these locals through
      -- the occupied set below, making hygiene independent of traversal order.
      names = take (length locals) (filter (`notElem`
        (map fst thunks ++ occupied ++ workBinderNames (Deferred output captured))) candidates)
      renaming = Map.union (Map.fromList (zip locals names)) enclosing
      used = occupied ++ names
  Syntax.Associate <$> coreSource used captured renaming shared True input
    <*> futureSource used captured renaming shared output

-- | Source for code which has not executed. Future allocation remains syntax;
-- allocated symbols are values and still use ordinary nominal reconstruction.
-- Lexical result-set sharing is represented by binding a cloud once, then
-- precipitating the cached cloud at each reference.
futureSource :: Monad m => [String] -> Environment -> Map.Map String String
  -> Map.Map Int Syntax.Expression -> Core.Expression -> Evaluation m Syntax.Expression
futureSource occupied captured renaming shared expression = do
  tick
  let recur = futureSource occupied captured renaming shared
  case expression of
    Core.Name (root:rest) | Just renamed <- Map.lookup root renaming ->
      pure (Syntax.Name (renamed:rest))
    Core.New -> pure Syntax.New
    Core.Choice members -> Syntax.Choice <$> mapM recur members
    Core.Apply function argument -> Syntax.Apply <$> recur function <*> recur argument
    Core.Associate input output -> ruleSource occupied captured renaming shared input output
    Core.Guard target condition -> Syntax.Guard <$> recur target <*> recur condition
    Core.Not condition -> Syntax.Not <$> recur condition
    Core.Select operand -> Syntax.Select <$> recur operand
    Core.Share identifier computation body -> do
      source <- recur computation
      reserved <- reservedNames <$> State.get
      thunks <- sourceThunkDefinitions <$> State.get
      let binder = freshSourceName (map fst thunks ++ Set.toList reserved ++ occupied)
      target <- futureSource (binder:occupied) captured renaming
        (Map.insert identifier (Syntax.Select (Syntax.Name [binder])) shared) body
      pure (Syntax.Apply (Syntax.Associate (Syntax.Introduce binder) target) (Syntax.Choice [source]))
    Core.Module name declarations -> do
      -- These declarations have not executed. Resolve enclosing captures while
      -- respecting sequential local shadowing; allocation stays future syntax.
      (_, emitted) <- foldM (\(scope, results) declaration -> do
        (next, result) <- futureDeclaration scope declaration
        pure (next, results ++ [result])) (renaming, []) declarations
      pure (Syntax.Module name emitted)
    Core.Import fresh target -> Syntax.Import fresh <$> recur target
    _ -> coreSource occupied captured renaming shared False expression


  where
    futureDeclaration scope declaration = case declaration of
      Syntax.Bind name value -> do
        source <- futureSource (Map.elems scope ++ occupied) captured scope shared (Core.lower value)
        pure (Map.insert name name scope, Syntax.Bind name source)
      Syntax.Namespace name children -> do
        (_, emitted) <- foldM (\(local, results) child -> do
          (next, result) <- futureDeclaration local child
          pure (next, results ++ [result])) (scope, []) children
        pure (Map.insert name name scope, Syntax.Namespace name emitted)
      Syntax.Spread value -> do
        source <- futureSource occupied captured scope shared (Core.lower value)
        pure (scope, Syntax.Spread source)
      Syntax.AnnotatedDeclaration annotations target -> do
        (next, source) <- futureDeclaration scope target
        pure (next, Syntax.AnnotatedDeclaration annotations source)


-- | Render meta-level work as ordinary source inside an existing logical scope.
-- This is used for pending lexical captures, not a new kind of language value.
-- Every recursive call visits a strict child or an earlier lexical snapshot.
sourceWork :: Monad m => [String] -> Work -> Evaluation m Syntax.Expression
sourceWork occupied work = do
  tick
  let recur = sourceWork occupied
  case work of
    BindingOccurrence origin _ target -> do
      thunk <- sourceThunk occupied origin (recur target)
      case thunk of
        Just reference -> pure reference
        Nothing -> do
          references <- sourceOccurrences <$> State.get
          maybe (recur target) pure (Map.lookup origin references)
    Evaluated value -> sourceIn occupied value
    Application f x -> Syntax.Apply <$> recur f <*> recur x
    Alternatives xs -> Syntax.Select . Syntax.Choice <$> mapM recur xs
    ConstructCloud xs -> Syntax.Choice <$> mapM recur xs
    ConstructRow k v -> Syntax.Associate <$> recur k <*> recur v
    Precipitation x -> Syntax.Select <$> recur x
    Complement x -> Syntax.Not <$> recur x
    Guarded x c -> Syntax.Guard <$> recur x <*> recur c
    Scoped scope x -> do
      source <- recur x
      if null (logicalIds (scopeResult scope (Cloud []))) then pure source
        else Syntax.Guard source <$> sourceIn occupied (scopeResult scope (Cloud []))
    Deferred expression captured -> futureSource occupied captured Map.empty Map.empty expression
    ModuleExports name keys captured -> do
      before <- sourceOccurrences <$> State.get
      declarations <- mapM (\key -> do
        source <- recur (bindingWork captured (Source [key]))
        registerSourceOccurrence captured key
        pure (Syntax.Bind key source)) keys
      State.modify' (\state -> state { sourceOccurrences = before })
      pure (Syntax.Module name declarations)
    Shared bindings body captured -> do
      reserved <- reservedNames <$> State.get
      thunks <- sourceThunkDefinitions <$> State.get
      let names = sourceNames (map fst thunks ++ Set.toList reserved ++ occupied ++ workBinderNames work) (length bindings)
          shared = Map.fromList [(identifier,Syntax.Select (Syntax.Name [name]))
            | ((identifier,_),name) <- zip bindings names]
      sources <- mapM (sourceWork (names ++ occupied) . snd) bindings
      target <- futureSource (names ++ occupied) captured Map.empty shared body
      pure (foldr (\(name,source) result -> Syntax.Apply
        (Syntax.Associate (Syntax.Introduce name) result) (Syntax.Choice [source]))
        target (zip names sources))


registerSourceOccurrence :: Monad m => Environment -> String -> Evaluation m ()
registerSourceOccurrence captured key = case Map.lookup (Source [key]) (bindingOrigins captured) of
  Nothing -> pure ()
  Just origin -> State.modify' (\state -> state { sourceOccurrences =
    Map.insert origin (Syntax.Name [key]) (sourceOccurrences state) })

-- A finite occupied set can exclude only finitely many distinct candidates.
freshSourceName :: [String] -> String
freshSourceName occupied = choose 0
  where
    choose :: Integer -> String
    choose index = let candidate = "q" ++ show index
      in if candidate `elem` occupied then choose (index + 1) else candidate

sourceNames :: [String] -> Int -> [String]
sourceNames _ count | count <= 0 = []
sourceNames occupied count = let name = freshSourceName occupied
  in name : sourceNames (name:occupied) (count - 1)

-- | Select a known pending module export without demanding completion of the
-- entire interface. Unknown structure remains an ordinary saved application.
-- Each projection consumes one path component; descent through occurrence and
-- scope wrappers follows strict children of the finite saved-work graph.
sourceMemberWork :: Work -> String -> Work
sourceMemberWork work member = case work of
  BindingOccurrence _ _ target -> sourceMemberWork target member
  Scoped scope target -> Scoped scope (sourceMemberWork target member)
  ModuleExports _ keys captured
    | member `elem` keys -> bindingWork captured (Source [member])
    | otherwise -> Alternatives []
  _ -> Application work (Evaluated (StringValue member))

coreSource :: Monad m => [String] -> Environment -> Map.Map String String -> Map.Map Int Syntax.Expression -> Bool -> Core.Expression -> Evaluation m Syntax.Expression
coreSource occupied captured renaming shared patternContext expression = do
  tick
  let recur = coreSource occupied captured renaming shared patternContext
      capturedSource values = case values of
        [value] -> sourceIn occupied value
        _ -> Syntax.Select . Syntax.Choice <$> mapM (sourceIn occupied) values
  case expression of
    Core.Name [name] | Just renamed <- Map.lookup name renaming -> pure (Syntax.Name [renamed])
    Core.Name name | Just work <- Map.lookup (Source name) (pendingBindings captured) -> sourceWork occupied (resolveWork captured work)
    Core.Name (root:members@(_:_))
      | Map.member (Source [root]) (pendingBindings captured) ->
          sourceWork occupied (foldl sourceMemberWork
            (resolveWork captured (bindingWork captured (Source [root]))) members)
    Core.Name name -> case envLookup (Source name) captured of
      Just values -> capturedSource values
      Nothing -> qualifiedName captured name >>= capturedSource
    Core.Local identifier | Just work <- Map.lookup (Generated identifier) (pendingBindings captured) ->
      sourceWork occupied (resolveWork captured work)
    Core.Local identifier -> case Map.lookup identifier shared of
      Just source -> pure source
      Nothing -> maybe (reject "missing captured generated reference") capturedSource
        (envLookup (Generated identifier) captured)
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
      | envMember (Source [name]) environment -> reject ("parameter would shadow an existing name: " ++ name)
      | otherwise -> pure [envInsert (Source [name]) [value] environment]
    Core.Apply function inputPattern -> do
      relations <- evaluate environment function
      candidates <- fmap (List.nub . concat) (mapM (`preimages` value) relations)
      fmap concat (mapM (match environment inputPattern) candidates)
    Core.Share identifier computation body -> do
      values <- evaluate environment computation
      match (envInsert (Generated identifier) values environment) body value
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
      Core.Local identifier -> maybe False ((== 1) . length) (envLookup (Generated identifier) scope)
      Core.Number _ -> True
      Core.Text _ -> True
      Core.Choice _ -> True
      Core.Associate p r -> oneMember p && oneMember r
      _ -> False
    available node = case node of
      Core.Name name -> envMember (Source name) scope
      Core.Local identifier -> envMember (Generated identifier) scope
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
    Core.Name name -> case envLookup (Source name) captured of
      Just values -> and <$> mapM stableValue values
      Nothing -> pure (length name == 1)
    Core.Local identifier -> maybe (pure False) (fmap and . mapM stableValue)
      (envLookup (Generated identifier) captured)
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
  Core.Name name -> case envLookup (Source name) environment of
    Just [value] -> Just value
    _ -> Nothing
  Core.Local identifier -> case envLookup (Generated identifier) environment of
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
resolve scope value = case envLookupGE (LogicalBinding minBound) scope of
  Just (LogicalBinding _,_) -> visit value
  _ -> value
  where
    visit current = case current of
      Solved bindings x ->
        let remaining = [(i, visit v) | (i,v) <- bindings, visit (Logical i) /= visit v]
            result = visit x
        in if null remaining then result else Solved remaining result
      -- A resumed module may have completed an occurrence after this closure
      -- captured its pending binding. Carry the caller's immutable completion
      -- context into the closure, keyed by occurrence rather than source name.
      -- Keep snapshots raw: traversing them would reintroduce cache cycles.
      Rule p r captured -> Rule p r
        ((mapEnvironment visit (usedCapture p r captured))
          { completedBindings = Map.union (completedBindings scope) (completedBindings captured) })
      Sealed x -> Sealed (visit x)
      Operation n xs -> Operation n (map visit xs)
      Logical identifier -> case envLookup (LogicalBinding identifier) scope of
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
  Rule input output captured -> concatMap logicalIds (environmentValues (usedCapture input output captured))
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
        | otherwise = validate (envInsert (LogicalBinding identifier) [value] scope)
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


-- Completed occurrence caches are machinery, not semantic predicates. Preserve
-- them explicitly while admitting only the saved assignments/restrictions.
admitSaved :: Monad m => Environment -> Environment -> Evaluation m [Environment]
admitSaved current saved = admit current
  { completedBindings = Map.union (completedBindings current) (completedBindings saved) }
  (scopeResult saved (Cloud []))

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
        next = envInsert Conditions [Restricted (List.nub (existing ++ conditions)) (Cloud [])] scope
    validate next >>= concatMapM (`admit` result)
  _ -> validate scope

contextRestrictions :: Environment -> [(Value,Value)]
contextRestrictions scope = concatMap restrictionsOf (envFind [] Conditions scope)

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
  let assignments = [(identifier, resolve scope target) | (LogicalBinding identifier,[target]) <- envToList scope]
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
usedCapture input output = envFilter wanted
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
    let scope = envFromList [(LogicalBinding i,[v]) | (i,v) <- bindings]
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
    collect (Solved bindings result) = envUnion
      (envFromList [(LogicalBinding identifier,[target]) | (identifier,target) <- bindings]) (collect result)
    collect (Restricted conditions result) = envInsert Conditions [Restricted conditions (Cloud [])] (collect result)
    collect _ = emptyEnvironment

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
        | (LogicalBinding i,[v]) <- envToList context,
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
independent environment expression = all (null . logicalIds) (environmentValues (usedCapture (Core.Choice []) expression environment))

-- | Retain a requirement's direct support separately from ambient facts used
-- to derive its alternatives. Overlapping supports are not merged: doing so
-- would make an independent disjunct depend on the existence of its sibling.
retainRefinement :: [Int] -> [Value] -> Environment -> Environment
retainRefinement identifiers contexts = envInsert (Refinement (List.sort (List.nub identifiers))) contexts

expressionLogicalIds :: Environment -> Core.Expression -> [Int]
expressionLogicalIds environment expression = List.nub (dependencies expression)
  where
    dependencies node = case node of
      Core.Name name -> concatMap logicalIds (namedValues environment name)
      Core.Apply f x -> dependencies f ++ dependencies x
      Core.Associate p r -> dependencies p ++ dependencies r
      Core.Choice members -> concatMap dependencies members
      Core.Guard target condition -> dependencies target ++ dependencies condition
      Core.Not condition -> dependencies condition
      Core.Select operand -> dependencies operand
      _ -> concatMap logicalIds (environmentValues (usedCapture (Core.Choice []) node environment))
    namedValues scope name = case envLookup (Source name) scope of
      Just values -> values
      Nothing -> case Map.lookup (Source name) (pendingBindings scope) of
        Just work -> workValues work
        Nothing -> case name of
          root:members@(_:_) -> descend (bindingWork scope (Source [root])) members
          _ -> []
    descend (BindingOccurrence _ _ target) members = descend target members
    descend work [] = workValues work
    descend (ModuleExports _ _ captured) (key:rest) =
      if null rest then namedValues captured [key]
      else descend (bindingWork captured (Source [key])) rest
    descend (Evaluated value) members = selectValue value members
    descend (Alternatives works) members = concatMap (\work -> descend work members) works
    descend (ConstructCloud works) members = concatMap (\work -> descend work members) works
    descend (ConstructRow (Evaluated (StringValue key)) result) (member:rest)
      | key == member = descend result rest
      | otherwise = []
    descend work _ = workValues work
    selectValue value [] = [value]
    selectValue (Sealed interface) members = selectValue interface members
    selectValue (Solved bindings result) members =
      selectValue (resolve (envFromList [(LogicalBinding i,[v]) | (i,v) <- bindings]) result) members
    selectValue (Restricted _ result) members = selectValue result members
    selectValue (Cloud values) members = concatMap (\value -> selectValue value members) values
    selectValue (Row (StringValue key) result) (member:rest)
      | key == member = selectValue result rest
      | otherwise = []
    selectValue _ _ = []

-- | At an observation boundary, specialize conditional members jointly against
-- the surviving worlds. During construction these facts stay on individual
-- contributions, so later contradictions cannot erase independent members.
observeRefinements :: Monad m => Environment -> Value -> Evaluation m [Value]
observeRefinements environment value = do
  refineContexts emptyEnvironment (refinementEntries environment) value

refinementEntries :: Environment -> [([Int], [Value])]
refinementEntries environment = [(ids,contexts) | (Refinement ids,contexts) <- envToList environment]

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
      let updated = envUnion refinements captured
      specialized <- traverseEnvironment (concatMapM (refineStored updated)) (usedCapture input output captured)
      pure [Rule input output (envUnion refinements specialized)]
    Sealed interface -> map Sealed <$> refineStored environment interface
    _ -> do
      refineContexts environment (refinementEntries environment) value
  where
    refinements = envFilter (\key _ -> case key of Refinement _ -> True; _ -> False) environment

hasRefinements :: Environment -> Bool
hasRefinements environment = case envLookupGE (Refinement []) environment of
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
    Core.Name name -> case envLookup (Source name) environment of
      Just values -> or <$> mapM value values
      Nothing -> pure (length name > 1)
    Core.Local identifier -> or <$> mapM value (envFind [] (Generated identifier) environment)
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
  Core.Name name -> maybe (pure True) (fmap or . mapM callable) (envLookup (Source name) environment)
  Core.Local identifier -> maybe (pure True) (fmap or . mapM callable) (envLookup (Generated identifier) environment)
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
    normalized <- traverseEnvironment (concatMapM (normalizeContext scope)) (usedCapture input output captured)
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
        | (LogicalBinding identifier,[target]) <- envToList scope,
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

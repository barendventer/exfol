{-# LANGUAGE GADTs #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Bootstrap pure evaluator. Grammar algorithms live in Exfol source.
-- Symbolic recursion is data until an explicit fueled interpreter is requested.
module Exfol.Next.Evaluation (Value (..), prepareValue, bounded, apply, single, probeValues, reconstructValue, prepareValueWith, prepareBindingsWith, boundedWith, probeValuesWith, reconstructValueIn) where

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

data Key = LogicalBinding Int | Source [String] | Generated Int | ModuleScope deriving (Eq, Ord, Show)
type Environment = Map.Map Key [Value]
data Value where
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

-- Clouds denote sets; rule equality here only recognizes identical scoped syntax.
instance Eq Value where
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

data EvaluationState = EvaluationState { nextLogical :: Int, logicalNames :: Map.Map Int String, fuel :: Int, identities :: Set.Set UUID.UUID, symbolNames :: Map.Map UUID.UUID [String] }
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
  (State.evalStateT action (EvaluationState 0 Map.empty 20000000 Set.empty Map.empty)) source)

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
    Just values -> single values
  pure ([(name, values) | (Source name, values) <- Map.toList environment], mainValue)

-- | Evaluate a query in sequential source scope, without requiring @main@ or
-- running external effect handlers. The source and query share one finite budget.
probeValues :: Syntax.Program -> Syntax.Expression -> Either String [Value]
probeValues program expression = fmap snd (Identity.runIdentity
  (probeValuesWith Fresh.unavailable program expression))

probeValuesWith :: Monad m => Fresh.Source m -> Syntax.Program -> Syntax.Expression -> m (Either String ([([String], [Value])], [Value]))
probeValuesWith source program expression = boundedWith source $ do
  environment <- bindProgram program
  values <- evaluate environment (Core.lower expression) >>= fmap List.nub . mapM materialize
  pure ([(name, members) | (Source name, members) <- Map.toList environment], values)

-- | Reconstruction is relative to the extraction scope. Existing nominal names
-- are references, never UUID literals or fresh allocation replay.
reconstructValueIn :: [([String], [Value])] -> Value -> Either String Syntax.Expression
reconstructValueIn bindings value = bounded $ do
  State.modify' (\state -> state { symbolNames = Map.fromList
    (concat [concatMap (namedSymbols path) members | (path, members) <- bindings]) })
  valueSource value
  where
    namedSymbols path (Symbol identifier) = [(identifier, path)]
    namedSymbols path (Sealed interface) = namedSymbols path interface
    namedSymbols path (Cloud members) = concat
      [namedSymbols (path ++ [name]) member | Row (StringValue name) member <- members]
    namedSymbols _ _ = []

-- | Reconstruct closed data and scoped closures. Nominal values require the
-- extraction-scope variant; runtime constructors refuse rather than invent names.
reconstructValue :: Value -> Either String Syntax.Expression
reconstructValue = bounded . valueSource

-- Closed module interfaces retain captured environments in their rule values.
-- There are no exported logical variables in this supported fragment: imports
-- therefore have no mutable context to freshen. Unsupported free expressions
-- refuse before sealing; nominal allocation requires an injected source.
bindProgram :: Monad m => Syntax.Program -> Evaluation m Environment
bindProgram (Syntax.Program declarations) = fst <$> bindDeclarations Map.empty declarations

bindDeclarations :: Monad m => Environment -> [Syntax.Declaration] -> Evaluation m (Environment, [Value])
bindDeclarations initial declarations = foldM bind (initial, []) declarations
  where
    bind (environment, exports) declaration = do
      tick
      case declaration of
        Syntax.Bind name expression -> do
          values <- evaluate environment (Core.lower expression) >>= mapM materialize
          let previous = [result | Row (StringValue key) result <- exports, key == name]
              combined = List.nub (previous ++ values)
          pure (Map.insert (Source [name]) combined environment,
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
single values = case List.nub values of
  [value] -> pure value
  [] -> reject "I/O computation produced no request or result"
  _ -> reject "ambiguous I/O: multiple results require an explicit branch policy"

evaluate :: Monad m => Environment -> Core.Expression -> Evaluation m [Value]
evaluate environment expression = do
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
      Just values -> pure (map (resolve environment) values)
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
    Core.Guard target (Core.Not (Core.Apply function argument)) -> do
      relations <- evaluate environment function
      arguments <- evaluate environment argument
      forbidden <- fmap concat (mapM finiteDomain relations)
      if any (not . null . logicalIds) arguments then do
        outputs <- evaluate environment target
        pure [Restricted [(a,b) | a <- arguments, b <- forbidden] output | output <- outputs]
      else do
        admitted <- fmap concat (sequence [apply f a | f <- relations, a <- arguments])
        if null admitted then evaluate environment target else pure []
    Core.Guard target condition -> do
      admitted <- evaluate environment condition
      if null admitted then pure [] else do
        let restrictions = concatMap restrictionsOf admitted
        outputs <- evaluate environment target
        pure (map (restrict restrictions) outputs)
    Core.Not condition -> do
      admitted <- evaluate environment condition
      if any (not . null . restrictionsOf) admitted then reject "negation of constrained existence remains unresolved"
        else pure (if null admitted then [Cloud []] else [])
    Core.Choice expressions -> do
      members <- List.nub . concat <$> mapM (evaluate environment) expressions
      if any (not . null . restrictionsOf) members
        then reject "cloud construction over distinct constrained alternatives requires joint-context solving"
        else (:[]) <$> materialize (Cloud members)
    Core.Select operand -> do
      values <- evaluate environment operand
      fmap (List.nub . concat) $ mapM precipitate values
    Core.Associate inputPattern outputExpression
      | binds inputPattern -> pure [Rule inputPattern outputExpression environment]
      | otherwise -> do
          keys <- evaluate environment inputPattern >>= mapM materialize
          results <- evaluate environment outputExpression >>= mapM materialize
          pure [restrict (restrictionsOf key ++ restrictionsOf result) (Row (bare key) (bare result)) | key <- keys, result <- results]
    Core.Apply function argument -> do
      functions <- evaluate environment function
      arguments <- evaluate environment argument
      fmap (List.nub . concat) $ sequence [apply f a | f <- functions, a <- arguments]
    _ -> reject "unresolved expression: the I/O prototype is not the general family evaluator"
  where
    operations :: [String]
    operations = ["done", "readLine", "readText", "readFile", "write", "writeLine", "writeError", "writeFile", "appendFile", "transaction", "fail"]
    precipitate :: Monad m => Value -> Evaluation m [Value]
    precipitate (Cloud members) = pure members
    precipitate _ = reject "precipitation requires a cloud"

-- Qualification traverses ordinary interface associations. The sealed wrapper
-- records import eligibility; it does not alter relational application behavior.
qualifiedName :: Monad m => Environment -> [String] -> Evaluation m [Value]
qualifiedName environment (root:members@(_:_)) = case Map.lookup (Source [root]) environment of
  Nothing -> reject ("unresolved name: " ++ List.intercalate "." (root:members))
  Just roots -> foldM (\values member -> fmap (List.nub . concat)
    (mapM (`apply` StringValue member) values)) roots members
qualifiedName _ name = reject ("unresolved name: " ++ List.intercalate "." name)

importClosed :: Monad m => Value -> Evaluation m Value
importClosed value@(Sealed _) = pure value
importClosed _ = reject "import requires a sealed module definition"

apply :: Monad m => Value -> Value -> Evaluation m [Value]
apply function argument = do
  tick
  case (function, argument) of
    (Restricted conditions f, a) -> map (restrict conditions) <$> apply f a
    (f, Restricted conditions a) -> map (restrict conditions) <$> apply f a
    _ -> applyBare function argument

applyBare :: Monad m => Value -> Value -> Evaluation m [Value]
applyBare function argument =
  case function of
    Sealed interface -> apply interface argument
    Row key result -> do
      scopes <- unify Map.empty key argument
      pure [resolve scope result | scope <- scopes]
    Operation operation arguments -> construct operation (arguments ++ [argument])
    Rule inputPattern outputExpression environment -> do
      scopes <- match environment inputPattern argument
      fmap (List.nub . concat) (mapM (\scope -> evaluate scope outputExpression >>= mapM materialize) scopes)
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

valueSource :: Monad m => Value -> Evaluation m Syntax.Expression
valueSource original = do
  value <- materialize original
  let ids = List.nub (logicalIds value)
      names = ["free" ++ show n | n <- [(0::Int)..length ids - 1]]
  State.modify' (\state -> state { logicalNames = Map.fromList (zip ids names) })
  body <- sourceIn names value
  pure (foldr (\name result -> Syntax.Apply (Syntax.Associate (Syntax.Introduce name) result) Syntax.Free) body names)

-- Reconstruction substitutes immutable captures and alpha-renames every local
-- binder away from its enclosing scope. It never resolves a capture using the
-- inspection caller's environment. Generated sharing is expanded only in this
-- pure fragment; unknown/runtime constructors remain explicit refusals.
sourceIn :: Monad m => [String] -> Value -> Evaluation m Syntax.Expression
sourceIn occupied value = do
  tick
  case value of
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
    Rule input output captured -> ruleSource occupied captured Map.empty Map.empty input output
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
        pure (if null admitted then [] else [scope])) scopes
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
matchMembers scope [] [] = pure [scope]
matchMembers _ [] _ = pure []
matchMembers _ _ [] = pure []
matchMembers scope (patternExpression:patterns) members = do
  tick
  if length patterns + 1 /= length members then pure [] else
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
-- LogicalBinding is the first Key constructor, so its keys precede every
-- source/generated key in the map ordering. Without substitutions all values
-- are already resolved; preserve large immutable parser streams by reference.
resolve :: Environment -> Value -> Value
resolve scope value = case Map.lookupMin scope of
  Just (LogicalBinding _, _) -> visit value
  _ -> value
  where
    visit current = case current of
      Logical identifier -> case Map.lookup (LogicalBinding identifier) scope of
        Just (resolved:_) -> visit resolved
        _ -> current
      Row a b -> Row (visit a) (visit b)
      Cloud xs -> Cloud (map visit xs)
      Restricted cs x -> Restricted [(visit a, visit b) | (a,b) <- cs] (visit x)
      _ -> current

logicalIds :: Value -> [Int]
logicalIds value = case value of
  Logical identifier -> [identifier]
  Row a b -> logicalIds a ++ logicalIds b
  Cloud xs -> concatMap logicalIds xs
  Restricted cs x -> logicalIds x ++ concat [logicalIds a ++ logicalIds b | (a,b) <- cs]
  Rule _ _ captured -> concatMap (concatMap logicalIds) (Map.elems captured)
  Operation _ xs -> concatMap logicalIds xs
  Sealed x -> logicalIds x
  _ -> []

unify :: Monad m => Environment -> Value -> Value -> Evaluation m [Environment]
unify scope left right = do
  let a = resolve scope left
      b = resolve scope right
      bind identifier value
        | value == Logical identifier = pure [scope]
        | identifier `elem` logicalIds value = pure []
        | otherwise = pure [Map.insert (LogicalBinding identifier) [value] scope]
  case (a,b) of
    (Logical identifier, value) -> tick >> bind identifier value
    (value, Logical identifier) -> tick >> bind identifier value
    (Row k v, Row l w) -> do
      scopes <- unify scope k l
      fmap concat (mapM (\next -> unify next v w) scopes)
    _ | not (null (logicalIds a ++ logicalIds b)) -> reject "symbolic structural unification remains unresolved"
      | otherwise -> do
          equal <- literalEqual a b
          pure (if equal then [scope] else [])

restrictionsOf :: Value -> [(Value, Value)]
restrictionsOf (Restricted cs x) = cs ++ restrictionsOf x
restrictionsOf _ = []

bare :: Value -> Value
bare (Restricted _ x) = bare x
bare x = x

restrict :: [(Value, Value)] -> Value -> Value
restrict [] x = x
restrict cs (Restricted ds x) = Restricted (List.nub (cs ++ ds)) x
restrict cs x = Restricted (List.nub cs) x

finiteDomain :: Monad m => Value -> Evaluation m [Value]
finiteDomain value = case value of
  Row key _ | null (logicalIds key) -> pure [key]
  Cloud xs -> concat <$> mapM finiteDomain xs
  Sealed x -> finiteDomain x
  StringValue _ -> pure []
  IntegerValue _ -> pure []
  Symbol _ -> pure []
  _ -> reject "negative symbolic lookup requires a finite closed domain"

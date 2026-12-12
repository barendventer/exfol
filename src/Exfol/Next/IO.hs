{-# LANGUAGE GADTs #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Small effect-description interpreter, not the general family solver.
-- Preparation is pure and fuel bounded. Only 'runPlan' invokes the supplied
-- handler. The same requests can drive native I/O or an in-memory terminal.
module Exfol.Next.IO
  ( Plan, prepare, prepareRegisteredWith, standardIORegistry, renderPlan, unexecutedAnnotations, runPlan
  , Request (..), Response (..), Destination (..), WriteMode (..)
  , World (..), emptyWorld, simulate, commitWrites
  ) where

import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import Exfol.Next.Evaluation (Value (..))
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Next.Evaluation as Core
import qualified Exfol.Next.Syntax as Syntax

-- | Standard streams inherit the shell's redirection: stdout can be a console,
-- pipe or file. Named files use explicit requests.
data WriteMode = Replace | Append deriving (Eq, Show)
data Destination = StandardOutput | StandardError | File FilePath WriteMode
  deriving (Eq, Show)
data Request = ReadLine | ReadText | ReadFile FilePath | Write Destination String | Commit [Request]
  deriving (Eq, Show)
data Response = Line (Maybe String) | Text String | Written deriving (Eq, Show)

-- | Keep source, not host closures, as the reusable representation. A plan has
-- not executed any request. This prototype exposes no running checkpoint format.
data Registry = LegacyRegistry | NominalRegistry [(Value, String)]
data Plan = Plan Syntax.Program Value Registry

renderPlan :: Plan -> String
renderPlan (Plan source _ _) = Syntax.renderProgram source

-- | Report unavailable annotation handlers without certifying any check.
-- Quoted annotations are data, so this code traversal does not report them.
unexecutedAnnotations :: Plan -> [String]
unexecutedAnnotations (Plan (Syntax.Program declarations) _ _) = map describe (concatMap inDeclaration declarations)
  where
    describe :: Syntax.Annotation -> String
    describe (Syntax.Annotation name _) = "@" ++ List.intercalate "." name
    inDeclaration :: Syntax.Declaration -> [Syntax.Annotation]
    inDeclaration declaration = case declaration of
      Syntax.Bind _ expression -> inExpression expression
      Syntax.Namespace _ members -> concatMap inDeclaration members
      Syntax.Spread expression -> inExpression expression
      Syntax.AnnotatedDeclaration metadata target -> metadata ++ inDeclaration target
    inExpression :: Syntax.Expression -> [Syntax.Annotation]
    inExpression expression = case expression of
      Syntax.Annotated metadata target -> metadata ++ inExpression target
      Syntax.Choice members -> concatMap inExpression members
      Syntax.Collect headExpression conditions -> inExpression headExpression ++ concatMap inExpression conditions
      Syntax.Array members -> concatMap inExpression members
      Syntax.Complete members -> concatMap inExpression members
      Syntax.Apply f a -> inExpression f ++ inExpression a
      Syntax.Associate p r -> inExpression p ++ inExpression r
      Syntax.Guard v c -> inExpression v ++ inExpression c
      Syntax.Not operand -> inExpression operand
      Syntax.Select operand -> inExpression operand
      Syntax.Import _ operand -> inExpression operand
      Syntax.Module _ members -> concatMap inDeclaration members
      Syntax.Let members body -> concatMap inDeclaration members ++ inExpression body
      Syntax.Quote _ -> []
      Syntax.Embed operand -> inExpression operand
      Syntax.Splice operand -> inExpression operand
      Syntax.Name _ -> []
      Syntax.Introduce _ -> []
      Syntax.Number _ -> []
      Syntax.Text _ -> []
      Syntax.New -> []
      Syntax.Free -> []

-- | Pure preparation never invokes an effect handler.
prepare :: Syntax.Program -> Either String Plan
prepare source = (\value -> Plan source value LegacyRegistry) <$> Core.prepareValue source

-- | Explicitly select runtime handlers for nominal tags exported by the
-- evaluated program. Paths are lookup instructions for driver configuration;
-- dispatch uses the resulting symbol identities, never these spellings.
prepareRegisteredWith :: Monad m => Fresh.Source m -> [([String], String)] -> Syntax.Program -> m (Either String Plan)
prepareRegisteredWith allocator requested source = do
  prepared <- Core.prepareBindingsWith allocator source
  pure $ do
    (bindings, start) <- prepared
    registry <- mapM (resolve bindings) requested
    if length (List.nub (map fst registry)) /= length registry
      then Left "one nominal tag cannot register multiple runtime operations"
      else Right (Plan source start (NominalRegistry registry))
  where
    resolve bindings (path, operation)
      | operation `notElem` handlerOperations = Left "unknown runtime handler operation"
      | otherwise = do
          values <- case path of
            [] -> Left "empty registry binding path"
            root:members -> do
              initial <- maybe (Left "missing registry root binding") Right (lookup [root] bindings)
              foldMValues initial members
          case values of
            [symbol@Symbol {}] -> Right (symbol, operation)
            _ -> Left "runtime registration requires one nominal symbol"
    foldMValues values [] = Right values
    foldMValues values (member:members) = do
      following <- Core.bounded (fmap concat (mapM (`Core.apply` StringValue member) values))
      foldMValues following members

handlerOperations :: [String]
handlerOperations = ["done", "fail", "readLine", "readText", "readFile", "write", "writeLine", "writeError", "writeFile", "appendFile", "transaction"]

-- | Canonical driver configuration, explicitly chosen by the caller. Libraries
-- may use aliases; lookup obtains exactly the tags allocated by their module.
standardIORegistry :: [([String], String)]
standardIORegistry = [(["Standard", "IO", operation ++ "Tag"], operation) | operation <- handlerOperations]

-- A nominal request is an ordinary indexed relation (tag, arguments...). Decode
-- only a determined single-valued shape. A similarly spelled string is not a tag.
decode :: Registry -> Value -> Either String Value
decode LegacyRegistry operation@Operation {} = Right operation -- explicitly selected legacy protocol
decode (NominalRegistry _) Operation {} = Left "legacy named operations are not registered nominal requests"
decode (NominalRegistry registry) (Cloud rows) = do
  fields <- mapM row rows
  let keys = map fst fields
      expected = [0 .. toInteger (length fields) - 1]
  if List.sort keys /= expected then Left "runtime request requires unique consecutive indices" else do
    ordered <- mapM (\index -> maybe (Left "missing request field") Right (lookup index fields)) expected
    case ordered of
      tag:arguments -> case lookup tag registry of
        Just operation -> Right (Operation operation arguments)
        Nothing -> Left "unregistered nominal runtime request tag"
      [] -> Left "empty relation is not a runtime request"
  where
    row (Row (IntegerValue index) result) = Right (index, result)
    row _ = Left "runtime request must be an indexed relation"
decode _ _ = Left "expected a symbolic runtime request"


-- | Drive one request at a time. A continuation can branch purely, but must
-- yield one determined next program before another external interaction.
-- Handler failures stop execution; earlier writes are not rolled back. An
-- unrestricted host driver may block on input. Mandatory preparation terminates.
runPlan :: Monad m => (Request -> m (Either String Response)) -> Plan -> m (Either String ())
runPlan handler (Plan _ start registry) = go start
  where
    go current = case decode registry current of
      Left problem -> pure (Left problem)
      Right normalized -> dispatch normalized
    dispatch (Operation "transaction" [Cloud branches, following]) = do
      (result, _) <- State.runStateT (choose registry handler branches emptyTentative pureSuccess) (10000, Map.empty)
      case result of
        Left problem -> pure (Left (problemText problem))
        Right tentative -> do
          committed <- handler (Commit (committedWrites tentative))
          case committed of
            Right Written -> go following
            Right _ -> pure (Left "I/O handler returned an incompatible commit response")
            Left problem -> pure (Left problem)
    dispatch (Operation "fail" []) = pure (Left "transaction branch failed")
    dispatch current = case next current of
      Left problem -> pure (Left problem)
      Right Nothing -> pure (Right ())
      Right (Just (request, continuation, receivesResponse)) -> do
        response <- handler request
        case response of
          Left problem -> pure (Left problem)
          Right answer -> case continue request answer continuation receivesResponse of
            Left problem -> pure (Left problem)
            Right following -> go following

-- | Immutable overlays are savepoints. Cached snapshot reads survive failed
-- branches; tentative writes do not. CPS retains nested alternatives when
-- later work in the enclosing transaction fails.
data Tentative = Tentative
  { overlay :: Map.Map FilePath String
  , journal :: [Request]
  }
emptyTentative :: Tentative
emptyTentative = Tentative Map.empty []

-- File writes commit their final overlay, never recompute appends against a
-- possibly changed live file. The journal retains only ordered console output.
committedWrites :: Tentative -> [Request]
committedWrites tentative =
  [Write (File path Replace) text | (path, text) <- Map.toList (overlay tentative)]
  ++ journal tentative

data Problem = Failed String | Refused String
problemText :: Problem -> String
problemText (Failed text) = text
problemText (Refused text) = text

type Search m = State.StateT (Int, Map.Map FilePath (Either String Response)) m
type Success m = Tentative -> Search m (Either Problem Tentative)

pureSuccess :: Monad m => Success m
pureSuccess = pure . Right

choose :: Monad m => Registry -> (Request -> m (Either String Response)) -> [Value] -> Tentative -> Success m -> Search m (Either Problem Tentative)
choose _ _ [] _ _ = pure (Left (Failed "all transaction alternatives failed"))
choose registry handler (branch:rest) saved success = do
  result <- explore registry handler branch saved success
  case result of
    Left (Failed _) -> choose registry handler rest saved success
    _ -> pure result

explore :: Monad m => Registry -> (Request -> m (Either String Response)) -> Value -> Tentative -> Success m -> Search m (Either Problem Tentative)
explore registry handler originalRequest tentative success = case decode registry originalRequest of
  Left problem -> pure (Left (Refused problem))
  Right current -> exploreDecoded current
  where
    exploreDecoded current = do
      (remaining, cache) <- State.get
      if remaining <= 0 then pure (Left (Refused "transaction search budget exhausted")) else do
        State.put (remaining - 1, cache)
        case current of
          Operation "done" [] -> success tentative
          Operation "fail" [] -> pure (Left (Failed "transaction branch failed"))
          Operation "transaction" [Cloud branches, following] ->
            choose registry handler branches tentative (\updated -> explore registry handler following updated success)
          _ -> case next current of
            Left problem -> pure (Left (Refused problem))
            Right Nothing -> success tentative
            Right (Just (request, continuation, receivesResponse)) -> case request of
              ReadLine -> pure (Left (Refused "live terminal reads are not rollbackable; read before the transaction"))
              ReadText -> pure (Left (Refused "live stream reads are not rollbackable; read before the transaction"))
              ReadFile path -> do
                response <- snapshot handler tentative path
                resume response request continuation receivesResponse tentative
              Write destination text -> case destination of
                File path Append -> do
                  original <- snapshot handler tentative path
                  case original of
                    Right (Text prior) -> record destination text (Map.insert path (prior ++ text) (overlay tentative)) continuation
                    Right _ -> pure (Left (Refused "incompatible snapshot response"))
                    Left problem -> pure (Left (Refused problem))
                File path Replace -> record destination text (Map.insert path text (overlay tentative)) continuation
                _ -> record destination text (overlay tentative) continuation
              Commit _ -> pure (Left (Refused "unexpected nested commit request"))
    
    record destination text updated following =
      let pending = case destination of
            File _ _ -> journal tentative
            _ -> journal tentative ++ [Write destination text]
      in explore registry handler following (Tentative updated pending) success
    resume response request continuation receivesResponse updated = case response of
      Left problem -> pure (Left (Refused problem))
      Right answer -> case continueValues request answer continuation receivesResponse of
        Left problem -> pure (Left (Refused problem))
        Right alternatives -> choose registry handler alternatives updated success

snapshot :: Monad m => (Request -> m (Either String Response)) -> Tentative -> FilePath -> Search m (Either String Response)
snapshot handler tentative path = case Map.lookup path (overlay tentative) of
  Just text -> pure (Right (Text text))
  Nothing -> do
    (_, cache) <- State.get
    case Map.lookup path cache of
      Just response -> pure response
      Nothing -> do
        response <- Trans.lift (handler (ReadFile path))
        State.modify' (\(fuel, saved) -> (fuel, Map.insert path response saved))
        pure response

-- | Validate the whole batch before changing the external world.
commitWrites :: [Request] -> Either String [(Destination, String)]
commitWrites requestsToCommit = do
  writes <- mapM onlyWrite requestsToCommit
  let paths = List.nub [path | (File path _, _) <- writes]
  if length paths <= 1 then Right writes else Left "transaction commit supports at most one file"
  where
    onlyWrite (Write destination text) = Right (destination, text)
    onlyWrite _ = Left "commit batch contains a non-write request"

next :: Value -> Either String (Maybe (Request, Value, Bool))
next value = case value of
  Operation "done" [] -> Right Nothing
  Operation "readLine" [continuation] -> request ReadLine continuation True
  Operation "readText" [continuation] -> request ReadText continuation True
  Operation "readFile" [StringValue path, continuation] -> request (ReadFile path) continuation True
  Operation "write" [StringValue text, following] -> request (Write StandardOutput text) following False
  Operation "writeLine" [StringValue text, following] -> request (Write StandardOutput (text ++ "\n")) following False
  Operation "writeError" [StringValue text, following] -> request (Write StandardError text) following False
  Operation "writeFile" [StringValue path, StringValue text, following] -> request (Write (File path Replace) text) following False
  Operation "appendFile" [StringValue path, StringValue text, following] -> request (Write (File path Append) text) following False
  _ -> Left "expected one complete IO request (check operation, argument count and text arguments)"
  where
    request operation continuation receivesResponse = Right (Just (operation, continuation, receivesResponse))

continue :: Request -> Response -> Value -> Bool -> Either String Value
continue request response continuation receivesResponse = continueValues request response continuation receivesResponse >>= Core.bounded . Core.single

continueValues :: Request -> Response -> Value -> Bool -> Either String [Value]
continueValues request response continuation receivesResponse = do
  argument <- case (request, response) of
    (ReadLine, Line line) -> Right (Cloud (maybe [] (pure . StringValue) line))
    (ReadText, Text text) -> Right (StringValue text)
    (ReadFile _, Text text) -> Right (StringValue text)
    (Write _ _, Written) -> Right (Cloud [])
    _ -> Left "I/O handler returned an incompatible response"
  if receivesResponse then Core.bounded (Core.apply continuation argument)
    else Right [continuation]

-- | In-memory world for deterministic tests and browser terminal adapters. Input
-- is a text stream, so readLine and readText consume the same source. This pure
-- handler does not claim transactional guarantees for native files or streams.
data World = World
  { input :: String
  , output :: String
  , errors :: String
  , files :: Map.Map FilePath String
  , requests :: [Request]
  } deriving (Eq, Show)

emptyWorld :: World
emptyWorld = World "" "" "" Map.empty []

simulate :: World -> Plan -> Either String World
simulate initial plan = do
  (result, final) <- State.runStateT (runPlan handle plan) initial
  result >> pure final
  where
    handle :: Request -> State.StateT World (Either String) (Either String Response)
    handle request = do
      world <- State.get
      State.put world { requests = requests world ++ [request] }
      case request of
        ReadLine -> do
          let (line, rest) = break (== '\n') (input world)
              remaining = case rest of [] -> []; _:tailText -> tailText
          State.modify' (\state -> state { input = remaining })
          pure (Right (Line (if null (input world) then Nothing else Just line)))
        ReadText -> State.modify' (\state -> state { input = "" }) >> pure (Right (Text (input world)))
        ReadFile path -> pure $ maybe (Left ("file not found: " ++ path)) (Right . Text) (Map.lookup path (files world))
        Commit batch -> case commitWrites batch of
          Left problem -> pure (Left problem)
          Right writes -> do
            mapM_ (\(destination, text) -> handle (Write destination text)) writes
            pure (Right Written)
        Write destination text -> do
          State.modify' $ \state -> case destination of
            StandardOutput -> state { output = output state ++ text }
            StandardError -> state { errors = errors state ++ text }
            File path Replace -> state { files = Map.insert path text (files state) }
            File path Append -> state { files = Map.insertWith (flip (++)) path text (files state) }
          pure (Right Written)

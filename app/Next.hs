-- | Family frontend command. Deliberately no evaluator fallback: using the
-- prototype on these trees would change choice, product and binding semantics.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.CodeActions as CodeActions
import qualified Exfol.Next.Profile as Profile
import qualified Exfol.Next.Feedback as Feedback
import qualified Data.List as List
import qualified Data.Char as Char
import qualified Numeric
import qualified GHC.Clock as Clock
import qualified Exfol.Fresh as Fresh
import qualified Paths_exfol as Paths
import qualified Exfol.Next.XMLCommand as XMLCommand
import qualified Exfol.Next.IO as Effects
import qualified Exfol.Next.NativeIO as Native
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as Syntax
import qualified System.Environment as Environment
import qualified System.Exit as Exit
import qualified System.IO as IO
import qualified Text.Read as Read

main :: IO ()
main = do
  arguments <- Environment.getArgs
  case arguments of
    ["expression-range", path, startText, endText] ->
      case (Read.readMaybe startText, Read.readMaybe endText) of
        (Just start, Just end) -> runExpressionRange path start end
        _ -> emitExpressionRange Nothing (Just "Offsets must be integers.")
    "code-actions":"--selection-start":startText:"--selection-end":endText:rest ->
      case (Read.readMaybe startText, Read.readMaybe endText, inspectionArguments Probe.defaultOptions rest) of
        (Just start, Just end, Right (options,path,expression)) -> runCodeActions options path expression start end
        _ -> putStrLn (CodeActions.renderJSON (CodeActions.unavailable "Invalid selection offsets or code-action arguments.")) >> Exit.exitFailure
    "code-actions":_ -> putStrLn (CodeActions.renderJSON
      (CodeActions.unavailable "Exact source selection offsets are required (--selection-start START --selection-end END)."))
    "probe":rest -> case inspectionArguments Probe.defaultOptions rest of
      Right (options,path,expression) -> runProbe options path expression
      Left message -> do
        putStrLn (Probe.renderReportJSON (inputErrorReport message))
        Exit.exitFailure
    "profile":rest -> case inspectionArguments Probe.defaultOptions rest of
      Right (options,path,expression) -> runProfile options path expression
      Left message -> emitProfile 0 (inputErrorReport message) Profile.emptyProfile
    ["parse", path] -> do
      source <- readFile path
      case Parser.parseProgram path source of
        Left problem -> IO.hPutStrLn IO.stderr (show problem) >> Exit.exitFailure
        Right program -> putStr (Syntax.renderProgram program)
    ["run", "--standard-io", path] -> do
      libraryPath <- Paths.getDataFileName "library/next/io.exfol"
      libraryText <- readFile libraryPath
      source <- readFile path
      case (Parser.parseProgram libraryPath libraryText, Parser.parseProgram path source) of
        (Left problem, _) -> failWith (show problem)
        (_, Left problem) -> failWith (show problem)
        (Right (Syntax.Program vocabulary), Right (Syntax.Program declarations)) -> do
          prepared <- Effects.prepareRegisteredWith Fresh.randomUUID Effects.standardIORegistry
            (Syntax.Program (vocabulary ++ declarations))
          case prepared of
            Left problem -> failWith problem
            Right plan -> do
              mapM_ (\annotation -> IO.hPutStrLn IO.stderr ("warning: " ++ annotation ++ " unexecuted (no I/O-driver annotation handler)")) (Effects.unexecutedAnnotations plan)
              Native.runNative plan >>= either failWith pure
    ["run", path] -> do
      source <- readFile path
      case Parser.parseProgram path source of
        Left problem -> failWith (show problem)
        Right program -> case Effects.prepare program of
          Left problem -> failWith problem
          Right plan -> do
            mapM_ (\annotation -> IO.hPutStrLn IO.stderr ("warning: " ++ annotation ++ " unexecuted (no I/O-driver annotation handler)")) (Effects.unexecutedAnnotations plan)
            Native.runNative plan >>= either failWith pure
    "xml":options -> case XMLCommand.compileCommand options >>= Effects.prepare of
      Left problem -> failWith problem
      Right plan -> Native.runNative plan >>= either failWith pure
    _ -> failWith "Usage: exfol-next expression-range FILE START END; exfol-next code-actions --selection-start START --selection-end END [--limit N] FILE EXPRESSION; exfol-next (parse|run) FILE; exfol-next run --standard-io FILE; exfol-next (probe|profile) [--trace-refutations] [--limit N] FILE EXPRESSION; exfol-next xml (ed|sel) ..."

failWith :: String -> IO a
failWith problem = IO.hPutStrLn IO.stderr problem >> Exit.exitFailure

-- | Diagnostic tracing is an explicit host observation policy, not an Exfol
-- evaluator operation. Parse flags only before the positional source and query.
inspectionArguments :: Probe.Options -> [String] -> Either String (Probe.Options,FilePath,String)
inspectionArguments options arguments = case arguments of
  "--trace-refutations":rest -> inspectionArguments (options { Probe.traceRefutations = True }) rest
  "--limit":count:rest -> case Read.readMaybe count of
    Just limit | limit >= 0 && limit <= 2000000000 ->
      inspectionArguments (options { Probe.reductionLimit = limit }) rest
    _ -> Left "reduction limit must be an integer from 0 to 2000000000"
  [path,expression] -> Right (options,path,expression)
  _ -> Left "Usage: exfol-next (probe|profile) [--trace-refutations] [--limit N] FILE EXPRESSION"

inputErrorReport :: String -> Probe.Report
inputErrorReport message = Probe.Report (Probe.InputError message) [] False
  (Just Probe.InvalidInput) Probe.defaultOptions Nothing

runProbe :: Probe.Options -> FilePath -> String -> IO ()
runProbe options path expression = do
  input <- Exception.try (readFile path >>= \source -> length source `seq` pure source) :: IO (Either Exception.IOException String)
  -- A probe constructs nominal data but never runs program I/O requests.
  -- Supply the same production identity capability as the native driver;
  -- the allocator-free library API deliberately refuses `new`.
  report <- case input of
    Left problem -> pure (Probe.Report (Probe.InputError (show problem)) [] False (Just Probe.InvalidInput) options Nothing)
    Right source -> Probe.probeReportWith Fresh.randomUUID options path source expression
  putStrLn (Probe.renderReportJSON report)
  case Probe.reportResult report of
    Probe.InputError {} -> Exit.exitFailure
    Probe.ParseError {} -> Exit.exitFailure
    Probe.Refused {} -> Exit.exitFailure
    _ -> pure ()

-- | Profile the shared pure probe once. Timing includes parsing and forcing the
-- rendered semantic/profile payload, but excludes file reading and stdout I/O.
-- Counter attribution comes from the evaluator; this clock cannot prove cost
-- or termination and is deliberately outside the semantic report.
runProfile :: Probe.Options -> FilePath -> String -> IO ()
runProfile options path expression = do
  input <- Exception.try (readFile path >>= \source -> length source `seq` pure source)
    :: IO (Either Exception.IOException String)
  started <- Clock.getMonotonicTimeNSec
  (report, profile) <- case input of
    Left problem -> pure (Probe.Report (Probe.InputError (show problem)) [] False
      (Just Probe.InvalidInput) options Nothing, Profile.emptyProfile)
    Right source -> Probe.probeReportProfiledWith Fresh.randomUUID options path source expression
  let payload = profilePayload report profile
  _ <- Exception.evaluate (List.foldl' (\() character -> character `seq` ()) () payload)
  finished <- Clock.getMonotonicTimeNSec
  emitProfilePayload (toInteger finished - toInteger started) report payload

profilePayload :: Probe.Report -> Profile.Profile -> String
profilePayload report profile =
  "\"result\":" ++ Probe.renderReportJSON report ++ ",\"profile\":" ++ Profile.renderJSON profile

emitProfile :: Integer -> Probe.Report -> Profile.Profile -> IO ()
emitProfile elapsed report profile = emitProfilePayload elapsed report (profilePayload report profile)

emitProfilePayload :: Integer -> Probe.Report -> String -> IO ()
emitProfilePayload elapsed report payload = do
  putStrLn ("{\"protocol\":\"exfol.profile\",\"version\":1," ++ payload
    ++ ",\"limits\":{\"evaluationReductions\":" ++ show (Probe.reductionLimit (Probe.reportOptions report))
    ++ ",\"reconstructionReductionsPerAction\":" ++ show (Feedback.reductionLimit Feedback.defaultInspectionOptions)
    ++ "},\"host\":{\"probeAndRenderNanoseconds\":" ++ show elapsed ++ "}}")
  case Probe.reportResult report of
    Probe.InputError {} -> Exit.exitFailure
    Probe.ParseError {} -> Exit.exitFailure
    Probe.Refused {} -> Exit.exitFailure
    _ -> pure ()

-- | Selection actions construct nominal data in the source context, as probes
-- do, but never execute described external I/O.
runCodeActions :: Probe.Options -> FilePath -> String -> Int -> Int -> IO ()
runCodeActions options path expression start end = do
  input <- Exception.try (readFile path >>= \source -> length source `seq` pure source)
    :: IO (Either Exception.IOException String)
  report <- case input of
    Left problem -> pure (CodeActions.unavailable (show problem))
    Right source -> CodeActions.codeActionsAtWith Fresh.randomUUID options path source expression start end
  putStrLn (CodeActions.renderJSON report)

-- | Parser-owned ranges are half-open Unicode character offsets, matching the
-- editor buffer API rather than UTF-8 byte positions.
runExpressionRange :: FilePath -> Int -> Int -> IO ()
runExpressionRange path start end = do
  input <- Exception.try (readFile path >>= \source -> length source `seq` pure source)
    :: IO (Either Exception.IOException String)
  case input of
    Left problem -> emitExpressionRange Nothing (Just (show problem))
    Right source
      | start < 0 || end < start || end > length source ->
          emitExpressionRange Nothing (Just "Offsets are outside the source buffer.")
      | otherwise -> case Parser.enclosingExpressionRange path source start end of
          Left problem -> emitExpressionRange Nothing (Just (show problem))
          Right Nothing -> emitExpressionRange Nothing (Just "No enclosing expression is available.")
          Right range -> emitExpressionRange range Nothing

emitExpressionRange :: Maybe Parser.SourceRange -> Maybe String -> IO ()
emitExpressionRange range reason = putStrLn
  ("{\"protocol\":\"exfol.expression-range\",\"version\":1,\"status\":"
    ++ show (maybe "unavailable" (const "available") range)
    ++ ",\"start\":" ++ maybe "null" (show . Parser.rangeStart) range
    ++ ",\"end\":" ++ maybe "null" (show . Parser.rangeEnd) range
    ++ ",\"reason\":" ++ maybe "null" jsonString reason ++ "}")
  where
    jsonString message = '"' : concatMap escape message ++ "\""
    escape '"' = "\\\""
    escape '\\' = "\\\\"
    escape character | Char.ord character < 32 = "\\u" ++ replicate (4 - length digits) '0' ++ digits
      where digits = Numeric.showHex (Char.ord character) ""
    escape character = [character]

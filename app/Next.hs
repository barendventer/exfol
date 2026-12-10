-- | Family frontend command. Deliberately no evaluator fallback: using the
-- prototype on these trees would change choice, product and binding semantics.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Exfol.Next.Probe as Probe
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
    ["probe", path, expression] -> runProbe Probe.defaultOptions path expression
    ["probe", "--limit", count, path, expression] -> case Read.readMaybe count of
      Just limit | limit >= 0 && limit <= 2000000000 -> runProbe (Probe.defaultOptions { Probe.reductionLimit = limit }) path expression
      _ -> do
        putStrLn (Probe.renderReportJSON (Probe.Report
          (Probe.InputError "reduction limit must be an integer from 0 to 2000000000") [] False (Just Probe.InvalidInput) Probe.defaultOptions Nothing))
        Exit.exitFailure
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
    _ -> failWith "Usage: exfol-next (parse|run) FILE; exfol-next run --standard-io FILE; exfol-next probe [--limit N] FILE EXPRESSION; exfol-next xml (ed|sel) ..."

failWith :: String -> IO a
failWith problem = IO.hPutStrLn IO.stderr problem >> Exit.exitFailure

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

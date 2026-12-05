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

main :: IO ()
main = do
  arguments <- Environment.getArgs
  case arguments of
    ["probe", path, expression] -> do
      input <- Exception.try (readFile path >>= \source -> length source `seq` pure source) :: IO (Either Exception.IOException String)
      let result = either (Probe.InputError . show) (\source -> Probe.probe path source expression) input
      putStrLn (Probe.renderJSON result)
      case result of
        Probe.InputError {} -> Exit.exitFailure
        Probe.ParseError {} -> Exit.exitFailure
        Probe.Refused {} -> Exit.exitFailure
        _ -> pure ()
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
    _ -> failWith "Usage: exfol-next (parse|run) FILE; exfol-next run --standard-io FILE; exfol-next probe FILE EXPRESSION; exfol-next xml (ed|sel) ..."

failWith :: String -> IO a
failWith problem = IO.hPutStrLn IO.stderr problem >> Exit.exitFailure

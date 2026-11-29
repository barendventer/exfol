module Main (main) where

import qualified Modules
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Evaluator as Evaluator
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified System.Environment as Environment
import qualified System.Exit as Exit
import qualified System.IO as IO

main :: IO ()
main = do
  arguments <- Environment.getArgs
  case arguments of
    "compile":path:output:exports -> Modules.compile path output (map splitName exports) >>= either die pure
    ["parse", path] -> withProgram path $ \(Syntax.Program declarations) ->
      putStrLn ("Parsed " ++ path ++ " (" ++ show (length declarations) ++ " declarations; no evaluation)")
    ["check", path] -> withProgram path $ \program -> do
      result <- evaluated path program
      case result of
        Left problem -> IO.hPutStrLn IO.stderr (Evaluator.renderError problem) >> Exit.exitFailure
        Right _ -> pure ()
    [mode, path, query] | mode == "inspect" || mode == "explain" || mode == "source" || mode == "sources" -> withProgram path $ \program -> do
      result <- evaluated path program
      case result of
        Left problem -> IO.hPutStrLn IO.stderr (Evaluator.renderError problem) >> Exit.exitFailure
        Right environment -> case Parser.parseExpression (path ++ ":query") query of
          Left problem -> IO.hPutStrLn IO.stderr (Parser.renderError problem) >> Exit.exitFailure
          Right expression -> do
            inspected <- Evaluator.evaluateExpressionOutcomeWith Fresh.randomUUID environment expression
            case inspected of
              Left problem -> IO.hPutStrLn IO.stderr (Evaluator.renderError problem) >> Exit.exitFailure
              Right (outcome, _) | mode == "sources" -> case Evaluator.renderSourceBranches outcome of
                Left problem -> IO.hPutStrLn IO.stderr problem >> Exit.exitFailure
                Right expressions -> mapM_ putStrLn expressions
              Right (outcome, _) | mode == "source" -> case Evaluator.renderSourceOutcome outcome of
                Left problem -> IO.hPutStrLn IO.stderr problem >> Exit.exitFailure
                Right text -> putStrLn text
              Right (outcome, _) -> putStrLn ((if mode == "explain" then Evaluator.renderOutcomeWithDiagnostics else Evaluator.renderOutcome) outcome)
    ["eval", path] -> evaluate path "main"
    ["eval", path, name] -> evaluate path name
    _ -> IO.hPutStrLn IO.stderr "Usage: exfol compile FILE ARTIFACT [EXPORT ...] | exfol sources FILE EXPRESSION | exfol source FILE EXPRESSION | exfol parse FILE | exfol check FILE | exfol inspect FILE EXPRESSION | exfol explain FILE EXPRESSION | exfol eval FILE [EXIT_NAME]" >> Exit.exitFailure

withProgram :: FilePath -> (Syntax.Program -> IO ()) -> IO ()
withProgram path action = do
  source <- readFile path
  case Parser.parseProgram path source of
    Left problem -> IO.hPutStrLn IO.stderr (Parser.renderError problem) >> Exit.exitFailure
    Right program -> action program

evaluate :: FilePath -> String -> IO ()
evaluate path name = withProgram path $ \program -> do
  result <- evaluated path program
  case result >>= \environment -> Evaluator.lookupName environment (splitName name) of
    Left problem -> IO.hPutStrLn IO.stderr (Evaluator.renderError problem) >> Exit.exitFailure
    Right values -> mapM_ (putStrLn . Evaluator.renderValue) values

splitName :: String -> [String]
splitName name = case break (== '.') name of
  (part, []) -> [part]
  (part, _:rest) -> part : splitName rest

-- Dependencies are sealed artifacts; their sources are never evaluated here.
evaluated :: FilePath -> Syntax.Program -> IO (Either Evaluator.EvaluationError Evaluator.Environment)
evaluated path program = do
  loaded <- Modules.dependencies path program
  case loaded of
    Left problem -> die problem
    Right dependencies -> Evaluator.evaluateProgramWithModules dependencies Fresh.randomUUID program

die :: String -> IO a
die message = IO.hPutStrLn IO.stderr message >> Exit.exitFailure

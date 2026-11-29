-- | Filesystem boundary for separately compiled interfaces. Evaluation never
-- opens dependency source files. Cache reuse compares exact source and complete
-- dependency artifacts; no importer constraints enter the compilation inputs.
module Modules (dependencies, compile) where

import qualified Exfol.Evaluator as E
import qualified Exfol.ModuleArtifact as Artifact
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map
import qualified System.FilePath as Path
import qualified System.IO.Error as Error

-- | Resolve paths relative to the importing source, not the process directory.
dependencies :: FilePath -> Syntax.Program -> IO (Either String (Map.Map FilePath Artifact.ModuleArtifact))
dependencies sourcePath (Syntax.Program declarations) = do
  loaded <- traverse load (imports declarations)
  pure (Map.fromList <$> sequence loaded)
  where
    load path = do
      contents <- Error.tryIOError (readFile (Path.takeDirectory sourcePath Path.</> path))
      pure $ do
        text <- either (Left . show) Right contents
        artifact <- Artifact.decodeModule text
        pure (path,artifact)
    imports = concatMap (\(Syntax.Located _ declaration) -> case declaration of
      Syntax.Import _ path -> [path]
      Syntax.Module _ children -> imports children
      _ -> [])

-- | Unchanged inputs reuse an artifact byte-for-byte, preserving declaration tags.
-- Changed inputs recompile the module; cross-rebuild declaration identity is not
-- yet guaranteed. This is an explicit version boundary, not cache-load allocation.
compile :: FilePath -> FilePath -> [[String]] -> IO (Either String ())
compile sourcePath outputPath exports = do
  contents <- Error.tryIOError (readFile sourcePath)
  case contents of
    Left problem -> pure (Left (show problem))
    Right text -> case Parser.parseProgram sourcePath text of
      Left problem -> pure (Left (Parser.renderError problem))
      Right program -> do
        loaded <- dependencies sourcePath program
        case loaded of
          Left problem -> pure (Left problem)
          Right deps -> do
            let inputs = show (exports,text,[(path,Artifact.encodeModule artifact) | (path,artifact) <- Map.toAscList deps])
            cached <- Error.tryIOError (readFile outputPath)
            case cached >>= either (Left . Error.userError) Right . Artifact.decodeModule of
              Right artifact | Artifact.moduleInputs artifact == inputs -> pure (Right ())
              _ -> do
                evaluated <- E.evaluateProgramWithModules deps Fresh.randomUUID program
                case evaluated >>= (if null exports then E.sealModule else E.sealModuleExports exports) of
                  Left problem -> pure (Left (E.renderError problem))
                  Right artifact -> do
                    written <- Error.tryIOError (writeFile outputPath (Artifact.encodeModule (Artifact.withModuleInputs inputs artifact)))
                    pure (either (Left . show) Right written)

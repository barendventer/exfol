{-# LANGUAGE GADTs #-}

-- | Filesystem boundary for separately compiled interfaces. Source dependencies
-- build in dependency order; evaluation only consumes sealed artifacts. Exact
-- cache inputs exclude importer refinements. One invocation memoizes shared
-- dependencies and rejects cycles before evaluating any cyclic definition.
module Modules (dependencies, compile) where

import qualified Control.Exception as Exception
import qualified Control.Monad.Trans.Class as Trans
import qualified Control.Monad.Trans.Except as Except
import qualified Control.Monad.Trans.State.Strict as State
import qualified Exfol.Evaluator as E
import qualified Exfol.ModuleArtifact as Artifact
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map
import qualified Data.List as List
import qualified System.Directory as Directory
import qualified System.FilePath as Path
import qualified System.IO as IO
import qualified System.IO.Error as Error

-- | Evaluation never opens dependency source, even when the import spells its
-- source path. Compile creates that source's adjacent .exfolm artifact first.
dependencies :: FilePath -> Syntax.Program -> IO (Either String (Map.Map FilePath Artifact.ModuleArtifact))
dependencies sourcePath program = Except.runExceptT $ do
  source <- io (Directory.canonicalizePath sourcePath)
  loaded <- traverse (load source) (imports program)
  pure (Map.fromList loaded)
  where
    load source path = do
      artifact <- readArtifact (artifactPath (relativeTo source path))
      pure (path,artifact)

imports :: Syntax.Program -> [FilePath]
imports (Syntax.Program declarations) = List.nub (walk declarations)
  where
    walk = concatMap (\(Syntax.Located _ declaration) -> case declaration of
      Syntax.Import _ path -> [path]
      Syntax.GenerativeImport _ path -> [path]
      Syntax.Module _ children -> walk children
      _ -> [])

relativeTo :: FilePath -> FilePath -> FilePath
relativeTo sourcePath dependency = Path.takeDirectory sourcePath Path.</> dependency

artifactPath :: FilePath -> FilePath
artifactPath path
  | Path.takeExtension path == ".exfol" = Path.replaceExtension path "exfolm"
  | otherwise = path

-- | Completed build requests only. The recursion stack is separate so a cycle
-- cannot appear to be a successfully cached module. Paths are canonicalized to
-- identify aliases/symlinks. Logical freshening still happens once per import,
-- not once per build-cache entry.
data BuildState where
  BuildState :: Map.Map (FilePath,FilePath,[[String]]) Artifact.ModuleArtifact -> BuildState

type Build = State.StateT BuildState (Except.ExceptT String IO)

-- | Unchanged inputs reuse artifacts byte-for-byte, preserving declaration tags.
-- Source imports ending in .exfol build adjacent .exfolm files recursively;
-- explicit artifact imports never require source. Changed source may allocate
-- new declaration tags: persistent identity across edited rebuilds is future work.
compile :: FilePath -> FilePath -> [[String]] -> IO (Either String ())
compile sourcePath outputPath exports = Except.runExceptT $ do
  _ <- State.evalStateT (build [] sourcePath outputPath exports) (BuildState Map.empty)
  pure ()

build :: [FilePath] -> FilePath -> FilePath -> [[String]] -> Build Artifact.ModuleArtifact
build stack sourcePath outputPath exports = do
  source <- Trans.lift (io (Directory.canonicalizePath sourcePath))
  output <- Trans.lift (io (Directory.canonicalizePath outputPath))
  if source == output then abort "Module output must not overwrite its source" else pure ()
  if source `elem` stack
    then abort ("Module dependency cycle: " ++ List.intercalate " -> " (reverse stack ++ [source]))
    else pure ()
  BuildState completed <- State.get
  let key = (source,output,exports)
  case Map.lookup key completed of
    Just artifact -> pure artifact
    Nothing -> do
      text <- Trans.lift (io (readStrict source))
      program <- either (abort . Parser.renderError) pure (Parser.parseProgram source text)
      loaded <- traverse (loadDependency (source:stack) source) (imports program)
      let deps = Map.fromList loaded
          inputs = show (exports,text,[(path,dependencyInterface artifact) | (path,artifact) <- Map.toAscList deps])
      cached <- Trans.lift (Trans.lift (Except.runExceptT (readArtifact output)))
      artifact <- case cached of
        Right previous | Artifact.moduleInputs previous == inputs, Just _ <- Artifact.ownedTagIds previous -> pure previous
        _ -> do
          evaluated <- Trans.lift (Trans.lift (E.evaluateProgramWithModules deps Fresh.randomUUID program))
          sealed <- either (abort . E.renderError) pure
            (evaluated >>= (if null exports then E.sealModule else E.sealModuleExports exports))
          let result = Artifact.withModuleInputs inputs sealed
          Trans.lift (io (writeAtomic output (Artifact.encodeModule result)))
          pure result
      State.modify (\(BuildState current) -> BuildState (Map.insert key artifact current))
      pure artifact

loadDependency :: [FilePath] -> FilePath -> FilePath -> Build (FilePath,Artifact.ModuleArtifact)
loadDependency stack source path = do
  let dependency = relativeTo source path
  artifact <- if Path.takeExtension path == ".exfol"
    then build stack dependency (artifactPath dependency) []
    else Trans.lift (readArtifact dependency)
  pure (path,artifact)

-- Depend on the sealed interface, not the dependency's own cache history.
-- A dependency source edit that reconstructs the same exports/context must not
-- reallocate the importer's declaration tags by forcing needless recompilation.
dependencyInterface :: Artifact.ModuleArtifact -> String
dependencyInterface = Artifact.encodeModule . Artifact.withModuleInputs ""

abort :: String -> Build a
abort = Trans.lift . Except.throwE

-- Force file contents while IOException handling and the file lifetime apply.
readStrict :: FilePath -> IO String
readStrict path = do
  text <- readFile path
  _ <- Exception.evaluate (length text)
  pure text

io :: IO a -> Except.ExceptT String IO a
io action = Except.ExceptT (either (Left . show) Right <$> Error.tryIOError action)

readArtifact :: FilePath -> Except.ExceptT String IO Artifact.ModuleArtifact
readArtifact path = do
  text <- io (readStrict path)
  either (Except.throwE . ((path ++ ": ") ++)) pure (Artifact.decodeModule text)

-- | Never leave a half-written interface on an interrupted/failed write. The
-- temporary file is adjacent so rename stays on the same filesystem.
writeAtomic :: FilePath -> String -> IO ()
writeAtomic path text = Exception.bracketOnError
  (IO.openTempFile (Path.takeDirectory path) (Path.takeFileName path ++ ".tmp"))
  (\(temporary,handle) -> ignore (IO.hClose handle) >> ignore (Directory.removeFile temporary))
  (\(temporary,handle) -> IO.hPutStr handle text >> IO.hClose handle >> Directory.renameFile temporary path)
  where
    ignore action = Error.catchIOError action (const (pure ()))

module Main (main) where

import qualified Control.Exception as Exception
import qualified Data.Functor.Identity as Identity
import qualified Data.Map.Strict as Map
import qualified Exfol.Next.IO as Effects
import qualified Exfol.Next.Parser as Parser
import qualified System.Directory as Directory
import qualified System.Exit as Exit
import qualified System.IO as IO
import qualified System.Process as Process
import Test.Hspec (describe, hspec, it, shouldBe, shouldSatisfy, expectationFailure)

main :: IO ()
main = hspec $ do
  describe "pure request interpretation" $ do
    it "reconstructs a prepared plan before executing it" $
      withPlan "main = IO.writeFile(\"out\")(\"text\")(IO.done);" $ \plan ->
        withPlan (Effects.renderPlan plan) $ \other ->
          shouldBe (Effects.simulate Effects.emptyWorld plan) (Effects.simulate Effects.emptyWorld other)
    it "simulates a legacy-protocol Unicode pipe without altering its text" $ do
      source <- readFile "test/next-io/echo.exfol"
      withPlan source $ \plan -> case Effects.simulate (Effects.emptyWorld { Effects.input = "🌱\nlast" }) plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Effects.output world) "🌱\nlast"
          shouldBe (Effects.input world) ""
          shouldBe (Effects.requests world) [Effects.ReadText, Effects.Write Effects.StandardOutput "🌱\nlast"]
    it "distinguishes EOF, empty lines and an unterminated final line" $ do
      source <- readFile "test/next-io/eof.exfol"
      withPlan source $ \plan -> do
        shouldBe (fmap Effects.output (Effects.simulate Effects.emptyWorld plan)) (Right "EOF\n")
        shouldBe (fmap Effects.output (Effects.simulate (Effects.emptyWorld { Effects.input = "\n" }) plan)) (Right "\n")
        shouldBe (fmap Effects.output (Effects.simulate (Effects.emptyWorld { Effects.input = "last" }) plan)) (Right "last\n")
    it "writes, appends and reads a simulated file" $ do
      source <- readFile "test/next-io/files.exfol"
      withPlan source $ \plan -> case Effects.simulate (Effects.emptyWorld { Effects.input = "output.txt" }) plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Map.lookup "output.txt" (Effects.files world)) (Just "first\nsecond\n")
          shouldBe (Effects.output world) "first\nsecond\n"
    it "rejects competing requests without choosing a branch" $ do
      let source = "main = ...{IO.write(\"a\")(IO.done); IO.write(\"b\")(IO.done)};"
      case Parser.parseProgram "ambiguous" source of
        Left problem -> expectationFailure (show problem)
        Right program -> case Effects.prepare program of
          Left problem -> shouldBe problem "ambiguous I/O: multiple results require an explicit branch policy"
          Right _ -> expectationFailure "accepted ambiguous main"
      withPlan "main = {IO.done};" $ \plan -> shouldSatisfy (Effects.simulate Effects.emptyWorld plan) isLeft
    it "keeps sequential duplicate writes but collapses duplicate alternatives" $ do
      withPlan "main = IO.write(\"x\")(IO.write(\"x\")(IO.done));" $ \plan ->
        shouldBe (fmap Effects.output (Effects.simulate Effects.emptyWorld plan)) (Right "xx")
      withPlan "main = ...{IO.write(\"x\")(IO.done); IO.write(\"x\")(IO.done)};" $ \plan ->
        shouldBe (fmap Effects.output (Effects.simulate Effects.emptyWorld plan)) (Right "x")
    it "rejects incompatible handler responses" $
      withPlan "main = IO.write(\"x\")(IO.done);" $ \plan ->
        shouldBe (Identity.runIdentity (Effects.runPlan (\_ -> pure (Right (Effects.Text "wrong"))) plan))
          (Left "I/O handler returned an incompatible response")
    it "retains unsupported work as refusal rather than failed lookup" $
      case Parser.parseProgram "unsupported" "main = free;" of
        Left problem -> expectationFailure (show problem)
        Right program -> case Effects.prepare program of
          Left problem -> shouldSatisfy problem (/= "I/O computation produced no request or result")
          Right _ -> expectationFailure "accepted unresolved program"
  describe "native I/O process boundary" $ do
    mapM_ (\fixture -> it (fixture ++ ": expected stdout, stderr and exit status") (checkFixture fixture))
      ["echo", "interactive", "eof", "ambiguous", "stderr", "repeat-read", "annotated"]
    it "flushes a prompt before waiting for interactive input" $
      Process.withCreateProcess (Process.proc "exfol-next" ["run", "test/next-io/interactive.exfol"])
        { Process.std_in = Process.CreatePipe, Process.std_out = Process.CreatePipe, Process.std_err = Process.CreatePipe }
        $ \input output errors process -> case (input, output, errors) of
          (Just stdin, Just stdout, Just stderr) -> do
            ready <- IO.hWaitForInput stdout 5000
            shouldBe ready True
            if not ready then pure () else do
              prompt <- sequence (replicate 6 (IO.hGetChar stdout))
              shouldBe prompt "Name: "
              IO.hPutStrLn stdin "Ada"
              IO.hFlush stdin
              IO.hClose stdin
              IO.hGetContents stdout >>= \response -> shouldBe response "Ada\n"
              IO.hGetContents stderr >>= \diagnostics -> shouldBe diagnostics ""
              Process.waitForProcess process >>= \status -> shouldBe status Exit.ExitSuccess
          _ -> expectationFailure "missing process pipes"
    it "writes, appends and reads an actual file" $ withTemporaryPath $ \path -> do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", "test/next-io/files.exfol"] path
      shouldBe status Exit.ExitSuccess
      shouldBe output "first\nsecond\n"
      shouldBe errors ""
      readFile path >>= \text -> shouldBe text "first\nsecond\n"
    it "reports native file errors on stderr with failure status" $ withTemporaryPath $ \path -> do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", "test/next-io/read-file.exfol"] (path ++ ".missing")
      shouldBe status (Exit.ExitFailure 1)
      shouldBe output ""
      shouldSatisfy errors (not . null)
    it "does not execute a file write while parsing" $ withTemporaryPath $ \path -> do
      writeFile path "before"
      withTemporaryPath $ \sourcePath -> do
        writeFile sourcePath ("main = IO.writeFile(" ++ show path ++ ")(\"after\")(IO.done);")
        (status, _, _) <- Process.readProcessWithExitCode "exfol-next" ["parse", sourcePath] ""
        shouldBe status Exit.ExitSuccess
        readFile path >>= \text -> shouldBe text "before"

withPlan :: String -> (Effects.Plan -> IO ()) -> IO ()
withPlan source action = case Parser.parseProgram "io-test" source of
  Left problem -> expectationFailure (show problem)
  Right program -> either expectationFailure action (Effects.prepare program)

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

checkFixture :: String -> IO ()
checkFixture fixture = do
  let path = "test/next-io/" ++ fixture
  input <- readFile (path ++ ".stdin")
  expectedOutput <- readFile (path ++ ".stdout")
  expectedErrors <- readFile (path ++ ".stderr")
  (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", path ++ ".exfol"] input
  shouldBe status (if fixture == "ambiguous" then Exit.ExitFailure 1 else Exit.ExitSuccess)
  shouldBe output expectedOutput
  shouldBe errors expectedErrors

withTemporaryPath :: (FilePath -> IO a) -> IO a
withTemporaryPath = Exception.bracket create Directory.removeFile
  where
    create :: IO FilePath
    create = do
      directory <- Directory.getTemporaryDirectory
      (path, stream) <- IO.openTempFile directory "exfol-io-test"
      IO.hClose stream
      pure path

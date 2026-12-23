module Main (main) where

import qualified Control.Exception as Exception
import qualified Data.List as List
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
  describe "savepoints and simulated commit" $ do
    it "rolls back tentative file and stdout edits before trying another branch" $ do
      source <- readFile "examples/next/io/transactions/fallback.exfol"
      withPlan source $ \plan -> case Effects.simulate initial plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Map.lookup "db.txt" (Effects.files world)) (Just "ready")
          shouldBe (Effects.output world) "committed\n"
          shouldBe (length (filter (== Effects.ReadFile "db.txt") (Effects.requests world))) 1
          shouldSatisfy (show (Effects.requests world)) (not . List.isInfixOf "discarded")
    it "revisits a nested savepoint after its continuation fails" $ do
      source <- readFile "examples/next/io/transactions/nested.exfol"
      withPlan source $ \plan -> case Effects.simulate initial plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Map.lookup "db.txt" (Effects.files world)) (Just "wanted")
          shouldBe (Effects.output world) "wanted"
    it "restores the parent overlay after a failed child" $ do
      source <- readFile "examples/next/io/transactions/parent-savepoint.exfol"
      withPlan source $ \plan -> case Effects.simulate initial plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Map.lookup "db.txt" (Effects.files world)) (Just "parent")
          shouldBe (Effects.output world) "parent"
    it "commits no writes or console output when every branch fails" $ do
      source <- readFile "examples/next/io/transactions/all-fail.exfol"
      withPlan source $ \plan -> do
        shouldBe (Effects.simulate initial plan) (Left "all transaction alternatives failed")
        -- A custom handler rejects any commit: failure must never call it.
        let handler request = pure $ case request of
              Effects.Commit _ -> Left "unexpected commit"
              Effects.ReadText -> Right (Effects.Text "db.txt")
              _ -> Left "unexpected external request"
        Effects.runPlan handler plan >>= \result -> shouldBe result (Left "all transaction alternatives failed")
    it "does not treat unresolved work as permission to choose a fallback" $
      withPlan "main = IO.transaction({ IO.readFile(\"missing\")(?x => IO.done); IO.write(\"fallback\")(IO.done); })(IO.done);" $ \plan ->
        shouldBe (Effects.simulate Effects.emptyWorld plan) (Left "file not found: missing")
    it "refuses live speculative input and multiple-file commits" $ do
      withPlan "main = IO.transaction({IO.readLine(?x => IO.done)})(IO.done);" $ \plan ->
        shouldSatisfy (Effects.simulate Effects.emptyWorld plan) isLeft
      withPlan "main = IO.transaction({IO.writeFile(\"a\")(\"x\")(IO.writeFile(\"b\")(\"y\")(IO.done))})(IO.done);" $ \plan ->
        shouldBe (Effects.simulate Effects.emptyWorld plan) (Left "transaction commit supports at most one file")
    it "commits an append as the final snapshot image, not a live replay" $
      withPlan "main = IO.transaction({IO.appendFile(\"db.txt\")(\"-new\")(IO.done)})(IO.done);" $ \plan -> do
        let handler request = pure $ case request of
              Effects.ReadFile "db.txt" -> Right (Effects.Text "old")
              Effects.Commit [Effects.Write (Effects.File "db.txt" Effects.Replace) "old-new"] -> Right Effects.Written
              _ -> Left "unexpected replay or request"
        Effects.runPlan handler plan >>= \result -> shouldBe result (Right ())
    it "stops after a refused commit without executing the following program" $
      withPlan "main = IO.transaction({IO.writeFile(\"db.txt\")(\"new\")(IO.done)})(IO.write(\"outside\")(IO.done));" $ \plan -> do
        let handler request = pure $ case request of
              Effects.Commit _ -> Left "commit refused"
              _ -> Left "unexpected following request"
        Effects.runPlan handler plan >>= \result -> shouldBe result (Left "commit refused")
    it "reconstructs transactional descriptions without replaying requests" $ do
      source <- readFile "examples/next/io/transactions/fallback.exfol"
      withPlan source $ \plan -> withPlan (Effects.renderPlan plan) $ \other ->
        shouldBe (Effects.simulate initial plan) (Effects.simulate initial other)
  describe "native transactions" $ do
    it "runs the same branching program against a native file" $ temporary $ \path -> do
      writeFile path "original"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "examples/next/io/transactions/fallback.exfol"] path
      shouldBe (status, output, errors) (Exit.ExitSuccess, "committed\n", "")
      readFile path >>= \text -> shouldBe text "ready"
    it "backtracks through nested savepoints with the native handler" $ temporary $ \path -> do
      writeFile path "original"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "examples/next/io/transactions/nested.exfol"] path
      shouldBe (status, output, errors) (Exit.ExitSuccess, "wanted", "")
      readFile path >>= \text -> shouldBe text "wanted"
    it "leaves the live file and output unchanged after all branches fail" $ temporary $ \path -> do
      writeFile path "original"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "examples/next/io/transactions/all-fail.exfol"] path
      shouldBe status (Exit.ExitFailure 1)
      shouldBe output ""
      shouldBe errors "all transaction alternatives failed\n"
      readFile path >>= \text -> shouldBe text "original"
    it "rejects the removed XML command" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["xml", "sel", "-t", "-c", "//item", "-"] "<item/>"
      shouldBe status (Exit.ExitFailure 1)
      shouldBe output ""
      shouldSatisfy errors (List.isPrefixOf "Usage: exfol-next")
      shouldSatisfy errors (not . List.isInfixOf "exfol-next xml")

initial :: Effects.World
initial = Effects.emptyWorld { Effects.input = "db.txt", Effects.files = Map.singleton "db.txt" "original" }

withPlan :: String -> (Effects.Plan -> IO ()) -> IO ()
withPlan source action = either expectationFailure action (either (Left . show) Effects.prepare (Parser.parseProgram "test" source))

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

temporary :: (FilePath -> IO a) -> IO a
temporary = Exception.bracket create Directory.removeFile
  where
    create = do
      directory <- Directory.getTemporaryDirectory
      (path, handle) <- IO.openTempFile directory "exfol-transaction-test"
      IO.hClose handle
      pure path

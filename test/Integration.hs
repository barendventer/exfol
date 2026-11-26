module Main (main) where

import qualified System.Exit as Exit
import qualified System.Environment as Environment
import qualified System.Process as Process
import qualified System.Timeout as Timeout
import qualified Test.Hspec as Hspec

-- Cabal's internal build-tool-depends puts the freshly built executable on PATH;
-- the Nix Setup runner supplies its build path through EXFOL_TEST_EXECUTABLE.
-- No parser/evaluator imports: these tests cross the real process boundary.
main :: IO ()
main = Hspec.hspec $ Hspec.describe "Exfol command-line pipeline" $ do
  Hspec.it "evaluates the default main exit from a complete example" $
    cli ["eval", "examples/evaluation.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "\"c\"\n", "")
  Hspec.it "prints a selected relation binding" $
    cli ["eval", "examples/evaluation.exfol", "complement"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "{ \"c\" => \"c\" }\n", "")
  Hspec.it "resolves a qualified module exit" $
    cli ["eval", "examples/evaluation.exfol", "Results.accepted"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "\"c\"\n", "")
  Hspec.describe "golden successful outputs" $
    mapM_ successful ["alternatives", "composition", "returned-empty", "fresh-tags", "parameters", "data", "assertions"]
  Hspec.describe "rejected programs" $
    mapM_ rejected ["wrong-domain", "unmarked-empty", "false-empty", "parse-error", "unsupported", "unused-error", "assertion-false", "assertion-unproved", "assertion-no-result", "assertion-nominal"]
  Hspec.it "checks an assertion-only file without requiring main or printing output" $
    cli ["check", "test/integration/assertions-only.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "", "")
  Hspec.it "checks executable examples including all assertions" $
    cli ["check", "examples/assertions.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "", "")
  Hspec.it "check mode rejects disproved assertions without partial output" $ do
    (status, output, errors) <- cli ["check", "test/integration/assertion-false.exfol"]
    status `Hspec.shouldBe` Exit.ExitFailure 1
    output `Hspec.shouldBe` ""
    errors `Hspec.shouldContain` "Equality assertion disproved"
  Hspec.it "check mode rejects unproved assertions without partial output" $ do
    (status, output, errors) <- cli ["check", "test/integration/assertion-unproved.exfol"]
    status `Hspec.shouldBe` Exit.ExitFailure 1
    output `Hspec.shouldBe` ""
    errors `Hspec.shouldContain` "Equality assertion unproved"
  Hspec.it "parse-only mode does not execute a false assertion" $
    cli ["parse", "test/integration/assertion-false.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess,
        "Parsed test/integration/assertion-false.exfol (2 declarations; no evaluation)\n", "")
  Hspec.it "reports a missing exit without printing a partial result" $ do
    (status, output, errors) <- cli ["eval", "examples/evaluation.exfol", "missing"]
    status `Hspec.shouldBe` Exit.ExitFailure 1
    output `Hspec.shouldBe` ""
    errors `Hspec.shouldContain` "Unknown exit binding: missing"
  Hspec.it "keeps parse-only mode separate from semantic checking" $
    cli ["parse", "test/integration/wrong-domain.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess,
        "Parsed test/integration/wrong-domain.exfol (2 declarations; no evaluation)\n", "")
  where
    successful name = Hspec.it name $ do
      expected <- readFile (fixture name ".stdout")
      cli ["eval", fixture name ".exfol"]
        `Hspec.shouldReturn` (Exit.ExitSuccess, expected, "")
    rejected name = Hspec.it name $ do
      expectedFragments <- lines <$> readFile (fixture name ".stderr")
      (status, output, errors) <- cli ["eval", fixture name ".exfol"]
      status `Hspec.shouldBe` Exit.ExitFailure 1
      output `Hspec.shouldBe` ""
      -- Error wording can grow context while these required diagnostic parts
      -- remain fixed. Successful stdout is compared exactly, including newlines.
      mapM_ (\fragment -> errors `Hspec.shouldContain` fragment) expectedFragments

fixture :: String -> String -> FilePath
fixture name extension = "test/integration/" ++ name ++ extension

-- Keep a broken executable from hanging the test runner. readProcessWithExitCode
-- cleans up its child when the timeout interrupts it.
cli :: [String] -> IO (Exit.ExitCode, String, String)
cli arguments = do
  executable <- maybe "exfol" id <$> Environment.lookupEnv "EXFOL_TEST_EXECUTABLE"
  result <- Timeout.timeout 10000000 (Process.readProcessWithExitCode executable arguments "")
  case result of
    Just streams -> pure streams
    Nothing -> Hspec.expectationFailure ("CLI timed out: " ++ show arguments)
      >> fail "Exfol CLI exceeded integration test timeout"

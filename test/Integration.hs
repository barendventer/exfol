module Main (main) where

import qualified Control.Exception as Exception
import qualified System.Directory as Directory
import qualified System.FilePath as Path
import qualified System.IO as IO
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
  Hspec.it "exports a stopped lookup as reusable source without claiming success" $ do
    expected <- readFile "test/integration/stopped-source.stdout"
    cli ["source","test/integration/stopped-source.exfol","x(1)"]
      `Hspec.shouldReturn` (Exit.ExitSuccess,expected,"")
  Hspec.it "exports every mixed result alternative at the process boundary" $ do
    (status,output,errors) <- cli ["sources","test/integration/stopped-source.exfol","(unless primary)(choices(0))"]
    (status,errors) `Hspec.shouldBe` (Exit.ExitSuccess,"")
    length (lines output) `Hspec.shouldBe` 2
  Hspec.it "evaluates the default main exit from a complete example" $
    cli ["eval", "examples/evaluation.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "\"c\"\n", "")
  Hspec.it "prints a selected relation binding" $
    cli ["eval", "examples/evaluation.exfol", "complement"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "{ \"c\" => \"c\" }\n", "")
  Hspec.it "resolves a qualified module exit" $
    cli ["eval", "examples/evaluation.exfol", "Results.accepted"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "\"c\"\n", "")
  Hspec.describe "separate module compilation" $ do
    Hspec.it "loads a sealed artifact after its dependency source is removed" $ withModuleDirectory $ \dir -> do
      let config = dir Path.</> "config.exfol"
          artifact = dir Path.</> "config.exfolm"
          mainFile = dir Path.</> "main.exfol"
      writeFile config "family=new x=free pair=[x,x] get={[]=>x}"
      cli ["compile",config,artifact] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      original <- readFile artifact
      length original `Hspec.shouldSatisfy` (> 0)
      cli ["compile",config,artifact] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      readFile artifact `Hspec.shouldReturn` original
      Directory.removeFile config
      writeFile mainFile "import A from \"config.exfolm\" import B from \"config.exfolm\" a={5=>[]}(A.x) b={6=>[]}(B.x) assert A.family==B.family assert A.get([])==5 assert B.get([])==6 main=[A.pair,B.pair]"
      cli ["eval",mainFile] `Hspec.shouldReturn` (Exit.ExitSuccess,"[[5, 5], [6, 6]]\n","")
    Hspec.it "invalidates changed dependency interfaces and agrees with a clean build" $ withModuleDirectory $ \dir -> do
      let config = dir Path.</> "config.exfol"
          artifact = dir Path.</> "config.exfolm"
          mainFile = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
          clean = dir Path.</> "clean.exfolm"
      writeFile config "value=3"
      writeFile mainFile "import D from \"config.exfolm\" main=D.value"
      cli ["compile",config,artifact] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      cli ["compile",mainFile,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      before <- readFile output
      length before `Hspec.shouldSatisfy` (> 0)
      writeFile config "value=5"
      cli ["compile",config,artifact] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      cli ["compile",mainFile,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      after <- readFile output
      after `Hspec.shouldNotBe` before
      cli ["compile",mainFile,clean] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      readFile clean `Hspec.shouldReturn` after
      cli ["eval",mainFile] `Hspec.shouldReturn` (Exit.ExitSuccess,"5\n","")
    Hspec.it "builds diamond source dependencies once and keeps import contexts independent" $ withModuleDirectory $ \dir -> do
      let common = dir Path.</> "common.exfol"
          left = dir Path.</> "left.exfol"
          right = dir Path.</> "right.exfol"
          mainFile = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
      writeFile common "family=new x=free pair=[x,x]"
      writeFile left "import D from \"common.exfol\""
      writeFile right "import D from \"common.exfol\""
      writeFile mainFile "import A from \"left.exfol\" import B from \"right.exfol\" a={5=>[]}(A.D.x) b={6=>[]}(B.D.x) assert A.D.family==B.D.family main=[A.D.pair,B.D.pair]"
      cli ["compile",mainFile,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      original <- readFile (dir Path.</> "common.exfolm")
      length original `Hspec.shouldSatisfy` (> 0)
      cli ["eval",mainFile] `Hspec.shouldReturn` (Exit.ExitSuccess,"[[5, 5], [6, 6]]\n","")
      cli ["compile",mainFile,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      readFile (dir Path.</> "common.exfolm") `Hspec.shouldReturn` original
      -- Runtime loading follows the artifact mapping even when the source paths
      -- in import declarations no longer exist.
      mapM_ Directory.removeFile [common,left,right]
      cli ["eval",mainFile] `Hspec.shouldReturn` (Exit.ExitSuccess,"[[5, 5], [6, 6]]\n","")
    Hspec.it "rebuilds affected source dependents without changing an independent sibling" $ withModuleDirectory $ \dir -> do
      let dependency = dir Path.</> "dependency.exfol"
          sibling = dir Path.</> "sibling.exfol"
          mainFile = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
      writeFile dependency "value=3"
      writeFile sibling "family=new"
      writeFile mainFile "import D from \"dependency.exfol\" import S from \"sibling.exfol\" main=D.value"
      cli ["compile",mainFile,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      previous <- readFile output
      stable <- readFile (dir Path.</> "sibling.exfolm")
      length previous + length stable `Hspec.shouldSatisfy` (> 0)
      writeFile dependency "value=5"
      cli ["compile",mainFile,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      readFile output >>= (\current -> current `Hspec.shouldNotBe` previous)
      readFile (dir Path.</> "sibling.exfolm") `Hspec.shouldReturn` stable
      cli ["eval",mainFile] `Hspec.shouldReturn` (Exit.ExitSuccess,"5\n","")
    Hspec.it "resolves nested source paths relative to each importer" $ withModuleDirectory $ \dir -> do
      Directory.createDirectory (dir Path.</> "sub")
      writeFile (dir Path.</> "shared.exfol") "value=7"
      writeFile (dir Path.</> "sub/child.exfol") "import D from \"../shared.exfol\" value=D.value"
      writeFile (dir Path.</> "main.exfol") "import C from \"sub/child.exfol\" main=C.value"
      cli ["compile",dir Path.</> "main.exfol",dir Path.</> "main.exfolm"] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      cli ["eval",dir Path.</> "main.exfol"] `Hspec.shouldReturn` (Exit.ExitSuccess,"7\n","")
    Hspec.it "rejects source dependency cycles including alternate spellings" $ withModuleDirectory $ \dir -> do
      let source = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
      writeFile (dir Path.</> "other.exfol") "import Back from \"main.exfol\""
      mapM_ (\text -> do
        writeFile source text
        (status,stdout,stderr) <- cli ["compile",source,output]
        status `Hspec.shouldBe` Exit.ExitFailure 1
        stdout `Hspec.shouldBe` ""
        stderr `Hspec.shouldContain` "Module dependency cycle:"
        Directory.doesFileExist output `Hspec.shouldReturn` False)
        ["import Self from \"./main.exfol\"", "import A from \"other.exfol\""]
    Hspec.it "reuses an importer when dependency source changes without changing its interface" $ withModuleDirectory $ \dir -> do
      let dependency = dir Path.</> "dependency.exfol"
          source = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
      writeFile dependency "value=3"
      writeFile source "import D from \"dependency.exfol\" family=new main=D.value"
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      previous <- readFile output
      dependencyBefore <- readFile (dir Path.</> "dependency.exfolm")
      length previous + length dependencyBefore `Hspec.shouldSatisfy` (> 0)
      writeFile dependency "# A source-only change\nvalue=3"
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      readFile (dir Path.</> "dependency.exfolm") >>= (\current -> current `Hspec.shouldNotBe` dependencyBefore)
      readFile output `Hspec.shouldReturn` previous
    Hspec.it "detects a dependency cycle through a symlink" $ withModuleDirectory $ \dir -> do
      let source = dir Path.</> "main.exfol"
          alias = dir Path.</> "alias.exfol"
          output = dir Path.</> "main.exfolm"
      writeFile source "import Self from \"alias.exfol\""
      Directory.createFileLink source alias
      (status,stdout,stderr) <- cli ["compile",source,output]
      status `Hspec.shouldBe` Exit.ExitFailure 1
      stdout `Hspec.shouldBe` ""
      stderr `Hspec.shouldContain` "Module dependency cycle:"
      Directory.doesFileExist output `Hspec.shouldReturn` False
    Hspec.it "preserves the last valid root artifact when a dependency rebuild fails" $ withModuleDirectory $ \dir -> do
      let dependency = dir Path.</> "dependency.exfol"
          source = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
      writeFile dependency "value=3"
      writeFile source "import D from \"dependency.exfol\" main=D.value"
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      previous <- readFile output
      length previous `Hspec.shouldSatisfy` (> 0)
      writeFile dependency "assert 3==5"
      (status,stdout,stderr) <- cli ["compile",source,output]
      status `Hspec.shouldBe` Exit.ExitFailure 1
      stdout `Hspec.shouldBe` ""
      stderr `Hspec.shouldContain` "Equality assertion failed"
      readFile output `Hspec.shouldReturn` previous
    Hspec.it "matches a clean transitive build after incremental source changes" $ withModuleDirectory $ \dir -> do
      let dependency = dir Path.</> "dependency.exfol"
          middle = dir Path.</> "middle.exfol"
          source = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
          artifacts = map (dir Path.</>) ["dependency.exfolm","middle.exfolm","main.exfolm"]
      writeFile dependency "value=3"
      writeFile middle "import D from \"dependency.exfol\" value=D.value"
      writeFile source "import M from \"middle.exfol\" main=M.value"
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      writeFile dependency "value=9"
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      incremental <- readFile output
      length incremental `Hspec.shouldSatisfy` (> 0)
      mapM_ Directory.removeFile artifacts
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      readFile output `Hspec.shouldReturn` incremental
      cli ["eval",source] `Hspec.shouldReturn` (Exit.ExitSuccess,"9\n","")
    Hspec.it "refuses to overwrite the source with its compiled artifact" $ withModuleDirectory $ \dir -> do
      let source = dir Path.</> "main.exfol"
      writeFile source "main=3"
      (status,stdout,stderr) <- cli ["compile",source,source]
      status `Hspec.shouldBe` Exit.ExitFailure 1
      stdout `Hspec.shouldBe` ""
      stderr `Hspec.shouldContain` "must not overwrite its source"
      readFile source `Hspec.shouldReturn` "main=3"
    Hspec.it "builds generative source imports and preserves cached instances without replay" $ withModuleDirectory $ \dir -> do
      let dependency = dir Path.</> "dependency.exfol"
          source = dir Path.</> "main.exfol"
          output = dir Path.</> "main.exfolm"
          runner = dir Path.</> "runner.exfol"
      writeFile dependency "family=new ctor={?x=>{?v=>?v([family,?x])}} recognize={[family,?x]=>?x}"
      writeFile source "import new A from \"dependency.exfol\" import new B from \"dependency.exfol\" id={?x=>?x} assert A.recognize(A.ctor(7)(id))==7 assert empty B.recognize(A.ctor(7)(id)) main=[A.family,B.family]"
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      saved <- readFile output
      length saved `Hspec.shouldSatisfy` (> 0)
      cli ["compile",source,output] `Hspec.shouldReturn` (Exit.ExitSuccess,"","")
      readFile output `Hspec.shouldReturn` saved
      Directory.removeFile dependency
      Directory.removeFile source
      writeFile runner "import A from \"main.exfolm\" import B from \"main.exfolm\" assert A.main==B.main main=true"
      cli ["eval",runner] `Hspec.shouldReturn` (Exit.ExitSuccess,"true\n","")
    Hspec.it "rejects an invalid exporter before writing an artifact" $ withModuleDirectory $ \dir -> do
      let source = dir Path.</> "bad.exfol"
          artifact = dir Path.</> "bad.exfolm"
      writeFile source "assert 3==5"
      (status,output,errors) <- cli ["compile",source,artifact]
      status `Hspec.shouldBe` Exit.ExitFailure 1
      output `Hspec.shouldBe` ""
      errors `Hspec.shouldContain` "Equality assertion failed"
      Directory.doesFileExist artifact `Hspec.shouldReturn` False
  Hspec.describe "golden successful outputs" $
    mapM_ successful ["inductive-trees", "inductive-lists", "relational-wiring", "functional-relations", "direct-membership", "higher-order", "kind-constraints", "parameterized-application", "alternatives", "composition", "returned-empty", "fresh-tags", "parameters", "data", "assertions", "partial-evaluation", "equality-relation", "assert-empty", "structural-solver", "domain-exclusions", "binding-inference", "refactor-pipeline", "symbolic-domains", "knights-and-knaves", "knights-and-knaves-ambiguous", "free-variables", "explicit-constraints", "relation-keys", "captures", "relation-synthesis", "relation-synthesis-ambiguous", "combination-builders"]
  Hspec.describe "current source examples" $
    mapM_ (\name -> Hspec.it name $ do
      expected <- readFile (fixture name ".stdout")
      cli ["eval", "examples/" ++ name ++ ".exfol"]
        `Hspec.shouldReturn` (Exit.ExitSuccess, expected, ""))
      ["inductive-trees", "inductive-lists", "relational-wiring", "functional-relations", "higher-order", "kind-constraints", "binding-inference", "domain-exclusions", "symbolic-domains", "knights-and-knaves", "free-variables", "explicit-constraints", "relation-keys", "captures", "relation-synthesis", "combination-builders"]
  Hspec.describe "rejected programs" $
    mapM_ rejected ["property-conflict", "membership-nonmember", "kind-conflict", "wrong-domain", "unmarked-empty", "false-empty", "parse-error", "unsupported", "unused-error", "assertion-false", "assertion-representation", "assertion-no-result", "assertion-nominal", "assert-empty-value", "assert-empty-result", "assert-empty-unproved", "solver-empty-binding", "strict-exclusion", "binding-conflict", "refactor-checkpoint", "knights-and-knaves-conflict", "relation-synthesis-conflict"]
  Hspec.it "checks an assertion-only file without requiring main or printing output" $
    cli ["check", "test/integration/assertions-only.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "", "")
  Hspec.it "checks executable examples including all assertions" $
    cli ["check", "examples/assertions.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess, "", "")
  Hspec.it "check mode rejects mismatched representations without partial output" $ do
    (status, output, errors) <- cli ["check", "test/integration/assertion-false.exfol"]
    status `Hspec.shouldBe` Exit.ExitFailure 1
    output `Hspec.shouldBe` ""
    errors `Hspec.shouldContain` "Equality assertion failed"
  Hspec.it "check mode rejects different symbolic representations without partial output" $ do
    (status, output, errors) <- cli ["check", "test/integration/assertion-representation.exfol"]
    status `Hspec.shouldBe` Exit.ExitFailure 1
    output `Hspec.shouldBe` ""
    errors `Hspec.shouldContain` "Equality assertion failed"
  Hspec.it "parse-only mode does not execute a false assertion" $
    cli ["parse", "test/integration/assertion-false.exfol"]
      `Hspec.shouldReturn` (Exit.ExitSuccess,
        "Parsed test/integration/assertion-false.exfol (2 declarations; no evaluation)\n", "")
  Hspec.describe "residual inspection" $ do
    Hspec.it "distinguishes a successful symbolic variable from stopped lookup" $
      cli ["inspect", "test/integration/residuals.exfol", "x"]
        `Hspec.shouldReturn` (Exit.ExitSuccess, "complete: [?v0 (unrestricted)]\n", "")
    Hspec.it "reports proved failed lookup" $
      cli ["inspect", "test/integration/residuals.exfol", "accept(2)"]
        `Hspec.shouldReturn` (Exit.ExitSuccess, "failure: no outputs\n", "")
    Hspec.it "exposes a constrained lookup without dropping its condition" $
      cli ["inspect", "test/integration/residuals.exfol", "accept(x)"]
        `Hspec.shouldReturn` (Exit.ExitSuccess,
          "constrained (certainly nonempty): known []\n  value: true\n  where: ?v0 = 1\n", "")
    Hspec.it "uses joint constraints to specialize sibling tuple values" $
      cli ["inspect", "examples/constrained-results.exfol", "[eq([unknown, 5]), unknown]"]
        `Hspec.shouldReturn` (Exit.ExitSuccess,
          "constrained (certainly nonempty): known []\n  value: [{ ?x => ?x }, 5]\n  where: ?v0 = 5\n", "")
    Hspec.it "eliminates contradictory constrained alternatives at the process boundary" $
      cli ["inspect", "examples/constrained-results.exfol", "[eq([unknown, 5]), eq([unknown, 6])]"]
        `Hspec.shouldReturn` (Exit.ExitSuccess, "failure: no outputs\n", "")
    Hspec.it "preserves finite domain exclusions on an unknown input" $
      cli ["inspect", "examples/domain-exclusions.exfol", "(unless primary)(unknown)"]
        `Hspec.shouldReturn` (Exit.ExitSuccess,
          "constrained (certainly nonempty): known []\n  value: ?v0\n  where: ?v0 != 1, ?v0 != 2\n", "")
    Hspec.it "does not turn an invalid primitive call into an unknown result" $ do
      (status, output, errors) <- cli ["inspect", "test/integration/residuals.exfol", "5(1)"]
      status `Hspec.shouldBe` Exit.ExitFailure 1
      output `Hspec.shouldBe` ""
      errors `Hspec.shouldContain` "Expected a relation"
  Hspec.it "explains an eliminated branch without manufacturing an output" $ do
    (status, output, errors) <- cli ["explain", "examples/symbolic-domains.exfol", "outsidePrimary([1,1])"]
    status `Hspec.shouldBe` Exit.ExitSuccess
    errors `Hspec.shouldBe` ""
    output `Hspec.shouldContain` "failure: no outputs"
    output `Hspec.shouldContain` "eliminated: Excluded input"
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

-- Each process-boundary module test gets isolated files, even under parallel runs.
withModuleDirectory :: (FilePath -> IO a) -> IO a
withModuleDirectory = Exception.bracket acquire Directory.removePathForcibly
  where
    acquire = do
      root <- Directory.getTemporaryDirectory
      (path,handle) <- IO.openTempFile root "exfol-modules"
      IO.hClose handle
      Directory.removeFile path
      Directory.createDirectory path
      pure path

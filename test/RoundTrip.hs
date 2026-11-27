-- | Active acceptance tests for reusable inspection. Missing source encodings
-- fail normally, never pending or expected Unsupported results. The original
-- source is evaluated once so nominal identity can be checked against that value.
-- Reconstructed source crosses the real CLI boundary as well as the library.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Exfol.Evaluator as E
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified System.Directory as Directory
import qualified System.Environment as Environment
import qualified System.Exit as Exit
import qualified System.IO as IO
import qualified System.Process as Process
import qualified System.Timeout as Timeout
import qualified Test.Hspec as H

-- Probes exercise behavior rather than requiring the original representation
-- to survive normalization. Exact canonical equality is required only between
-- the first and second reconstructions. No general extensional equality oracle
-- or interpretation of symbolic recursion is assumed.
data Example = Example String Bool [String]

examples :: [Example]
examples =
  [ Example "ground" False ["main"]
  , Example "finite" False ["main(1)", "main(2)", "main(3)"]
  , Example "composed" False ["main(1)", "main(2)", "main(4)"]
  , Example "identity" False ["main(0)", "main([])", "main({})", "main({1=>2})"]
  , Example "output-only" False ["main(7)", "main(8)"]
  , Example "empty" True ["main(0)", "main({})"]
  , Example "cofinite" False ["main(0)", "main(2)", "main(3)", "main([])", "main({})"]
  , Example "guarded" False ["main([1,1])", "main([1,2])", "main(5)"]
  , Example "guarded-converse" False
      [ "(main then {[1,2]=>true})(\"different\")"
      , "(main then {[1,1]=>true})(\"different\")"
      , "main({})"
      ]
  , Example "nominal" False ["main"]
  , Example "constraints" False ["main(0)","main(1)","main(2)","main([])"]
  , Example "constraint-only" False ["main(0)","main(1)"]
  , Example "output-constraint" False ["main(7)","main(8)"]
  , Example "text-escapes" False ["main"]
  , Example "nested-symbolic" False ["main(0)","main(1)"]
  ]

main :: IO ()
main = H.hspec $ do
  H.describe "Reusable inspection round-trip invariant" $ mapM_ roundTrip examples
  H.describe "Reusable joint solution spaces through CLI source" $
    mapM_ solutionRoundTrip ["restricted-free","joint-free","alternatives-free","unrestricted-free"]
  H.it "refuses to serialize stopped work as success" $ do
    (status,output,errors) <- cli ["source","examples/residuals.exfol","accept(x)"]
    -- This lookup is solvable; use the unknown target instead.
    status `H.shouldBe` Exit.ExitSuccess
    output `H.shouldSatisfy` (not . null)
    errors `H.shouldBe` ""
    (stopped,printed,diagnostic) <- cli ["source","examples/residuals.exfol","x(1)"]
    stopped `H.shouldBe` Exit.ExitFailure 1
    printed `H.shouldBe` ""
    diagnostic `H.shouldContain` "stopped work"

solutionRoundTrip :: String -> H.Spec
solutionRoundTrip name = H.it name $ do
  let originalPath = "test/round-trip/" ++ name ++ ".exfol"
  (status,source,errors) <- cli ["source",originalPath,"main"]
  (status,errors) `H.shouldBe` (Exit.ExitSuccess,"")
  withSourceFile $ \path -> do
    writeFile path ("main = " ++ source)
    cli ["check",path] `H.shouldReturn` (Exit.ExitSuccess,"","")
    (code,once,err) <- cli ["source",path,"main"]
    (code,err) `H.shouldBe` (Exit.ExitSuccess,"")
    -- Reconstruct once before demanding canonical serialization stability.
    writeFile path ("main = " ++ once)
    cli ["source",path,"main"] `H.shouldReturn` (Exit.ExitSuccess,once,"")
    -- Concrete required uses distinguish the retained restrictions/correlations.
    mapM_ (\input -> do
      let query = "{ " ++ input ++ " => true }(main)"
      (expectedCode,expected,expectedErrors) <- cli ["source",originalPath,query]
      (actualCode,actual,actualErrors) <- cli ["source",path,query]
      (actualCode,actualErrors) `H.shouldBe` (expectedCode,expectedErrors)
      normalized <- normalizeSolution expected
      normalizeSolution actual `H.shouldReturn` normalized)
      (if name == "joint-free" then ["[1,1]","[1,2]","[0,1]"]
        else if name == "alternatives-free" then ["[1,10]","[2,20]","[1,20]"] else ["0","1","2"])


-- Hidden existential equations may disappear during reconstruction. Compare
-- the reconstructed solution spaces, not diagnostic contexts from other sessions.
normalizeSolution :: String -> IO String
normalizeSolution source = do
  emptyEnvironment <- evaluateSource Fresh.unavailable ""
  expression <- checked (Parser.parseExpression "source" source)
  outcome <- checked (E.evaluateExpressionOutcome emptyEnvironment expression)
  checked (E.renderSourceOutcome outcome)

roundTrip :: Example -> H.Spec
roundTrip (Example name allowsEmpty probes) = H.it name $ do
  originalSource <- readFile ("test/round-trip/" ++ name ++ ".exfol")
  originalEnvironment <- evaluateSource Fresh.randomUUID originalSource
  original <- selected originalEnvironment
  withSourceFile $ \path -> do
    let writeValue value = writeFile path
          ((if allowsEmpty then "empty main = " else "main = ") ++ E.renderValue value ++ "\n")
        reconstruct = do
          cli ["check",path] `H.shouldReturn` (Exit.ExitSuccess,"","")
          source <- readFile path
          -- A read must restore existing identities, not execute another new.
          evaluateSource Fresh.unavailable source
        checkBehavior environment = mapM_ (\probe -> do
          expression <- checked (Parser.parseExpression "probe" probe)
          expected <- checked (E.evaluateExpressionOutcome originalEnvironment expression)
          let output = E.renderOutcome expected ++ "\n"
          cli ["inspect",path,probe] `H.shouldReturn` (Exit.ExitSuccess,output,"")
          actual <- checked (E.evaluateExpressionOutcome environment expression)
          E.outcomeExistence actual `H.shouldBe` E.outcomeExistence expected) probes
    writeValue original
    firstEnvironment <- reconstruct
    first <- selected firstEnvironment
    checkBehavior firstEnvironment
    -- For this closed tuple, representation equality checks exact tag identities,
    -- distinctness, order, and sharing against the one original allocation.
    if name == "nominal" then E.equalRepresentations original first `H.shouldBe` True
      else pure ()
    writeValue first
    secondEnvironment <- reconstruct
    second <- selected secondEnvironment
    checkBehavior secondEnvironment
    E.equalRepresentations first second `H.shouldBe` True
    E.renderValue first `H.shouldBe` E.renderValue second

-- The tests intentionally use the existing value-rendering boundary. If reusable
-- rendering becomes a separate public API, wire it here without weakening the
-- reconstruction, behavioral, identity, or fixed-point requirements.
evaluateSource :: Fresh.Source IO -> String -> IO E.Environment
evaluateSource source text = do
  ast <- checked (Parser.parseProgram "round-trip.exfol" text)
  E.evaluateProgramWith source ast >>= checked

selected :: E.Environment -> IO E.Value
selected environment = do
  results <- checked (E.lookupName environment ["main"])
  case results of
    [value] -> pure value
    other -> H.expectationFailure ("Expected one value to serialize, got " ++ show other)
      >> fail "Round-trip fixture has no single main value"

checked :: Show e => Either e a -> IO a
checked (Right value) = pure value
checked (Left problem) = H.expectationFailure (show problem) >> fail (show problem)

withSourceFile :: (FilePath -> IO a) -> IO a
withSourceFile action = Exception.bracket acquire Directory.removeFile action
  where
    acquire = do
      directory <- Directory.getTemporaryDirectory
      (path,handle) <- IO.openTempFile directory "exfol-round-trip.exfol"
      IO.hClose handle
      pure path

cli :: [String] -> IO (Exit.ExitCode,String,String)
cli arguments = do
  executable <- maybe "exfol" id <$> Environment.lookupEnv "EXFOL_TEST_EXECUTABLE"
  result <- Timeout.timeout 10000000 (Process.readProcessWithExitCode executable arguments "")
  case result of
    Just streams -> pure streams
    Nothing -> H.expectationFailure ("CLI timed out: " ++ show arguments)
      >> fail "Exfol round-trip CLI exceeded timeout"

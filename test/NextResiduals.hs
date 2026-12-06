-- | Reusable stopped work is not a successful symbolic value. These tests use
-- only shared language APIs and the actual command-line process.
module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.IO as Effects
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Syntax as Syntax
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "reusable stopped lookup inspection" $ do
    it "retains an unresolved callable and a concrete evaluated argument" $ do
      source <- stoppedSource (Probe.probe "stopped" "f=free;" "f(5)")
      stable source
    it "preserves one identity used as both function and argument" $ do
      source <- stoppedSource (Probe.probe "shared-stop" "f=free;" "f(f)")
      -- One allocation, used twice, distinguishes this from independent unknowns.
      occurrences "free)" source `shouldBe` 1
      stable source
    it "retains negative constraints on a pending argument" $ do
      source <- stoppedSource (Probe.probe "restricted-stop"
        "f=free; x=free; restricted=x:not ({3=>{}})(x);" "f(restricted)")
      source `shouldSatisfy` List.isInfixOf "not"
      stable source
    it "does not confuse a returned empty cloud with an absent argument" $ do
      source <- stoppedSource (Probe.probe "empty-value" "f=free;" "f({})")
      stable source
      Probe.probe "absent-argument" "f=free;" "f(...{})" `shouldBe` Probe.NoOutputs
    it "finishes normally when an earlier requirement determines the callable" $
      Probe.probe "determined" "f=free; same=(?a,a)=>a; required=same((f,{3=>9}));" "f(3)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "preserves an independent guarded rule after an unrelated contradiction" $
      Probe.probe "contradictory-context"
        "x=free; same=(?a,a)=>a; first=same((x,3)); second=same((x,5));"
        "((?y=>y):{})(7)" `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "retains the argument obligation even when the parameter is ignored" $ do
      source <- stoppedSource (Probe.probe "required-argument" "f=free;" "(?ignored=>7)(f(1))")
      stable source
      instantiateUnknown source "{1=>{}}" `shouldBe` Probe.Success [Probe.Reusable "7"]
      instantiateUnknown source "{}" `shouldBe` Probe.NoOutputs
    it "retains the outer relation applied to a pending argument" $ do
      source <- stoppedSource (Probe.probe "outer-application" "f=free;" "({3=>9})(f(1))")
      stable source
      instantiateUnknown source "{1=>3}" `shouldBe` Probe.Success [Probe.Reusable "9"]
      instantiateUnknown source "{1=>4}" `shouldBe` Probe.NoOutputs
    it "retains a pending computation in function position" $ do
      source <- stoppedSource (Probe.probe "pending-function" "f=free;" "(f(1))(5)")
      stable source
      instantiateUnknown source "{1=>{5=>9}}" `shouldBe` Probe.Success [Probe.Reusable "9"]
      instantiateUnknown source "{1=>{}}" `shouldBe` Probe.NoOutputs
    it "preserves a repeated unknown across nested calls" $ do
      source <- stoppedSource (Probe.probe "nested-sharing" "f=free;" "f(f(1))")
      occurrences "free)" source `shouldBe` 1
      stable source
      instantiateUnknown source "{1=>2;2=>3}" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "resumes an earlier pending callee refined by the later argument" $
      Probe.probe "later-argument-refinement" "f=free; same=(?a,a)=>a;"
        "(f(1))(3:same((f,{1=>{3=>9}})))"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "refutes an earlier pending callee when the later argument excludes its lookup" $
      Probe.probe "later-argument-refutation" "f=free; same=(?a,a)=>a;"
        "(f(1))(3:same((f,{})))" `shouldBe` Probe.NoOutputs
    it "propagates an already evaluated function's constraint to its pending argument" $
      Probe.probe "function-refines-argument" "f=free; same=(?a,a)=>a;"
        "(({3=>9}):same((f,{1=>3})))(f(1))"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "retains independent unknowns in both pending application positions" $ do
      source <- stoppedSource (Probe.probe "independent-continuations" "f=free; g=free;" "f(g(1))")
      occurrences "free)" source `shouldBe` 2
      stable source
    it "retains negative constraints through an argument continuation" $ do
      source <- stoppedSource (Probe.probe "restricted-continuation"
        "f=free; x=free; restricted=x:not ({3=>{}})(x);" "(?ignored=>7)(f(restricted))")
      source `shouldSatisfy` List.isInfixOf "not"
      stable source
    it "does not turn pending function application with an absent argument into success" $
      Probe.probe "pending-function-absent" "f=free;" "(f(1))(...{})"
        `shouldBe` Probe.NoOutputs
    it "keeps strict program preparation from accepting stopped work as a value" $ do
      program <- either (fail . show) pure (Parser.parseProgram "strict-stop" "f=free; main=f(1);")
      fmap (const ()) (Effects.prepare program) `shouldSatisfy` isLeft
  describe "stopped lookup process protocol" $ do
    it "exposes reusable residual source separately from successful values" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-residuals/lookup.exfol", "f(5)"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldSatisfy` List.isInfixOf "\"status\":\"stopped\""
      output `shouldSatisfy` List.isInfixOf "\"residual\":{\"reconstruction\":\"available\""

stoppedSource :: Probe.Result -> IO String
stoppedSource (Probe.Stopped (Probe.Reusable source) _) = pure source
stoppedSource other = fail ("expected reusable stopped work; got " ++ show other)

stable :: String -> IO ()
stable source = do
  again <- stoppedSource (Probe.probe "stopped-round-trip" "" source)
  again `shouldBe` source
  third <- stoppedSource (Probe.probe "stopped-round-trip" "" again)
  third `shouldBe` again

occurrences :: String -> String -> Int
occurrences needle = length . filter (List.isPrefixOf needle) . List.tails

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

-- Test-only syntax substitution narrows the single saved unknown to a supplied
-- concrete relation. It checks the continuation's behavior, not merely its text.
instantiateUnknown :: String -> String -> Probe.Result
instantiateUnknown source replacement = case (Parser.parseExpression "saved" source, Parser.parseExpression "replacement" replacement) of
  (Right expression, Right value) -> Probe.probe "instantiated-checkpoint" ""
    (Syntax.renderExpression (replace value expression))
  other -> error ("invalid reusable test source: " ++ show other)
  where
    replace value expression = case expression of
      Syntax.Free -> value
      Syntax.Apply f a -> Syntax.Apply (replace value f) (replace value a)
      Syntax.Associate p r -> Syntax.Associate (replace value p) (replace value r)
      Syntax.Choice xs -> Syntax.Choice (map (replace value) xs)
      Syntax.Guard x c -> Syntax.Guard (replace value x) (replace value c)
      Syntax.Not x -> Syntax.Not (replace value x)
      Syntax.Select x -> Syntax.Select (replace value x)
      _ -> expression

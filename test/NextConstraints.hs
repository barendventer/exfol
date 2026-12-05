-- | Required process and reconstruction acceptance for symbolic probe answers.
-- Tests use only Exfol programs and the shared probe, never a substitute solver.
module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.Probe as Probe
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "shared logical constraints in pure probes" $ do
    it "unifies a repeated parameter with a concrete value" $ do
      source <- fixture "shared"
      Probe.probe "shared" source "same((x, 3))"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "retains alias identity while applying a required refinement" $ do
      source <- fixture "shared"
      Probe.probe "shared" source "alias : same((x, 3))"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "rejects contradictory repeated references without returning empty data" $ do
      source <- fixture "shared"
      Probe.probe "shared" source "same((x, 3)) : same((alias, 5))"
        `shouldBe` Probe.NoOutputs
      Probe.probe "shared" source "{}"
        `shouldBe` Probe.Success [Probe.Reusable "{}"]
    it "narrows an input from relation use rather than choosing one witness" $ do
      source <- fixture "shared"
      result <- sources (Probe.probe "shared" source "x : finite(x)")
      let restore = "restored = ...{" ++ List.intercalate ";" result ++ "};"
      Probe.probe "narrowed" restore "({1 => 1})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "1"]
      Probe.probe "narrowed" restore "({2 => 2})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "2"]
      Probe.probe "narrowed" restore "({3 => 3})(restored)"
        `shouldBe` Probe.NoOutputs
  describe "constraint-preserving reconstruction" $ do
    it "preserves shared identity and stabilizes a second round trip" $ do
      source <- fixture "shared"
      reconstructed <- oneSource (Probe.probe "shared" source "(x, alias)")
      let restored = "restored = " ++ reconstructed ++ "; same = (?a, a) => a;"
      Probe.probe "restored" restored "({(3, 3) => 3})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
      Probe.probe "restored" restored "({(3, 5) => \"bad\"})(restored)"
        `shouldBe` Probe.NoOutputs
      again <- oneSource (Probe.probe "restored" restored "restored")
      again `shouldBe` reconstructed
    it "preserves joint alternatives instead of admitting crossed pairs" $ do
      source <- fixture "correlation"
      reconstructed <- sources (Probe.probe "correlation" source "pair")
      let restore = "restored = ...{" ++ List.intercalate ";" reconstructed ++ "};"
      Probe.probe "restored" restore "({(1, 10) => \"yes\"})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "\"yes\""]
      Probe.probe "restored" restore "({(2, 20) => \"yes\"})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "\"yes\""]
      Probe.probe "restored" restore "({(1, 20) => \"bad\"; (2, 10) => \"bad\"})(restored)"
        `shouldBe` Probe.NoOutputs
    it "retains an unresolved negative guard as a constrained success" $ do
      source <- fixture "guard"
      let result = Probe.probe "guard" source "pending : not ({3 => {}})(pending)"
      Probe.renderJSON result `shouldSatisfy` List.isInfixOf "\"status\":\"constrained\""
      reconstructed <- oneSource result
      let restore = "restored = " ++ reconstructed ++ ";"
      Probe.probe "restored" restore "({3 => \"bad\"})(restored)" `shouldBe` Probe.NoOutputs
      Probe.probe "restored" restore "({5 => \"yes\"})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "\"yes\""]
      again <- oneSource (Probe.probe "restored" restore "restored")
      again `shouldBe` reconstructed
  describe "constraint process protocol" $ do
    it "returns reusable constrained output through JSON without external effects" $ do
      (code, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-constraints/guard.exfol", "pending : not ({3 => {}})(pending)"] ""
      code `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldSatisfy` List.isInfixOf "\"status\":\"constrained\""
      output `shouldSatisfy` List.isInfixOf "\"reconstruction\":\"available\""

fixture :: String -> IO String
fixture name = readFile ("test/next-constraints/" ++ name ++ ".exfol")

sources :: Probe.Result -> IO [String]
sources (Probe.Success outputs) = mapM outputSource outputs
sources other = fail ("expected reusable successful constrained solution space; got " ++ show other)

outputSource :: Probe.Output -> IO String
outputSource (Probe.Reusable source) = pure source
outputSource other = fail ("constraint reconstruction unavailable: " ++ show other)

oneSource :: Probe.Result -> IO String
oneSource result = do
  answers <- sources result
  case answers of
    [source] -> pure source
    other -> fail ("expected one joint scoped representation; got " ++ show other)

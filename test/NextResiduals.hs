-- | Reusable stopped work is not a successful symbolic value. These tests use
-- only shared language APIs and the actual command-line process.
module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.IO as Effects
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Probe as Probe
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
    it "cannot resurrect a contradictory context while constructing a guarded rule" $
      Probe.probe "contradictory-context"
        "x=free; same=(?a,a)=>a; first=same((x,3)); second=same((x,5));"
        "(?y=>y):{}" `shouldBe` Probe.NoOutputs
    it "does not erase an unresolved argument even when the parameter is ignored" $
      Probe.probe "required-argument" "f=free;" "(?ignored=>7)(f(1))"
        `shouldSatisfy` isRefused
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

isRefused :: Probe.Result -> Bool
isRefused (Probe.Refused _) = True
isRefused _ = False

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

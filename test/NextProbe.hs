module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.Probe as Probe
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "pure expression probes" $ do
    it "evaluates sequential bindings without main" $
      Probe.probe "test" "x = 3; y = x;" "y" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "distinguishes a returned empty cloud from absence" $ do
      Probe.probe "test" "" "{}" `shouldBe` Probe.Success [Probe.Reusable "{}"]
      Probe.probe "test" "" "...{}" `shouldBe` Probe.NoOutputs
    it "retains alternatives as separate outputs" $
      Probe.probe "test" "" "...{3;5;3}" `shouldBe` Probe.Success [Probe.Reusable "3", Probe.Reusable "5"]
    it "refuses unknown work rather than reporting absence" $
      Probe.probe "test" "" "unknown" `shouldSatisfy` refused
    it "reconstructs identity with stable reusable source" $ do
      source <- reusable (Probe.probe "test" "" "?x => x")
      Probe.probe "reconstructed" ("identity = " ++ source ++ ";") "identity(7)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      again <- reusable (Probe.probe "reconstructed" ("identity = " ++ source ++ ";") "identity")
      again `shouldBe` source
    it "returns effect request data without executing a handler" $
      Probe.probe "test" "" "IO.readLine" `shouldSatisfy` unavailable
    it "reports source and expression parse errors independently" $ do
      Probe.probe "test" "x = ;" "{}" `shouldSatisfy` sourceError
      Probe.probe "test" "" "(" `shouldSatisfy` queryError
    it "keeps exhausted recursion distinct from proved absence" $
      Probe.probe "test" "machine = {\"loop\" => ?x => Rec.call(\"loop\")(x)};"
        "Rec.runWith(0)(machine)(\"loop\")(3)" `shouldSatisfy` refused
    it "encodes controls with JSON escapes" $
      Probe.renderJSON (Probe.Refused "a\n\t\"\\") `shouldBe`
        "{\"protocol\":\"exfol.probe\",\"version\":1,\"annotations\":\"unexecuted\",\"status\":\"refused\",\"message\":\"a\\u000a\\u0009\\\"\\\\\"}"
  describe "probe process protocol" $ do
    it "prints only versioned JSON and succeeds for an empty value" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/scope.exfol", "emptyValue"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldBe` Probe.renderJSON (Probe.Success [Probe.Reusable "{}"]) ++ "\n"
      err `shouldBe` ""
    it "uses nonzero exit for refusal, preserving JSON stdout" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/scope.exfol", "unknown"] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldBe` Probe.renderJSON (Probe.Refused "unresolved name: unknown") ++ "\n"
      err `shouldBe` ""
    it "returns parse errors as JSON with a nonzero exit" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/scope.exfol", "("] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldSatisfy` List.isInfixOf "\"status\":\"parse_error\""
      err `shouldBe` ""
    it "returns file-read errors through the same protocol" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/absent.exfol", "{}"] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldSatisfy` List.isInfixOf "\"status\":\"input_error\""
      err `shouldBe` ""
  where
    refused (Probe.Refused _) = True
    refused _ = False
    unavailable (Probe.Success [Probe.Unavailable _]) = True
    unavailable _ = False
    sourceError (Probe.ParseError "source" _) = True
    sourceError _ = False
    queryError (Probe.ParseError "query" _) = True
    queryError _ = False

reusable :: Probe.Result -> IO String
reusable (Probe.Success [Probe.Reusable source]) = pure source
reusable result = fail ("required reusable identity source; got " ++ show result)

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
  describe "query-local logical variables" $ do
    it "returns the selected query variable without retaining an irrelevant argument" $ do
      source <- readFile "examples/next/ported/partial-evaluation.exfol"
      Probe.probe "partial" source "cond(false, ?x, ?y)"
        `shouldBe` Probe.Constrained [Probe.Reusable "((?free0 => free0) free)"]
      Probe.probe "partial" source "cond(false, ?x, 5)"
        `shouldBe` Probe.Success [Probe.Reusable "5"]
    it "shares ordinary references to an introduced query variable" $
      Probe.probe "query" "same=(?a,a)=>a;" "(?x,x):same((x,3))"
        `shouldBe` Probe.Success [Probe.Reusable "{(0 => 3); (1 => 3)}"]
    it "resolves query introductions over the whole submitted expression" $ do
      before <- reusable (Probe.probe "query" "" "(x,?x)")
      after <- reusable (Probe.probe "query" "" "(?x,x)")
      before `shouldBe` after
    it "refutes incompatible constraints on the same query variable" $
      Probe.probe "query" "same=(?a,a)=>a;" "?x:same((x,3)):same((x,5))"
        `shouldBe` Probe.NoOutputs
    it "keeps distinct introductions independent through reconstruction" $ do
      representation <- reusable (Probe.probe "query" "" "(?x,?y)")
      let source = "restored=" ++ representation ++ ";"
      Probe.probe "restored" source "({(3,5)=>7})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      again <- reusable (Probe.probe "restored" source "restored")
      again `shouldBe` representation
    it "preserves a query variable shared across returned alternatives" $ do
      representation <- reusable (Probe.probe "query" "" "...{(?x,1);(x,2)}")
      let source = "outputs=" ++ representation ++ "; first=(?a,1)=>a; second=(?b,2)=>b; same=(?v,v)=>v; selected=first(outputs); required=same((selected,3));"
      Probe.probe "restored" source "second(outputs)"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "keeps association introductions local to their association" $ do
      Probe.probe "query" "" "((?inner=>inner)(3),?outer):({5=>{}})(outer)"
        `shouldBe` Probe.Success [Probe.Reusable "{(0 => 3); (1 => 5)}"]
      Probe.probe "query" "" "(?inner=>inner)(3)" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "retains a query variable captured by a returned relation" $ do
      representation <- reusable (Probe.probe "query" "" "(?x, (?ignored=>x))")
      let source = "pair=" ++ representation ++ "; first=(?a,?f)=>a; second=(?a,?f)=>f; same=(?v,v)=>v; selected=first(pair); required=same((selected,3));"
      Probe.probe "restored" source "second(pair)(0)"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "preserves query sharing in an explicitly indexed relation" $ do
      representation <- reusable (Probe.probe "query" "" "(?x,{0=>x;1=>x})")
      let source = "pair=" ++ representation ++ ";"
      Probe.probe "restored" source "({(3,{0=>3;1=>3})=>7})(pair)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "restored" source "({(3,{0=>3;1=>5})=>7})(pair)"
        `shouldBe` Probe.NoOutputs
    it "does not introduce executable names from annotation arguments" $
      Probe.probe "query" "x=7;" "(@debug.trace(?x) x)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "keeps whole-association guard scope unchanged by annotations" $ do
      -- The guard-local introduction belongs to the returned rule, which is
      -- only tested for existence here. It must not become a query parameter.
      Probe.probe "query" "x=7;" "(7 : ((?a=>a) : ?x))"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "query" "x=7;" "(7 : ((@hint() (?a=>a)) : ?x))"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "rejects duplicate query introductions and lexical name collisions" $ do
      Probe.probe "query" "" "(?x,?x)" `shouldSatisfy` refused
      Probe.probe "query" "x=7;" "?x" `shouldSatisfy` refused
    it "does not mutate source variables or retain query names between probes" $ do
      let source = "known=free; same=(?a,a)=>a;"
      Probe.probe "query" source "?x:same((known,3)):same((x,5))"
        `shouldBe` Probe.Success [Probe.Reusable "5"]
      Probe.probe "query" source "known:same((known,7))"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "query" source "x" `shouldSatisfy` refused
    it "retains query-local scope in a stopped application" $ do
      representation <- case Probe.probe "query" "" "?f(3)" of
        Probe.Stopped (Probe.Reusable value) _ -> pure value
        other -> fail ("expected reusable query-local stopped application; got " ++ show other)
      case Probe.probe "restored" "" representation of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` representation
        other -> fail ("expected equivalent stopped source; got " ++ show other)
    it "supports query introductions through the actual CLI" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","examples/next/ported/partial-evaluation.exfol","cond(false, ?x, ?y)"] ""
      code `shouldBe` Exit.ExitSuccess
      err `shouldBe` ""
      out `shouldBe` Probe.renderJSON (Probe.Constrained [Probe.Reusable "((?free0 => free0) free)"]) ++ "\n"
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
reusable (Probe.Constrained [Probe.Reusable source]) = pure source
reusable result = fail ("required reusable identity source; got " ++ show result)

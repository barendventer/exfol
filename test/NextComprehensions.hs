-- | General finite projection and quantified suspension acceptance. These tests
-- exercise the shared evaluator through source; no example-specific host solver.
module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.Probe as Probe
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy, expectationFailure)

main :: IO ()
main = hspec $ do
  describe "finite all-assignment collection" $ do
    it "collects a finite intersection jointly" $
      expect "collect x from { ?x : eq x ...{1;3;5}; x : eq x ...{1;2;3}; }" "{1; 3}"
    it "keeps conjunction independent of finite discovery order" $
      expect "collect x from { ?x : eq x ...{1;2;3}; x : eq x ...{1;3;5}; }" "{1; 3}"
    it "subtracts a grounded negated guard" $
      expect "collect x from { ?x : eq x ...{3;5}; not (eq x 3); }" "{5}"
    it "discharges a negative guard after later finite discovery" $
      expect "collect x from { ?x; not (eq x 3); eq x ...{3;5}; }" "{5}"
    it "collects ordinary association heads" $
      expect "collect (x => x) from { ?x : eq x ...{3;5}; }" "{(3 => 3); (5 => 5)}"
    it "coalesces duplicate projection proofs" $
      expect "collect 3 from { ?x : eq x ...{1;2}; }" "{3}"
    it "handles an empty body" $ expect "collect 3 from {}" "{3}"
    it "recognizes a successful empty cloud condition" $ expect "collect 3 from { {}; }" "{3}"
    it "recognizes absence in a body condition" $ expect "collect 3 from { ...{}; }" "{}"
    it "preserves head absence" $ expect "collect ...{} from {}" "{}"
    it "does not implicitly precipitate the head" $ expect "collect {3;5} from {}" "{{3; 5}}"
    it "refutes contradictory shared locals" $
      expect "collect x from { ?x : eq x 3; eq x 5; }" "{}"
    it "proves a finite constant image despite an unrestricted local" $
      expect "collect 3 from { ?irrelevant; }" "{3}"
    it "collects closed callable values while ignoring their formal parameters" $
      expect "collect (?formal => formal) from {}" "{(?q0 => q0)}"
    it "retains correlation between two finite local choices" $
      expect "collect (x => y) from { ?x : eq x ...{1;2}; ?y : eq y x; }" "{(1 => 1); (2 => 2)}"
    it "supports nested grouping through ordinary finite lookup" $
      expect "collect (key => (collect member from { ?member : eq member ...{1;2}; eq member key; })) from { ?key : eq key ...{1;2}; }" "{(1 => {1}); (2 => {2})}"
    it "uses resolved outer captures" $
      Probe.probe "collect" (prelude ++ "outer=3;") "collect x from { ?x : eq x outer; }"
        `shouldBe` Probe.Success [Probe.Reusable "{3}"]
  describe "collection binder ownership" $ do
    it "rejects references to later local introductions" $
      refused "collect x from { eq x 1; ?x; }"
    it "rejects repeated local introductions" $
      refused "collect x from { ?x; ?x; }"
    it "rejects direct head introductions" $
      refused "collect ?x from {}"
    it "explains a head introduction when reconstructing a deferred callable" $ do
      let result = Probe.probe "collect" prelude "?island => collect ?outcome from { eq outcome island; }"
      case result of
        Probe.Success [Probe.Unavailable message] -> do
          message `shouldSatisfy` List.isInfixOf "collection head cannot introduce"
          message `shouldSatisfy` List.isInfixOf "in the body"
        other -> expectationFailure (show other)
    it "reconstructs the corresponding callable with a body-owned binder" $ do
      source <- successfulSource "?island => collect outcome from { ?outcome : eq outcome island; }"
      Probe.probe "restored-collect" prelude ("(" ++ source ++ ") 3")
        `shouldBe` Probe.Success [Probe.Reusable "{3}"]
    it "rejects shadowing a visible outer name" $
      Probe.probe "collect" (prelude ++ "x=3;") "collect x from { ?x; }"
        `shouldSatisfy` isRefused
  describe "reusable quantified suspension" $ do
    it "freshens nested collection binders when reconstructing an enclosing rule" $ do
      let query = "?x => collect q0 from { ?q0 : eq q0 x; }"
      source <- successfulSource query
      Probe.probe "collect" prelude ("(" ++ source ++ ") 3")
        `shouldBe` Probe.Success [Probe.Reusable "{3}"]
      again <- successfulSource source
      again `shouldBe` source
    it "keeps captured local variables in a callable image quantified" $ do
      source <- stopped "collect (?arg => x) from { ?x; }"
      source `shouldSatisfy` List.isInfixOf "collect"
      again <- stopped source
      again `shouldBe` source
    it "retains head-carried restrictions instead of dropping them" $ do
      source <- stopped "collect (3 : not (eq x 3)) from { ?x; }"
      source `shouldSatisfy` List.isInfixOf "collect"
      again <- stopped source
      again `shouldBe` source
    it "retains a known head member together with its unfinished remainder" $ do
      source <- stopped "collect ...{1; f 0} from { ?f; }"
      source `shouldSatisfy` List.isInfixOf "collect"
      source `shouldSatisfy` List.isInfixOf "1"
      again <- stopped source
      again `shouldBe` source
    it "retains whole-cloud reverse obligations" $ do
      source <- stopped "eq (collect x from { ?x; }) {3}"
      source `shouldSatisfy` List.isInfixOf "collect"
      again <- stopped source
      again `shouldBe` source
    it "retains pending named captures before any collection replay" $ do
      let definitions = prelude ++ "f=free;pending=f(0);"
      case Probe.probe "collect" definitions "collect pending from {}" of
        Probe.Stopped (Probe.Reusable source) _ -> do
          source `shouldSatisfy` List.isInfixOf "collect"
          case Probe.probe "collect-restored" "" source of
            Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` source
            other -> expectationFailure (show other)
        other -> expectationFailure (show other)
    it "retains pending captures inside a returned callable" $ do
      let definitions = prelude ++ "f=free;pending=f(0);wrapped=?unused=>pending;"
      case Probe.probe "collect" definitions "collect wrapped from {}" of
        Probe.Stopped (Probe.Reusable source) _ ->
          source `shouldSatisfy` List.isInfixOf "collect"
        other -> expectationFailure (show other)
    it "retains future nominal allocation without executing it in a pure probe" $ do
      source <- stopped "collect new from {}"
      source `shouldSatisfy` List.isInfixOf "new"
      again <- stopped source
      again `shouldBe` source
    it "reconstructs and completes every tested finite reduction cut" $ do
      let query = "collect x from { ?x : ((?a=>a=>{}) x ...{3;5}); }"
          expected = Probe.Success [Probe.Reusable "{3; 5}"]
      mapM_ (\limit -> do
        let result = Probe.reportResult (Probe.probeReport
              (Probe.defaultOptions { Probe.reductionLimit = limit }) "collect-cut" "" query)
        case result of
          Probe.Stopped (Probe.Reusable source) _ ->
            Probe.probe "collect-restored" "" source `shouldBe` expected
          Probe.Success _ -> result `shouldBe` expected
          other -> expectationFailure ("cut " ++ show limit ++ ": " ++ show other)) [0..300]

    it "retains universal collection as quantified source, with stable reconstruction" $ do
      source <- stopped "collect x from { ?x; }"
      source `shouldSatisfy` List.isInfixOf "collect"
      source `shouldSatisfy` List.isInfixOf "from"
      again <- stopped source
      again `shouldBe` source
    it "retains unresolved captured parameters rather than unioning their assignments" $ do
      case Probe.probe "collect" (prelude ++ "outer=free;") "collect x from { ?x : eq x outer; }" of
        Probe.Stopped (Probe.Reusable source) _ -> source `shouldSatisfy` List.isInfixOf "collect"
        other -> expectationFailure (show other)
    it "resumes after a later outer refinement" $
      Probe.probe "collect" (prelude ++ "outer=free;selected=collect x from { ?x : eq x outer; };required=eq outer 3;") "selected"
        `shouldBe` Probe.Success [Probe.Reusable "{3}"]

prelude :: String
prelude = "eq=?a=>a=>{};"

expect :: String -> String -> IO ()
expect query result = Probe.probe "collect" prelude query
  `shouldBe` Probe.Success [Probe.Reusable result]

refused :: String -> IO ()
refused query = Probe.probe "collect" prelude query `shouldSatisfy` isRefused

isRefused :: Probe.Result -> Bool
isRefused Probe.Refused {} = True
isRefused _ = False

stopped :: String -> IO String
stopped query = case Probe.probe "collect" prelude query of
  Probe.Stopped (Probe.Reusable source) _ -> pure source
  other -> expectationFailure (show other) >> pure ""

-- Canonical callable/source round trips use the evaluator's ordinary printer.
successfulSource :: String -> IO String
successfulSource query = case Probe.probe "collect" prelude query of
  Probe.Success [Probe.Reusable source] -> pure source
  other -> expectationFailure (show other) >> pure ""

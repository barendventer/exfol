-- | Inline converse exclusions use the ordinary evaluator, with no prelude.
module Main (main) where

import qualified Exfol.Next.Probe as Probe
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy, expectationFailure)

main :: IO ()
main = hspec $ describe "output exclusion through inline converse" $ do
  it "retains a cloud whose outputs omit the forbidden value" $
    expect "" "({1=>3;2=>4}:not ((?f=>f(?x)=>x) {1=>3;2=>4} 9)) 1" ["3"]
  it "refutes a cloud with the forbidden output on any input" $
    expect "" "({1=>3;2=>9}:not ((?f=>f(?x)=>x) {1=>3;2=>9} 9)) 1" []
  it "checks a bare association as well as a cloud" $ do
    expect "" "((1=>3):not ((?f=>f(?x)=>x) (1=>3) 9)) 1" ["3"]
    expect "" "((1=>9):not ((?f=>f(?x)=>x) (1=>9) 9)) 1" []
  it "allows an empty cloud and distinguishes returned empty values" $ do
    expect "" "{}:not ((?f=>f(?x)=>x) {} 9)" ["{}"]
    expect "" "({1=>{}}:not ((?f=>f(?x)=>x) {1=>{}} {})) 1" []
  it "retains the input domain of a variable-bearing association" $ do
    expect "" "((?key=>3):not ((?f=>f(?x)=>x) (?key=>3) 9)) 5" ["3"]
    expect "" "((?key=>9):not ((?f=>f(?x)=>x) (?key=>9) 9)) 5" []
  it "propagates exclusions to a captured output without dropping unrelated bindings" $ do
    let source = "out=free;r=1=>out;safe=r:not ((?f=>f(?x)=>x) r 9);use=safe 1;independent=99;eq=?a=>a=>a;"
    expect source "eq out 9" []
    expect source "eq out 7" ["7"]
    expect source "independent" ["99"]
  it "excludes the forbidden output from every row while preserving other values" $ do
    let source = "a=free;b=free;r={1=>a;2=>b};safe=r:not ((?f=>f(?x)=>x) r 9);use=safe 1;eq=?v=>v=>v;"
    expect source "eq a 9" []
    expect source "eq b 9" []
    expect source "(eq a 7):eq b 8" ["7"]
  it "preserves joint output exclusions rather than excluding each coordinate" $ do
    let source = "a=free;b=free;r=1=>(a,b);safe=r:not ((?f=>f(?x)=>x) r (3,5));use=safe 1;eq=?v=>v=>v;"
    expect source "(eq a 3):eq b 5" []
    expect source "(eq a 3):eq b 7" ["3"]
    expect source "(eq a 7):eq b 5" ["7"]
  it "retains complete variable-key product domains when checking existence" $
    expect "" "(((?a,?b)=>9):not ((?f=>f(?x)=>x) ((?a,?b)=>9) 9)) (1,2)" []
  it "reconstructs output exclusions without leaking helper names" $ do
    let source = "out=free;r=1=>out;safe=r:not ((?f=>f(?x)=>x) r 9);use=safe 1;"
    rendered <- case Probe.probe "exclusion-source" source "safe" of
      Probe.Success [Probe.Reusable value] -> pure value
      Probe.Constrained [Probe.Reusable value] -> pure value
      other -> expectationFailure ("expected reusable excluded relation: " ++ show other) >> pure ""
    let restored = "restored=" ++ rendered ++ ";eq=?v=>v=>v;"
    expect restored "eq (restored 1) 9" []
    expect restored "eq (restored 1) 7" ["7"]
    Probe.probe "exclusion-round-trip" restored "restored" `shouldBe`
      Probe.probe "exclusion-source" source "safe"
  it "preserves captured exclusions with an unrestricted missing input formal" $ do
    let source = "out=free;eq=?v=>v=>v;r=?x=>out;safe=r:not ((?f=>f(?a)=>a) r 9);use=safe 1;"
    expect source "eq out 9" []
    expect source "eq out 7" ["7"]
  -- Refusal-boundary coverage; this does not complete existential projection.
  it "does not turn an unresolved existential guard into a successful absence claim" $ do
    let source = "eq=?v=>v=>v;r=(?x:not (eq x 3))=>9;"
    mapM_ (\query -> Probe.probe "existential-boundary" source query `shouldSatisfy` suspended)
      ["r:not ((?f=>f(?a)=>a) r 9)", "(?f=>f(?a)=>a) r 9"]
  it "honors later refinements in either discovery order" $ do
    let before = "out=free;r=1=>out;eq=?a=>a=>a;"
        exclusion = "safe=r:not ((?f=>f(?x)=>x) r 9);use=safe 1;"
        refine = "required=eq out 7;"
    mapM_ (\body -> expect (before ++ body) "use" ["7"])
      [exclusion ++ refine, refine ++ exclusion]

expect :: String -> String -> [String] -> IO ()
expect source query expected =
  Probe.probe "inline-converse-exclusion" source query `shouldBe`
    if null expected then Probe.NoOutputs else Probe.Success (map Probe.Reusable expected)

suspended :: Probe.Result -> Bool
suspended (Probe.Stopped (Probe.Reusable _) _) = True
suspended _ = False

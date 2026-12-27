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
    it "infers a guarded input parameter through cloud inclusion while permitting extra fields" $ do
      source <- fixture "guarded-cloud-inclusion"
      expect source "select((3,5,7))" ["5"]
    it "retains every satisfying field alternative through a guarded inclusion pattern" $ do
      source <- fixture "guarded-cloud-inclusion"
      expect source "select({0=>3;1=>5;1=>7;2=>9})" ["5", "7"]
    it "refutes an incompatible guarded inclusion pattern" $ do
      source <- fixture "guarded-cloud-inclusion"
      expect source "select((4,5,7))" []
    it "requires every field of a guarded inclusion pattern" $ do
      source <- fixture "guarded-cloud-inclusion"
      expect source "select({0=>3})" []
    it "executes guarded inclusion through the actual CLI process boundary" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","test/next-constraints/guarded-cloud-inclusion.exfol","select((3,5,7))"] ""
      code `shouldBe` Exit.ExitSuccess
      err `shouldBe` ""
      source <- fixture "guarded-cloud-inclusion"
      let expected = Probe.probeReport Probe.defaultOptions
            "test/next-constraints/guarded-cloud-inclusion.exfol" source "select((3,5,7))"
      Probe.reportResult expected `shouldBe` Probe.Success [Probe.Reusable "5"]
      out `shouldBe` Probe.renderReportJSON expected ++ "\n"
    it "propagates later field refinement through guarded inclusion in either discovery order" $ do
      source <- fixture "guarded-cloud-inclusion"
      let selection = "selected=select({0=>3;1=>input;2=>9});"
          refinement = "required=eq(input,5);"
      mapM_ (\declarations -> expect (source ++ "input=free;" ++ declarations) "selected" ["5"])
        [selection ++ refinement, refinement ++ selection]
    it "refutes a dependent guarded result without losing an independent binding" $ do
      source <- fixture "guarded-cloud-inclusion"
      let program = source ++ "input=free;selected=select({0=>3;1=>input;2=>9});first=eq(input,5);second=eq(input,7);independent=99;"
      expect program "selected" []
      expect program "independent" ["99"]
    it "introduces and refines a parameter inside an input guard" $ do
      let source = "eq=(?a,a)=>{};r=(?x:eq(?y,x))=>y;"
      expect source "r(3)" ["3"]
    it "shares guard-local scope across chained conditions and earlier references" $ do
      let source = "eq=(?a,a)=>{};r=(?x:eq(y,x):eq(?y,3))=>y;"
      expect source "r(3)" ["3"]
      expect source "r(5)" []
    it "propagates double-negated equality without choosing a witness" $ do
      let source = "eq=(?a,a)=>{};r=(?x:not not eq(x,?y))=>y;"
      expect source "r(3)" ["3"]
    it "retains a single-negation exclusion in an escaping guard parameter" $ do
      let source = "eq=(?a,a)=>{};r=(?x:not eq(x,?y))=>y;answer=r(3);"
      expect source "answer:eq(answer,3)" []
      expect source "answer:eq(answer,5)" ["5"]
      stableSource source "answer"
    it "keeps guard-local variables fresh between calls" $ do
      let source = "eq=(?a,a)=>{};r=(?x:eq(?y,x))=>y;a=r(free);b=r(free);"
      expect source "b:eq(a,3):eq(b,5)" ["5"]
    it "preserves an inferred guard parameter captured by a returned association" $ do
      let source = "eq=(?a,a)=>{};r=(?x:eq(?y,x))=>(?ignored=>y);f=r(5);"
      expect source "f(0)" ["5"]
      stableSource source "f"
    it "retains all positive membership solutions introduced in an input guard" $ do
      source <- fixture "guarded-cloud-inclusion"
      expect (source ++ "choose=(?input:belongsTo({3;5},?y))=>y;") "choose(0)" ["3", "5"]
    it "reconstructs a guarded selector with nested callable constraints" $ do
      source <- fixture "guarded-cloud-inclusion"
      stableSource source "select"
    it "reconstructs a symbolic successful answer from guarded inclusion" $ do
      source <- fixture "guarded-cloud-inclusion"
      stableSource source "select({0=>3;1=>free;2=>9})"
    it "keeps nested guard callable parameters local during activation and reconstruction" $ do
      let source = "eq=(?a,a)=>{};r=(?x:eq(?y,x):((?y=>{})(99)))=>y;"
      expect source "r(3)" ["3"]
      stableSource source "r"
    it "preserves an outer capture despite a nested guard callable using the same parameter name" $ do
      let source = "eq=(?a,a)=>{};candidate=5;r=(?x:((?candidate=>{})(x)):eq(candidate,5))=>candidate;"
      expect source "r(3)" ["5"]
      stableSource source "r"
    it "reconstructs a returned guarded callable with its whole parameter scope" $ do
      let source = "eq=(?a,a)=>{};r=?outer=>((?item=>item):eq(item,outer));"
      expect source "(r(3))(3)" ["3"]
      expect source "(r(3))(5)" []
      representation <- oneSource (Probe.probe "nested-guard-source" source "r")
      let restored = source ++ "restored=" ++ representation ++ ";"
      expect restored "(restored(3))(3)" ["3"]
      expect restored "(restored(3))(5)" []
      expect restored "({r=>7})(restored)" ["7"]
      stableSource source "r"
    it "intersects cloud membership constraints without choosing one witness" $ do
      let source = "unknown = free; equalTo = ?expected => (expected => expected); belongingTo = ?cloud => (?input => equalTo(input)(...cloud));"
      expect source
        "unknown: belongingTo({1;2;3;4})(unknown): belongingTo({3;4;5})(unknown)"
        ["3", "4"]
    it "keeps chained whole-association guards inside their parameter scope" $ do
      let source = "r=(?x=>x):({1=>{}})(x):({1=>{}})(x);"
      expect source "r(1)" ["1"]
      expect source "r(2)" []
      stableSource source "r"
    it "intersects left-chained constraints in either discovery order" $ do
      let source = "x=free; member=?cloud => (?input => (input=>input)(...cloud));"
          first = "member({1;3;5})(x)"
          second = "member({3;4})(x)"
      mapM_ (\query -> expect source query ["3"])
        ["x:" ++ first ++ ":" ++ second,
         "x:" ++ second ++ ":" ++ first,
         "x:(" ++ first ++ ":" ++ second ++ ")"]
    it "eliminates a left-chained contradictory result without erasing empty cloud values" $ do
      let source = "x=free;"
      expect source "x:({1=>{}})(x):({2=>{}})(x)" []
      expect source "{}:{}:{}" ["{}"]
    it "retains reusable constrained subjects through a left-chained guard" $ do
      stableSource "x=free;y=free;z=free;" "x : y : z"
    it "unifies a repeated parameter with a concrete value" $ do
      source <- fixture "shared"
      expect source "same((x, 3))" ["3"]
    it "retains alias identity while applying a required refinement" $ do
      source <- fixture "shared"
      expect source "alias : same((x, 3))" ["3"]
    it "rejects contradictory repeated references without returning empty data" $ do
      source <- fixture "shared"
      Probe.probe "shared" source "same((x, 3)) : same((alias, 5))"
        `shouldBe` Probe.NoOutputs
      Probe.probe "shared" source "{}"
        `shouldBe` Probe.Success [Probe.Reusable "{}"]
    it "narrows an input from relation use rather than choosing one witness" $ do
      source <- fixture "shared"
      result <- sources (Probe.probeSnapshot "shared" source "x : finite(x)")
      let restore = "restored = ...{" ++ List.intercalate ";" result ++ "};"
      Probe.probeSnapshot "narrowed" restore "({1 => 1})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "1"]
      Probe.probeSnapshot "narrowed" restore "({2 => 2})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "2"]
      Probe.probeSnapshot "narrowed" restore "({3 => 3})(restored)"
        `shouldBe` Probe.NoOutputs
  describe "variables on both sides of guarded associations" $ do
    mapM_ (\(label,value) -> describe label $ do
      it "preserves a guard-local variable introduced in the input and returned in the output" $ do
        let source = "eq=?v=>v=>{};r=((" ++ value ++ "):?x)=>x;independent=99;"
            call = "r(" ++ value ++ ")"
        expect source ("eq (" ++ call ++ ") 11") ["{}"]
        expect source ("eq (" ++ call ++ ") 13") ["{}"]
        let refined = source ++ "answer=" ++ call ++ ";selected=eq answer 11;"
        expect refined "answer" ["11"]
        expect (refined ++ "contradiction=eq answer 13;") "answer" []
        expect (refined ++ "contradiction=eq answer 13;") "independent" ["99"]
        let separate = source ++ "a=" ++ call ++ ";b=" ++ call ++ ";pinA=eq a 11;pinB=eq b 13;"
        expect separate "a" ["11"]
        expect separate "b" ["13"]
        rendered <- oneSource (Probe.probeSnapshot "input-guard-variable" source "r")
        expect ("eq=?v=>v=>{};saved=" ++ rendered ++ ";")
          ("eq (saved(" ++ value ++ ")) 13") ["{}"]
        stableSource source "r"
      it "preserves an input variable used as the returned structure's guard" $ do
        let source = "eq=?v=>v=>{};r=?x=>(" ++ value ++ "):x;"
        expect source ("eq (r 11) (" ++ value ++ ")") ["{}"]
        expect source ("eq (r {}) (" ++ value ++ ")") ["{}"]
        expect source "r(...{})" []
        rendered <- oneSource (Probe.probeSnapshot "output-guard-variable" source "r")
        expect ("eq=?v=>v=>{};saved=" ++ rendered ++ ";")
          ("eq (saved 13) (" ++ value ++ ")") ["{}"]
        stableSource source "r")
      [("number", "7"), ("string", "\"word\""), ("empty cloud", "{}"),
       ("cloud", "{3;5}"), ("association", "(3=>5)"),
       ("relation", "{3=>5;4=>6}"), ("partial tuple", "(3,5)"),
       ("strict tuple", "[3,5]"),
       ("nested relation", "{\"entry\"=>{3=>5}}"),
       ("closed module", "module M{value=7;}")]
  describe "free-variable constraint existence" $ do
    let prefix = "eq=?v=>v=>{};gate=free;guarded=7:gate;wrapped=7:{gate};independent=99;"
        contradiction = "first=eq gate 3;second=eq gate 5;"
    it "accepts any surviving payload without treating the constraint as a Boolean" $ do
      expect prefix "guarded:eq gate 3" ["7"]
      expect prefix "guarded:eq gate {}" ["7"]
    it "removes the guarded contribution after refutation but keeps a cloud-wrapped condition" $ do
      expect (prefix ++ contradiction) "guarded" []
      expect (prefix ++ contradiction) "wrapped" ["7"]
      expect (prefix ++ contradiction) "independent" ["99"]
    it "preserves the named condition's existence dependency through joint reconstruction" $ do
      rendered <- oneSource (Probe.probeSnapshot "free-constraint-existence" prefix "(gate,guarded,wrapped)")
      let restored = "pair=" ++ rendered ++ ";gate=pair(0);guarded=pair(1);wrapped=pair(2);eq=?v=>v=>{};"
      expect restored "guarded:eq gate 3" ["7"]
      expect (restored ++ contradiction) "guarded" []
      expect (restored ++ contradiction) "wrapped" ["7"]
    it "retains existence through a condition alias without constraining its payload" $ do
      let source = "eq=?v=>v=>{};gate=free;alias=gate;guarded=7:alias;"
      expect source "guarded:eq gate {}" ["7"]
      expect (source ++ contradiction) "guarded" []
    it "removes only the dependent cloud member after its condition is refuted" $ do
      let source = "eq=?v=>v=>{};gate=free;values={7:gate;8};"
      expect (source ++ contradiction) "values" ["{8}"]
    it "preserves guard existence through an escaping lexical capture" $ do
      let source = prefix ++ "make=?unused=>(?other=>guarded);closure=make 0;"
      expect source "closure 0:eq gate 3" ["7"]
      expect (source ++ contradiction) "closure 0" []
      expect (source ++ contradiction) "independent" ["99"]
    it "retains an existing condition identity in ordinary scoped reconstruction" $ do
      rendered <- oneSource (Probe.probe "scoped-guard-existence" prefix "guarded")
      let source = prefix ++ "saved=" ++ rendered ++ ";"
      expect source "saved:eq gate 3" ["7"]
      expect (source ++ contradiction) "saved" []
      stableSource prefix "guarded"
    mapM_ (\(label,definition) -> it ("preserves a captured condition in association " ++ label ++ " position") $ do
      let source = "eq=?v=>v=>{};gate=free;r=" ++ definition ++ ";"
      expect source "r 7:eq gate {}" ["8"]
      expect (source ++ contradiction) "r 7" []
      rendered <- oneSource (Probe.probeSnapshot "guard-existence-position" source "(gate,r)")
      let restored = "pair=" ++ rendered ++ ";gate=pair(0);r=pair(1);eq=?v=>v=>{};"
      expect restored "r 7:eq gate 3" ["8"]
      expect (restored ++ contradiction) "r 7" []
      stableSource source "(gate,r)")
      [("input", "(7:gate)=>8"), ("output", "?unused=>(8:gate)")]
    it "freshens condition existence with the whole imported module context" $ do
      let source = "eq=?v=>v=>{};M=module M{gate=free;guarded=7:gate;wrapped=7:{gate};};" ++
            "Test=module Test{A=import M;B=import M;first=eq A.gate 3;second=eq A.gate 5;};"
      expect source "Test.A.guarded" []
      expect source "Test.A.wrapped" ["7"]
      expect source "Test.B.guarded:eq Test.B.gate {}" ["7"]
      expect source "M.guarded:eq M.gate 11" ["7"]
    it "keeps independent condition owners on their own cloud members" $ do
      let source = "eq=?v=>v=>{};gate=free;other=free;values={7:gate;8:other};"
      expect (source ++ contradiction) "values:eq other {}" ["{8}"]
    it "handles a refuted condition before or after its guarded declaration" $ do
      mapM_ (\declarations -> do
        let source = "eq=?v=>v=>{};gate=free;" ++ declarations ++ "independent=99;"
        expect source "guarded" []
        expect source "independent" ["99"])
        ["guarded=7:gate;" ++ contradiction, contradiction ++ "guarded=7:gate;"]
    it "retains reusable complement work until a condition's existence is resolved" $ do
      let result = Probe.probe "complement-existence" prefix "not guarded"
      rendered <- case result of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        _ -> oneSource result
      let restored = prefix ++ "saved=" ++ rendered ++ ";"
      expect (restored ++ "required=eq gate 3;") "saved" []
      expect (restored ++ contradiction) "saved" ["{}"]
    it "preserves refuted-condition absence in standalone negation source" $ do
      let source = prefix ++ contradiction ++ "saved=not (7:gate);"
          result = Probe.probeSnapshot "refuted-complement-snapshot" source "saved"
      rendered <- case result of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        _ -> oneSource result
      expect ("restored=" ++ rendered ++ ";") "restored" ["{}"]
    it "does not revive a refuted condition when its complement succeeds" $ do
      let source = prefix ++ contradiction ++ "absent=not guarded;after=gate;"
      expect source "absent" ["{}"]
      expect source "gate" []
      expect source "after" []
      expect source "wrapped" ["7"]
      expect source "independent" ["99"]
    it "does not complement an impossible enclosing context into success" $ do
      let source = prefix ++ contradiction
      expect source "[(not guarded),gate]" []
      expect source "(not guarded):eq gate 3" []
    it "complements local zero-result arguments without inventing a caller contradiction" $ do
      expect "" "not ((?unused=>7) ...{})" ["{}"]
      expect "" "not ((?unused=>7) (({}=>9) 3))" ["{}"]
    it "retains strict argument availability alongside an existence-guarded result" $ do
      let source = prefix ++ "argument=free;saved=not ((?ignored=>guarded) argument);" ++
            contradiction ++ "a=eq argument 3;b=eq argument 5;"
      expect source "saved" []
      expect source "not ((?ignored=>guarded) argument)" []
    it "keeps strict and conditional uses of the same logical identity distinct" $ do
      mapM_ (\body -> do
        let source = prefix ++ body
        expect source "saved" []
        expect source "not ((?ignored=>guarded) gate)" [])
        ["saved=not ((?ignored=>guarded) gate);" ++ contradiction,
         contradiction ++ "saved=not ((?ignored=>guarded) gate);"]
    it "retains the same strict prerequisite after ordinary negation reconstruction" $ do
      let result = Probe.probe "shared-support-complement" prefix
            "not ((?ignored=>guarded) gate)"
      rendered <- case result of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        _ -> oneSource result
      expect (prefix ++ "saved=" ++ rendered ++ ";" ++ contradiction) "saved" []
    it "requires a conditionally produced argument before entering its application" $ do
      mapM_ (\body -> expect (prefix ++ body) "saved" [])
        ["saved=not ((?ignored=>9) guarded);" ++ contradiction,
         contradiction ++ "saved=not ((?ignored=>9) guarded);"]
    it "does not require a closure's conditional capture merely for the closure to exist" $ do
      let source = prefix ++ "closure=?unused=>guarded;saved=not (closure 0);" ++ contradiction
      expect source "saved" ["{}"]
      expect source "not (closure 0)" ["{}"]
    it "retains strict prerequisites inside an invoked callable body" $ do
      let source = prefix ++ "f=?unused=>((?ignored=>guarded) gate);saved=not (f 0);" ++ contradiction
      expect source "saved" []
      expect source "not (f 0)" []
    it "retains strict invocation prerequisites through complete tuple sharing" $ do
      let source = prefix ++ "saved=not [((?ignored=>guarded) gate)];" ++ contradiction
      expect source "saved" []
    it "does not make a complete tuple's conditional field an independent prerequisite" $ do
      let source = prefix ++ "saved=not [guarded];" ++ contradiction
      expect source "saved" ["{}"]
    it "preserves refuted conditional support through aliases and returned captures" $ do
      let source = prefix ++ "alias=guarded;closure=?unused=>not alias;" ++ contradiction
      expect source "not alias" ["{}"]
      expect source "closure 0" ["{}"]
      expect source "independent" ["99"]
    it "distinguishes an empty precipitated cloud from its surviving cloud value" $ do
      let source = prefix ++ "saved=not ...{7:gate};" ++ contradiction
      expect source "saved" ["{}"]
      expect source "not ...{7:gate}" ["{}"]
      expect source "not {7:gate}" []
    it "does not roll back strict caller requirements through nested complements" $ do
      expect (prefix ++ contradiction) "not ((not guarded):eq gate 3)" []
    it "does not confuse a refuted alternative with absence of every alternative" $ do
      let source = prefix ++ contradiction
      expect source "not ...{7:gate;8}" []
      expect source "not {7:gate}" []
      expect (prefix ++ "saved=not ...{7:gate;8};" ++ contradiction) "saved" []
    it "retains refutation support when the condition was already ground at extraction" $ do
      let source = "eq=?v=>v=>{};gate=free;first=eq gate 3;guarded=7:gate;"
      expect source "guarded" ["7"]
      rendered <- oneSource (Probe.probe "resolved-guard-existence" source "guarded")
      let refuted = source ++ "saved=" ++ rendered ++ ";second=eq gate 5;"
      expect refuted "guarded" []
      expect refuted "saved" []
    it "uses a condition's own resolved context when complementing a finite restriction" $ do
      expect prefix "(not (guarded:eq gate 3)):eq gate 5" ["{}"]
      expect prefix "(not (guarded:eq gate 3)):eq gate 3" []
  describe "constraint-preserving reconstruction" $ do
    it "preserves shared identity and stabilizes a second round trip" $ do
      source <- fixture "shared"
      reconstructed <- oneSource (Probe.probeSnapshot "shared" source "(x, alias)")
      let restored = "restored = " ++ reconstructed ++ "; same = (?a, a) => a;"
      Probe.probeSnapshot "restored" restored "({(3, 3) => 3})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
      Probe.probeSnapshot "restored" restored "({(3, 5) => \"bad\"})(restored)"
        `shouldBe` Probe.NoOutputs
      again <- oneSource (Probe.probeSnapshot "restored" restored "restored")
      again `shouldBe` reconstructed
    it "preserves joint alternatives instead of admitting crossed pairs" $ do
      source <- fixture "correlation"
      reconstructed <- sources (Probe.probeSnapshot "correlation" source "pair")
      let restore = "restored = ...{" ++ List.intercalate ";" reconstructed ++ "};"
      Probe.probeSnapshot "restored" restore "({(1, 10) => \"yes\"})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "\"yes\""]
      Probe.probeSnapshot "restored" restore "({(2, 20) => \"yes\"})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "\"yes\""]
      Probe.probeSnapshot "restored" restore "({(1, 20) => \"bad\"; (2, 10) => \"bad\"})(restored)"
        `shouldBe` Probe.NoOutputs
    it "retains an unresolved negative guard as a constrained success" $ do
      source <- fixture "guard"
      let result = Probe.probeSnapshot "guard" source "pending : not ({3 => {}})(pending)"
      Probe.renderJSON result `shouldSatisfy` List.isInfixOf "\"status\":\"constrained\""
      reconstructed <- oneSource result
      let restore = "restored = " ++ reconstructed ++ ";"
      Probe.probeSnapshot "restored" restore "({3 => \"bad\"})(restored)" `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "restored" restore "({5 => \"yes\"})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "\"yes\""]
      again <- oneSource (Probe.probeSnapshot "restored" restore "restored")
      again `shouldBe` reconstructed
  describe "joint reconstructed alternatives" $ do
    it "retains extraction-scope correlation when reconstructing one finite binding" $ do
      let source = "x=free;y=free;required=({(1,10)=>{};(2,20)=>{}})((x,y));"
      printed <- sources (Probe.probe "individual-correlation" source "x")
      let restored = source ++ "saved=...{" ++ List.intercalate ";" printed ++ "};"
      expect restored "saved:((?v=>v=>{}) y 10)" ["1"]
      expect restored "saved:((?v=>v=>{}) y 20)" ["2"]
      expect restored "saved:((?v=>v=>{}) y 30)" []
    it "retains existing aliases of a correlated binding during individual reconstruction" $ do
      let source = "x=free;y=free;alias=y;required=({(1,10)=>{};(2,20)=>{}})((x,y));"
      printed <- sources (Probe.probe "individual-alias-correlation" source "x")
      let restored = source ++ "saved=...{" ++ List.intercalate ";" printed ++ "};"
      expect restored "saved:((?v=>v=>{}) alias 10)" ["1"]
      expect restored "saved:((?v=>v=>{}) alias 20)" ["2"]
      expect restored "saved:((?v=>v=>{}) alias 30)" []
    it "retains shared module binding identity after materializing a singleton" $ do
      let source = "x=free;required=((?v=>v=>{}) x 3);independent=99;"
      printed <- sources (Probe.probe "individual-singleton-support" source "x")
      let restored = source ++ "saved=...{" ++ List.intercalate ";" printed ++
            "};contradiction=((?v=>v=>{}) x 5);"
      expect restored "x" []
      expect restored "saved" []
      expect restored "independent" ["99"]
    it "does not attach ambient correlated worlds to an independent reconstructed constant" $ do
      let source = "x=free;y=free;required=({(1,10)=>{};(2,20)=>{}})((x,y));independent=99;"
      printed <- sources (Probe.probe "independent-extraction-support" source "independent")
      let restored = source ++ "saved=...{" ++ List.intercalate ";" printed ++
            "};contradiction=((?v=>v=>{}) y 30);"
      expect restored "x" []
      expect restored "saved" ["99"]
      expect restored "independent" ["99"]
    it "does not name a logical variable through a pending mixed binding preview" $ do
      let source = "x=free;f=free;zzMixed=...{x;f 0};"
      printed <- sources (Probe.probe "pending-preview-not-alias" source "x")
      let restored = source ++ "saved=...{" ++ List.intercalate ";" printed ++
            "};required=((?v=>v=>{}) x 3);callee=((0=>5)=>{})(f);"
      expect restored "saved" ["3"]
      expect restored "zzMixed" ["3", "5"]
    it "retains independent cloud members after correlated support is refuted" $ do
      let source = "x=free;eq=?v=>v=>{};required=eq x 3;value={x;99};"
      printed <- sources (Probe.probe "member-local-extraction-support" source "value")
      let restored = source ++ "saved=...{" ++ List.intercalate ";" printed ++
            "};contradiction=eq x 5;"
      expect restored "value" ["{99}"]
      expect restored "saved" ["{99}"]
      expect restored "x" []
    it "retains restrictions omitted from a finite inline replacement" $ do
      let source = "gate=free;x=...{1;2}:((0=>{})(gate));independent=99;"
      printed <- sources (Probe.probe "individual-support" source "x")
      let restored = source ++ "saved=...{" ++ List.intercalate ";" printed ++
            "};required=(1=>{})(gate);"
      expect restored "x" []
      expect restored "saved" []
      expect restored "independent" ["99"]
    it "does not collapse independent variables into one identity" $ do
      reconstructed <- oneSource (Probe.probeSnapshot "independent" "x=free; y=free;" "(x,y)")
      let source = "restored = " ++ reconstructed ++ ";"
      expect source "({(3,5)=>7})(restored)" ["7"]
      expect source "({(3,3)=>7})(restored)" ["7"]
    it "retains a shared variable across separate returned alternatives" $ do
      reconstructed <- oneSource (Probe.probeSnapshot "shared-alternatives" "x=free;" "...{(x,1);(x,2)}")
      let source = "outputs = " ++ reconstructed ++ "; first = (?a,1)=>a; second = (?b,2)=>b; same=(?v,v)=>v; selected = first(outputs); required = same((selected,3));"
      expect source "second(outputs)" ["3"]
  describe "scope-relative hidden shared captures" $ do
    mapM_ (\(label,query,applied) -> it label $ do
      let source = hiddenPairSource
      -- The original sibling correlation works before source reconstruction.
      expect (source ++ "selected=eq (pair.right 0) 3;") "pair.left 0" ["3"]
      rendered <- oneSource (Probe.probe "hidden-capture-source" source query)
      stableSource source query
      let restored = source ++ "saved=" ++ rendered ++ ";selected=eq (pair.right 0) 3;"
      expect restored applied ["3"]
      expect restored ("eq (" ++ applied ++ ") 5") []
      let refuted = restored ++ "contradiction=eq (pair.right 0) 5;"
      expect refuted applied []
      expect refuted "pair.left 0" []
      -- A refuted output does not erase the callable or its containing cloud.
      -- Reifying the shared identity must not force it during construction.
      if query == "pair.left 0" then pure () else do
        expect refuted ("{} : " ++ query) ["{}"]
        expect refuted "{} : saved" ["{}"]
      expect refuted "independent" ["99"])
      [("preserves a hidden variable shared by a reconstructed whole value", "pair", "saved.left 0"),
       ("preserves a hidden variable when only one callable is reconstructed", "pair.left", "saved 0"),
       ("preserves a hidden variable when its returned value alone is reconstructed", "pair.left 0", "saved")]
    it "keeps an explicitly detached snapshot independent of the original hidden variable" $ do
      let source = hiddenPairSource
      rendered <- oneSource (Probe.probeSnapshot "hidden-capture-snapshot" source "pair.left")
      let restored = source ++ "saved=" ++ rendered ++ ";selected=eq (pair.right 0) 3;"
      expect restored "eq (saved 0) 5" ["{}"]
      let refuted = restored ++ "contradiction=eq (pair.right 0) 5;"
      expect refuted "eq (saved 0) 5" ["{}"]
      expect refuted "pair.left 0" []
    it "preserves hidden sharing through ordinary string keys requiring application syntax" $ do
      let source = "pair=let{hidden=free;}in{\"left side\"=>(?ignored=>hidden);\"new\"=>(?ignored=>hidden)};" ++
            "eq=?v=>v=>{};"
      rendered <- oneSource (Probe.probe "hidden-capture-key" source "pair(\"left side\")")
      stableSource source "pair(\"left side\")"
      let restored = source ++ "saved=" ++ rendered ++ ";selected=eq (pair(\"new\") 0) 3;"
      expect restored "saved 0" ["3"]
      expect restored "eq (saved 0) 5" []
    it "does not name a hidden identity through a locally restricted reader" $ do
      let source = "eq=?v=>v=>{};pair=let{hidden=free;plain=?ignored=>hidden;" ++
            "restricted=let{pin=eq hidden 3;}in(?ignored=>hidden);}" ++
            "in{\"aaRestricted\"=>restricted;\"left\"=>plain;\"right\"=>plain};"
      expect source "eq (pair.left 0) 5" ["{}"]
      expect source "eq (pair.aaRestricted 0) 5" []
      rendered <- oneSource (Probe.probe "hidden-restricted-reader" source "pair.left")
      let restored = source ++ "saved=" ++ rendered ++ ";selected=eq (pair.right 0) 5;"
      expect restored "saved 0" ["5"]
      expect restored "eq (saved 0) 3" []
      stableSource source "pair.left"
    it "does not mistake a shadowing identity parameter for a captured identity" $ do
      let source = "eq=?v=>v=>{};pair=let{hidden=free;}in{" ++
            "\"aaIdentity\"=>(?hidden=>hidden);\"left\"=>(?ignored=>hidden);\"right\"=>(?ignored=>hidden)};"
      expect source "pair.aaIdentity {}" ["{}"]
      rendered <- oneSource (Probe.probe "hidden-shadowed-reader" source "pair.left")
      let restored = source ++ "saved=" ++ rendered ++ ";selected=eq (pair.right 0) 3;"
      expect restored "saved 0" ["3"]
      expect restored "eq (saved 0) 5" []
      stableSource source "pair.left"
    it "does not reduce a reader application through a shadowed outer parameter" $ do
      let source = hiddenPairSource ++ "shadow=?pair=>pair.left {};"
          argument = "{\"left\"=>({}=>7)}"
      expect source ("shadow(" ++ argument ++ ")") ["7"]
      rendered <- oneSource (Probe.probe "hidden-outer-shadow" source "shadow")
      expect (source ++ "saved=" ++ rendered ++ ";") ("saved(" ++ argument ++ ")") ["7"]
      stableSource source "shadow"
  describe "named refinement and independent branches" $ do
    it "specializes earlier aliases after a later required declaration" $
      expect "x = free; alias = x; same = (?a, a) => a; required = same((x, 3));" "alias" ["3"]
    it "retains the correlation between a required lookup and its input" $ do
      let source = "x = free; finite = {1=>10; 2=>20}; selected = finite(x); onlyTwo = {2=>{}}; required = onlyTwo(x);"
      expect source "({(2,20)=>7})((x,selected))" ["7"]
      expect source "({(1,10)=>7;(1,20)=>7;(2,10)=>7})((x,selected))" []
      expect source "x" ["2"]
      expect source "selected" ["20"]
      stableSource source "(x,selected)"
    it "does not conjoin requirements from different alternative branches" $
      expect "x = free; same = (?a, a) => a;" "...{same((x, 1)); same((x, 2))}" ["1", "2"]
    it "does not erase a successful empty cloud used as a condition" $
      expect "x = free; same = (?a, a) => {};" "x : same((x, 3))" ["3"]
    it "does not mutate a compiled context between independent probes" $ do
      let source = "x = free; same = (?a, a) => a;"
      expect source "x : same((x, 3))" ["3"]
      expect source "x : same((x, 5))" ["5"]
    it "allocates independent output variables for separate calls" $ do
      let source = "make = ?ignored => free; a = make(0); b = make(0); same = (?x, x) => x;"
      expect source "b : same((a, 3)) : same((b, 5))" ["5"]
    it "preserves an escaping variable shared by an alias" $
      expect "make = ?ignored => free; a = make(0); b = a; same = (?x, x) => x;"
        "same((a, 3)) : same((b, 5))" []
  describe "contradictory required declarations" $ do
    it "does not resurrect an earlier context after a later contradiction" $
      expect "x=free; alias=x; same=(?a,a)=>a; first=same((x,3)); second=same((alias,5));" "alias" []
    it "retains inconsistency established by an occurs check in a declaration" $
      expect "x=free; same=(?a,a)=>a; impossible=same((x,(x,)));" "x" []
  describe "dependency-scoped contradictory refinements" $ do
    it "eliminates a contradictory variable and its aliases but preserves an independent constant" $ do
      source <- fixture "dependency-scope"
      expect source "x" []
      expect source "alias" []
      expect source "seven" ["7"]
    it "preserves independent associations in a partial array" $ do
      source <- fixture "dependency-scope"
      expect source "(x, seven)" ["{(1 => 7)}"]
      expect source "{0=>x;1=>seven}" ["{(1 => 7)}"]
      expect source "...{x;seven}" ["7"]
    it "still requires every field of a complete product" $ do
      source <- fixture "dependency-scope"
      expect source "[x, seven]" []
    it "does not erase an independent logical variable" $ do
      source <- fixture "dependency-scope"
      expect source "y : same((y,9))" ["9"]
    it "preserves an independent lookup through a nested closure" $ do
      source <- fixture "dependency-scope"
      expect source "independent(0)(0)" ["7"]
      expect source "dependent(0)(0)" []
    it "retains an existence dependency even when the saved result is ground" $ do
      let source = "x=free; gate=7:({3=>{}})(x); selected={3=>30}(x); bad={5=>{}}(x); independent=9;"
      expect source "gate" []
      expect source "selected" []
      expect source "independent" ["9"]
    it "prunes a saved partial relation without discarding its independent row" $ do
      let source = "x=free; retained={0=>x;1=>7}; same=(?a,a)=>a; first=same((x,3)); second=same((x,5));"
      expect source "retained" ["{(1 => 7)}"]
      stableSource source "retained"
    it "preserves independent rows saved between successful and contradictory refinements" $ do
      let source = "x=free; same=(?a,a)=>a; first=same((x,3)); retained={0=>x;1=>7}; second=same((x,5));"
      expect source "retained" ["{(1 => 7)}"]
    it "preserves pruned captures through source reconstruction" $ do
      let source = "x=free; f=?ignored=>{0=>x;1=>7}; same=(?a,a)=>a; first=same((x,3)); second=same((x,5));"
      representation <- oneSource (Probe.probeSnapshot "pruned-capture" source "f")
      expect ("restored=" ++ representation ++ ";") "restored(0)" ["{(1 => 7)}"]
      stableSource source "f"
    it "propagates inconsistency through a joint constraint without erasing an unrelated variable" $ do
      let source = "x=free; y=free; z=free; joint=({(1,10)=>{};(2,20)=>{}})((x,y)); bad={3=>{}}(x);"
      expect source "y" []
      expect source "z : ({9=>{}})(z)" ["9"]
    it "eliminates only incompatible worlds of a disjunctive required declaration" $ do
      let source = "x=free; y=free; same=(?a,a)=>a; required=...{same((x,3));same((y,4))}; selected=same((x,5));"
      expect source "x" ["5"]
      expect source "y" ["4"]
      expect source "required" ["4"]
    it "preserves an independent disjunct after another variable becomes impossible" $ do
      let source = "x=free; y=free; either=...{({1=>{}})(x);({2=>{}})(y)}; first=({3=>{}})(x); second=({4=>{}})(x);"
      expect source "x" []
      expect source "y" ["2"]
      expect source "either" ["{}"]
    it "prunes earlier module exports after contradictory local refinements" $ do
      let source = "M=module Example {x=free; retained={0=>x;1=>7}; seven=7; same=(?a,a)=>a; first=same((x,3)); second=same((x,5));};"
      expect source "M.seven" ["7"]
      expect source "M.retained" ["{(1 => 7)}"]
      expect source "M.x" []
    it "retains a separate correlated solution space after another component becomes inconsistent" $ do
      source <- fixture "dependency-scope"
      expect source "pair : ({(1,10)=>{}; (2,20)=>{}})(pair)"
        ["{(0 => 1); (1 => 10)}", "{(0 => 2); (1 => 20)}"]
      expect source "({(1,20)=>7;(2,10)=>7})(pair)" []
      stableSources source "pair"
  describe "structural constraints and occurs checks" $ do
    it "refutes a variable equated with a finite structure containing itself" $
      expect "x = free; same = (?a, a) => a;" "same((x, (x,)))" []
    it "refutes a variable captured in its own proposed relation value" $
      expect "x = free; same = (?a, a) => a;" "same((x, ?ignored => x))" []
    -- Also guards against substituting through completion-cache metadata:
    -- replacing x by this closure must not recursively expand its saved cache.
    it "does not treat an unused lexical capture as a recursive value" $
      expect "x = free; same = (?a, a) => a;" "same((x, ?ignored => 3))(9)" ["3"]
    it "ignores unused generated captures in complete-product closures" $
      expect "x=free; same=(?a,a)=>a; box=[x,(?ignored=>3)];"
        "same((x,box(1)))(9)" ["3"]
    it "keeps tuple disequality joint instead of excluding each component" $ do
      let source = "x = free; y = free; pair = (x,y) : not ({(3,5)=>{}})((x,y));"
      reconstructed <- oneSource (Probe.probeSnapshot "tuple-disequality" source "pair")
      expect ("restored = " ++ reconstructed ++ ";") "({(3,5)=>1})(restored)" []
      expect ("restored = " ++ reconstructed ++ ";") "({(3,7)=>1})(restored)" ["1"]
      expect ("restored = " ++ reconstructed ++ ";") "({(2,5)=>1})(restored)" ["1"]
    it "keeps a retained disequality local until its restricted value is required" $ do
      let source = "x = free; alias = x; restricted = x : not ({3=>{}})(x); same = (?a,a)=>a;"
      expect source "same((alias,3))" ["3"]
      expect source "same((alias,3)) : restricted" []
      expect (source ++ "restrictedAlias = restricted;") "same((restrictedAlias,3))" []
      reconstructed <- oneSource (Probe.probeSnapshot "local-disequality-alias" source "restricted")
      expect ("restored=" ++ reconstructed ++ ";") "({3=>7})(restored)" []
  describe "complement of joint success contexts" $ do
    it "retains disequality between two unresolved variables" $ do
      let source = "x=free; y=free; same=(?a,a)=>{}; pair=(x,y):not same((x,y));"
      representation <- oneSource (Probe.probeSnapshot "variable-disequality" source "pair")
      let restored = "restored=" ++ representation ++ ";"
      expect restored "({(3,3)=>7})(restored)" []
      expect restored "({(3,5)=>7})(restored)" ["7"]
    it "complements a disjunction without excluding crossed pairs" $ do
      let source = "x=free; y=free; forbidden={(1,10)=>{};(2,20)=>{}}; pair=(x,y):not forbidden((x,y));"
      representation <- oneSource (Probe.probeSnapshot "joint-complement" source "pair")
      let restored = "restored=" ++ representation ++ ";"
      expect restored "({(1,10)=>7;(2,20)=>7})(restored)" []
      expect restored "({(1,20)=>7;(2,10)=>7})(restored)" ["7"]
  describe "partial and complete product contexts" $ do
    it "retains a partial indexed relation when one field fails" $
      expect "x = 3; finite = {1=>10; 2=>20};" "(x, finite(x))" ["{(0 => 3)}"]
    it "eliminates a complete product when one field fails" $
      expect "x = 3; finite = {1=>10; 2=>20};" "[x, finite(x)]" []
    it "retains correlations while a complete product narrows its parameter" $ do
      let source = "x = free; finite = {1=>10; 2=>20}; pair = [x, finite(x)];"
      representations <- sources (Probe.probeSnapshot "complete" source "pair")
      let restored = "restored = ...{" ++ List.intercalate ";" representations ++ "};"
      expect restored "({(1,10)=>1; (2,20)=>2})(restored)" ["1", "2"]
      expect restored "({(1,20)=>1; (2,10)=>2})(restored)" []
  describe "correlated existence across product fields" $ do
    it "cannot combine witnesses from incompatible field contexts" $
      expect "x = free; first = {1=>10}; second = {2=>20};" "[first(x), second(x)]" []
    it "preserves the empty partial array outside both field domains" $ do
      let source = "x = free; first = {1=>10}; second = {2=>20}; partial = (first(x), second(x));"
      representation <- oneSource (Probe.probeSnapshot "partial-absence" source "x : ({{}=>7})(partial)")
      let restored = "restored=" ++ representation ++ ";"
      expect restored "({1=>7;2=>7})(restored)" []
      expect restored "({3=>7})(restored)" ["7"]
  describe "set equality under refinement" $ do
    it "allows refinement to collapse duplicate cloud members" $
      expect "x=free; same=(?a,a)=>a;" "x : same(({x;1},{1}))" ["1"]
    it "preserves the same duplicate-collapse solutions in reverse order" $
      expect "x=free; same=(?a,a)=>a;" "x : same(({1},{x;1}))" ["1"]
    it "allows refinement to collapse duplicate associations" $
      expect "x=free; same=(?a,a)=>a;" "x : same(({0=>x;0=>1},{0=>1}))" ["1"]
    it "treats conditional member equality symmetrically" $ do
      let source = "x=free; f={1=>10}; same=(?a,a)=>a;"
      left <- oneSource (Probe.probeSnapshot "conditional-left" source "same(((x,f(x)),(x,)))")
      right <- oneSource (Probe.probeSnapshot "conditional-right" source "same(((x,),(x,f(x))))")
      expect ("restored=" ++ left ++ ";") "({(1,)=>7})(restored)" []
      expect ("restored=" ++ right ++ ";") "({(1,)=>7})(restored)" []
      expect ("restored=" ++ left ++ ";") "({(2,)=>7})(restored)" ["7"]
      expect ("restored=" ++ right ++ ";") "({(2,)=>7})(restored)" ["7"]
  describe "captures inside module-producing closures" $ do
    it "retains enclosing values used by a returned module" $ do
      let source = "make=?a=>(?ignored=>module M{value=a;}); f=make(7);"
      representation <- oneSource (Probe.probeSnapshot "module-capture" source "f")
      let restored = "restored=" ++ representation ++ ";"
      expect restored "restored(0)(\"value\")" ["7"]
      stableSource source "f"
  describe "precipitating constrained clouds" $ do
    it "retains the cloud constraint on every precipitated alternative" $ do
      let source = "x=free; f={1=>10}; c={3;5}:not f(x);"
      representation <- oneSource (Probe.probeSnapshot "constrained-cloud" source "(x,...c)")
      let restored = "restored=" ++ representation ++ ";"
      expect restored "({{0=>1;1=>3;1=>5}=>7})(restored)" []
      expect restored "({{0=>2;1=>3;1=>5}=>7})(restored)" ["7"]
      stableSource source "(x,...c)"
  describe "canonical conditional contexts" $ do
    it "does not accumulate guards on conditional tuple fields" $
      stableSource "x=free; same=(?a,a)=>a;" "(same((x,3)),same((x,5)))"
    it "normalizes inherited guards in both equality orientations" $ do
      let source = "x=free; same=(?a,a)=>a; f={1=>10};"
      stableSource source "same(((x,),(x,f(x))))"
      stableSource source "same(((x,f(x)),(x,)))"
    it "specializes conditional members against each required world" $ do
      let source = "x=free; domain={1=>{};2=>{}}; required=domain(x); f={1=>10}; g={2=>20};"
      representations <- sources (Probe.probeSnapshot "required-members" source "(x,f(x),g(x))")
      let restored = "restored=...{" ++ List.intercalate ";" representations ++ "};"
      expect restored "({{0=>1;1=>10}=>7;{0=>2;2=>20}=>7})(restored)" ["7"]
      expect restored "({{0=>1;1=>10;2=>20}=>7})(restored)" []
      stableSources source "(x,f(x),g(x))"
    it "retains conditional negative members through reconstruction" $ do
      let source = "x=free; f={1=>10};"
      stableSource source "(f(x), 20 : not f(x))"
  describe "fresh declarations after context branching" $ do
    it "shares one new logical variable across earlier context alternatives" $ do
      let source = "x=free; finite={1=>{};2=>{}}; required=finite(x); y=free; pairs=(x,y);"
      representation <- oneSource (Probe.probeSnapshot "branch-free" source "pairs")
      let restored = "pairs=" ++ representation ++ "; first=(1,?a)=>a; second=(2,?b)=>b; same=(?v,v)=>v; selected=first(pairs); required=same((selected,3));"
      expect restored "second(pairs)" ["3"]
  describe "association-local constraint scope" $ do
    it "retains introduced parameters in a whole-association guard" $ do
      let source = "f = (?x => x) : not ({3=>{}})(x);"
      expect source "f(3)" []
      expect source "f(5)" ["5"]
    it "propagates a guarded input pattern's refinements" $
      expect "same=(?a,a)=>a; f=(?x : same((x,3)))=>x; y=free;" "f(y)" ["3"]
  describe "predicate-produced leaf equations" $ do
    let prefix = "x=free;y=free;eq=?v=>v=>{};"
        guarded = "argument=y:eq x 3:eq y 3;"
    mapM_ (\(label, call) -> do
      let source = prefix ++ guarded ++ "required=" ++ call ++ ";"
      mapM_ (\(purpose, query, outputs) -> it (label ++ ": " ++ purpose) $
        expect source query outputs)
        [ ("does not promote ambient assignments", "eq x 5:eq y 5", ["{}"])
        , ("retains the independently required alias", "eq x 5:eq y 6", [])
        , ("keeps argument availability local", "argument:eq x 5:eq y 5", [])
        , ("keeps result availability local", "required:eq x 5:eq y 5", [])
        , ("retains the original applicable world", "required:eq x 3:eq y 3", ["{}"])
        ]
      it (label ++ ": reconstructs the independent alias without ambient pins") $ do
        saved <- oneSource (Probe.probeSnapshot "predicate-alias-source" source "(x,y)")
        let restored = "pair=" ++ saved ++ ";x=pair(0);y=pair(1);eq=?v=>v=>{};"
        expect restored "eq x 5:eq y 5" ["{}"]
        expect restored "eq x 5:eq y 6" []
        stableSource source "(x,y)")
      [("plain argument first", "eq x argument"), ("guarded argument first", "eq argument x")]
    it "does not turn reflexivity into the ambient assignment" $
      expect (prefix ++ "argument=x:eq x 3;required=eq x argument;") "eq x 5" ["{}"]
    it "does not promote an ambient text domain into a required alias" $
      expect (prefix ++ "argument=y:eq x \"ambient\":eq y \"ambient\";required=eq x argument;")
        "eq x 5:eq y 5" ["{}"]
    it "still retains a genuinely required literal assignment" $ do
      let source = prefix ++ "required=eq x 3;"
      expect source "eq x 3" ["{}"]
      expect source "eq x 5" []
  describe "required matching across alternatives and captures" $ do
    it "keeps the successful table correspondence in either discovery order" $ do
      let prefix = "x=free;r={1=>10;2=>20};"
      mapM_ (\declarations -> do
        expect (prefix ++ declarations) "x" ["2"]
        expect (prefix ++ declarations) "required" ["20"])
        ["required=r x;selected=(2=>{})(x);", "selected=(2=>{})(x);required=r x;"]
    it "preserves required table worlds through wrappers and joint reconstruction" $ do
      let prefix = "x=free;r={1=>10;2=>20};"
      mapM_ (\body -> do
        let source = prefix ++ "required=" ++ body ++ ";selected=(2=>{})(x);"
        expect source "x" ["2"]
        expect source "required" ["20"]
        saved <- oneSource (Probe.probeSnapshot "required-world-source" source "(x,required)")
        let restored = "pair=" ++ saved ++ ";"
        expect restored "pair(0)" ["2"]
        expect restored "pair(1)" ["20"])
        ["(?value=>value)(r x)", "let { value=r x; } in value"]
    it "does not cross function and argument worlds in a higher-order application" $ do
      let source = "eq=?v=>v=>{};x=free;finite={1=>{};2=>{}};required=finite x;identity=?v=>v;" ++
            "f=...{({1=>10;2=>999}):eq x 1;({1=>999;2=>20}):eq x 2};"
      expect source "(identity f)(x)" ["10","20"]
    it "keeps a callee guard dormant before any required call" $
      expect "eq=?v=>v=>{};x=free;g=(1=>7):eq x 3;" "eq x 5" ["{}"]
    it "activates a callee guard after an applicable required match" $ do
      let source = "eq=?v=>v=>{};x=free;g=(1=>7):eq x 3;required=g 1;"
      expect source "x" ["3"]
      expect source "required" ["7"]
    it "does not activate a callee guard after a fixed nonmatching input" $
      expect "eq=?v=>v=>{};x=free;g=(1=>7):eq x 3;required=g 2;" "eq x 5" ["{}"]
    it "keeps positive argument availability local through a captured closure" $ do
      let source = "eq=?v=>v=>{};x=free;argument=99:eq x 3;" ++
            "value=((?v=>?ignored=>v) argument) 0;"
      expect source "eq x 5" ["{}"]
      expect source "value:eq x 5" []
      expect source "value:eq x 3" ["99"]
    it "preserves positive argument ownership through joint reconstruction" $ do
      let source = "eq=?v=>v=>{};x=free;argument=99:eq x 3;" ++
            "value=((?v=>?ignored=>v) argument) 0;"
      saved <- oneSource (Probe.probeSnapshot "positive-argument-source" source "(x,value)")
      let restored = "pair=" ++ saved ++ ";x=pair(0);value=pair(1);eq=?v=>v=>{};"
      expect restored "eq x 5" ["{}"]
      expect restored "value:eq x 5" []
      expect restored "value:eq x 3" ["99"]
      stableSource source "(x,value)"
    it "erases only a refuted positive-guard contribution after reconstruction" $ do
      let source = "eq=?v=>v=>{};x=free;value={99:eq x 3;123};"
      saved <- oneSource (Probe.probeSnapshot "positive-cloud-source" source "(x,value)")
      let restored = "pair=" ++ saved ++ ";x=pair(0);value=pair(1);eq=?v=>v=>{};"
      mapM_ (\program -> do
        expect program "value:eq x 5" ["{123}"]
        expect program "eq x 5" ["{}"])
        [source,restored]
      stableSource source "value:eq x 5"
    it "retains the selected cloud member's callee guard" $
      expect "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)))};required=r 1;" "eq x 9" []
    it "retains an allowed output under a selected cloud member's callee guard" $
      expect "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)))};required=r 1;" "eq x 8" ["8"]
    it "keeps a negative member guard dormant before a required call" $ do
      let source = "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)))};"
      expect source "eq x 9" ["9"]
    it "does not activate a mismatching negative member guard" $ do
      let source = "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)))};required=r 2;independent=99;"
      expect source "eq x 9" ["9"]
      expect source "required" []
      expect source "independent" ["99"]
    it "does not let a mismatching unguarded sibling neutralize a selected negative guard" $ do
      let source = "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)));2=>8};required=r 1;"
      expect source "eq x 9" []
      expect source "eq x 8" ["8"]
    it "keeps a negative guarded argument local when the callee ignores it" $ do
      let source = "x=free;eq=?v=>v=>v;argument=99:not((9=>{})(x));required=(?ignored=>7) argument;"
      expect source "eq x 9" ["9"]
      expect source "required:eq x 9" []
      expect source "required:eq x 8" ["7"]
    it "keeps an ordinary negative output guard contribution-local" $ do
      let source = "x=free;eq=?v=>v=>v;r={1=>(7:not((9=>{})(x)))};required=r 1;"
      expect source "eq x 9" ["9"]
      expect source "required:eq x 9" []
      expect source "required:eq x 8" ["7"]
    mapM_ (\(label,forward) -> it ("transports a selected negative guard through " ++ label) $ do
      let source = "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)))};" ++
            "g=" ++ forward ++ ";required=g 1;independent=99;"
      expect source "eq x 9" []
      expect source "eq x 8" ["8"]
      expect source "independent" ["99"])
      [("an alias", "r"), ("an identity call", "(?v=>v) r")]
    mapM_ (\(label,condition) -> it ("preserves both variable identities in a selected negative " ++ label) $ do
      let source = "x=free;y=free;eq=?v=>v=>v;r={((1=>7):not(" ++ condition ++ "))};required=r 1;"
      expect source "eq x 3:eq y 3" []
      expect source "eq x 3:eq y 5" ["3"]
      expect source "eq y 3:eq x 5" ["3"])
      [("equality guard", "eq x y"), ("leaf comparison guard", "(x=>{}) y")]
    it "does not certify an unconditional comparison when its output is a free variable" $ do
      let source = "x=free;z=free;eq=?v=>v=>v;r={((1=>7):not((9=>z) x))};required=r 1;"
      expect source "eq x 9" ["9"]
      expect source "required:eq x 8" ["7"]
    it "keeps an ambiently simplified negative guard paired with its branch support" $ do
      let source = "x=free;y=free;eq=?v=>v=>{};r={" ++
            "let{pin=eq y 3;}in((1=>7):not(eq x y));(1=>8):eq y 5};required=r 1;"
      expect source "required:eq y 5:eq x 3" ["8"]
      expect source "required:eq y 3:eq x 3" []
      expect source "required:eq y 3:eq x 4" ["7"]
    it "activates a dormant cloud member's guard after joint reconstruction" $ do
      saved <- oneSource (Probe.probeSnapshot "guarded-member-source"
        "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)))};" "(x,r)")
      let restored = "pair=" ++ saved ++ ";x=pair(0);r=pair(1);eq=?v=>v=>v;required=r 1;"
      expect restored "eq x 9" []
      expect restored "eq x 8" ["8"]
    it "preserves canonical source for a dormant guarded member and its capture" $ do
      saved <- oneSource (Probe.probeSnapshot "guarded-member-source"
        "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)))};" "(x,r)")
      savedAgain <- oneSource (Probe.probeSnapshot "guarded-member-source" ("pair=" ++ saved ++ ";") "pair")
      savedAgain `shouldBe` saved
    it "preserves an independent unguarded callable sibling" $ do
      let source = "x=free;eq=?v=>v=>v;r={((1=>7):not((9=>{})(x)));1=>8};required=r 1;"
      expect source "eq x 9" ["9"]
      expect source "required:eq x 9" ["8"]
    it "retains output exclusions through an alias in either declaration order" $ do
      let prefix = "eq=?value=>value=>value;output=free;relation={1=>output;2=>7};"
          restriction = "restricted=relation:not((?f=>f(?input)=>input) relation 9);required=restricted 1;"
      mapM_ (\body -> do
        let source = prefix ++ body
        expect source "eq alias 9" []
        expect source "eq output 9" []
        expect source "eq alias 8" ["8"])
        ["alias=output;" ++ restriction, restriction ++ "alias=output;"]
  describe "positive guarded callee transport" $ do
    let prefix = "eq=?v=>v=>{};x=free;guarded=(1=>7):eq x 3;"
    mapM_ (\(label,expression) ->
      it ("activates the selected callee through " ++ label) $ do
        let source = prefix ++ "g=" ++ expression ++ ";required=g 1;"
        expect source "x" ["3"]
        expect source "required" ["7"])
      [("identity", "(?v=>v) guarded"), ("local binding", "let {local=guarded;} in local")]
    it "does not make an independent positive-guard cloud sibling conditional" $ do
      let source = prefix ++ "g={guarded;1=>8};required=g 1;"
      expect source "eq x 5" ["{}"]
      expect source "required:eq x 5" ["8"]
    it "retains positive callee activation through joint source reconstruction" $ do
      saved <- oneSource (Probe.probeSnapshot "positive-callee-source" prefix "(x,guarded)")
      let source = "pair=" ++ saved ++ ";x=pair(0);g=pair(1);required=g 1;"
      expect source "x" ["3"]
      expect source "required" ["7"]
      stableSource prefix "(x,guarded)"
    it "retains alternative guard proofs without requiring them together" $ do
      let source = "eq=?v=>v=>{};x=free;y=free;" ++
            "g=(1=>7):...{eq x 3;eq y 4};required=g 1;selected=eq x 5;"
      expect source "x" ["5"]
      expect source "y" ["4"]
      expect source "required" ["7"]
    it "activates an applicable callee guard before its output finishes" $ do
      let source = prefix ++ "h=free;g=(?ignored=>h 5):eq x 3;required=g 0;"
      expectConstrained source "x"
      expect source "x:eq x 5" []
      expect source "x:((5=>7)=>{})(h)" ["3"]
      expect source "required:((5=>7)=>{})(h)" ["7"]
    it "does not promote an ordinary output guard to whole-rule ownership" $ do
      let source = prefix ++ "h=5=>7;g=?ignored=>(h 5:eq x 3);required=g 0;"
      expect source "eq x 5" ["{}"]
      expect source "required:eq x 5" []
    it "activates a whole-rule guard relating its parameter to a capture" $ do
      let source = prefix ++ "h=free;g=(?n=>h n):eq n x;required=g 0;"
      expectConstrained source "x"
      expect source "x:eq x 1" []
      expect source "x:((0=>7)=>{})(h)" ["0"]
      expect source "required:((0=>7)=>{})(h)" ["7"]
    it "retains whole-rule guard origin through joint reconstruction before output completion" $ do
      let source = prefix ++ "h=free;g=(?ignored=>h 5):eq x 3;"
      saved <- oneSource (Probe.probeSnapshot "whole-rule-guard-source" source "(x,g,h)")
      let restored = "pair=" ++ saved ++ ";x=pair(0);g=pair(1);h=pair(2);required=g 0;"
      expectConstrained restored "x"
      expect restored "x:((?v=>v=>{}) x 5)" []
      expect restored "x:((5=>7)=>{})(h)" ["3"]
      expect restored "required:((5=>7)=>{})(h)" ["7"]
      stableSource source "(x,g,h)"
    it "binds whole-rule guard parameters before testing a stopped output" $ do
      let source = "eq=?v=>v=>{};h=free;g=(?n=>h n):eq n 3;"
      expect source "g 5" []
      expect source "(g 3):((3=>7)=>{})(h)" ["7"]
      stableSource source "(h,g)"
    it "defers whole-rule conditions until nested input parameters exist" $ do
      let source = "eq=?v=>v=>{};g=(?outer=>?inner=>inner):eq inner 3;"
      expect source "g 0 3" ["3"]
      expect source "g 0 5" []
      stableSource source "g 0"
    it "reconstructs whole-rule applicability after a reduction-budget stop" $ do
      let source = "eq=?v=>v=>{};x=free;h=free;g=(?n=>h n):eq x 3;"
          report = Probe.probeReport (Probe.defaultOptions { Probe.reductionLimit = 180 })
            "whole-rule-budget" source "g 0"
      saved <- case Probe.reportResult report of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable stopped whole-rule work; got " ++ show other)
      let restored = source ++ "required=" ++ saved ++ ";"
      expectConstrained restored "x"
      expect restored "x:eq x 5" []
      expect restored "required:((0=>7)=>{})(h)" ["7"]
    it "matches a closed whole-rule guarded relation key against itself" $
      expect "key=(?v=>v):{};table=key=>7;" "table key" ["7"]
    mapM_ (\query -> it ("does not refute neutral guard equivalence from origin alone: " ++ query) $ do
      let source = "eq=?v=>v=>{};a=(?p=>p):{};b=?p=>(p:{});"
      case Probe.probe "neutral-guard-comparison" source query of
        Probe.Success outputs -> mapM outputSource outputs >>= (`shouldBe` ["{}"])
        Probe.Stopped (Probe.Reusable _) _ -> pure ()
        other -> fail ("expected equality or reusable comparison work; got " ++ show other))
      ["eq a b", "eq {a} {b}"]
    it "retains reusable work for a nontrivial guard-origin comparison" $ do
      let source = "eq=?v=>v=>{};a=(?p=>p):not ((3=>{}) p);b=?p=>(p:not ((3=>{}) p));"
      case Probe.probe "guard-origin-residual" source "eq a b" of
        Probe.Success outputs -> mapM outputSource outputs >>= (`shouldBe` ["{}"])
        Probe.Stopped (Probe.Reusable _) _ -> pure ()
        other -> fail ("expected equality or reusable comparison work; got " ++ show other)
    it "retains a guard while construction of its callable target is stopped" $ do
      let source = prefix ++ "h=free;g=(h 0):eq x 3;required=g 1;" ++
            "selected=((0=>(1=>7))=>{})(h);"
      expect source "x" ["3"]
      expect source "required" ["7"]
    it "refutes late guard evidence with its original pending support" $ do
      let source = prefix ++ "h=free;g=(h 0):eq x 3;required=g 1;" ++
            "selected=((0=>(1=>7))=>{})(h);" ++
            "contradiction=((0=>(1=>8))=>{})(h);independent=99;"
      expect source "h" []
      expect source "required" []
      expect source "x" []
      expect source "independent" ["99"]
    it "reconstructs a callee with multiple positive guard equations stably" $ do
      let source = "eq=?v=>v=>{};x=free;y=free;g=((1=>7):eq x 3):eq y 4;"
      saved <- oneSource (Probe.probeSnapshot "positive-multiple-source" source "(x,y,g)")
      let restored = "triple=" ++ saved ++ ";x=triple(0);y=triple(1);g=triple(2);required=g 1;"
      expect restored "x" ["3"]
      expect restored "y" ["4"]
      expect restored "required" ["7"]
      stableSource source "(x,y,g)"
    it "requires the positive conditions of a value explicitly used as a guard" $ do
      let source = "eq=?v=>v=>{};x=free;y=free;" ++
            "condition=(eq x 3):eq y 4;g=(1=>7):condition;required=g 1;"
      expect source "x" ["3"]
      expect source "y" ["4"]
      expect source "required" ["7"]
    it "freshens positive callee guard evidence with its imported context" $ do
      let source = "M=module M{x=free;eq=?v=>v=>{};g=(1=>7):eq x 3;};" ++
            "A=module A{left=import M;right=import M;required=left.g 1;};"
      expect source "A.left.x" ["3"]
      expect source "((?v=>v=>{}) A.right.x 5)" ["{}"]
      expect source "A.required" ["7"]
  describe "constraint process protocol" $ do
    it "executes inline converse exclusions without a prelude through the CLI" $ do
      source <- fixture "output-exclusions"
      mapM_ (\(query,result) -> do
        (code, output, errors) <- Process.readProcessWithExitCode "exfol-next"
          ["probe", "test/next-constraints/output-exclusions.exfol", query] ""
        code `shouldBe` Exit.ExitSuccess
        errors `shouldBe` ""
        let expected = Probe.probeReport Probe.defaultOptions "test/next-constraints/output-exclusions.exfol" source query
        Probe.reportResult expected `shouldBe` result
        output `shouldBe` Probe.renderReportJSON expected ++ "\n")
        [("eq output 9", Probe.NoOutputs), ("eq output 8", Probe.Success [Probe.Reusable "8"])]

    it "preserves an independent binding after a contradiction through the CLI" $ do
      (code, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-constraints/dependency-scope.exfol", "seven"] ""
      code `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      source <- fixture "dependency-scope"
      let expected = Probe.probeReport Probe.defaultOptions "test/next-constraints/dependency-scope.exfol" source "seven"
      Probe.reportResult expected `shouldBe` Probe.Success [Probe.Reusable "7"]
      output `shouldBe` Probe.renderReportJSON expected ++ "\n"
      output `shouldSatisfy` List.isInfixOf "binding_refuted"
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
sources (Probe.Constrained outputs) = mapM outputSource outputs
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

-- Ground observations compare complete output sets while retaining informative
-- Hspec expected/actual failures for every individual source/query case.
expect :: String -> String -> [String] -> IO ()
expect source query expected = case Probe.probe "constraint-regression" source query of
  Probe.NoOutputs -> expected `shouldBe` []
  Probe.Success outputs -> do
    _ <- mapM outputSource outputs
    actual <- groundObservation source query
    List.sort (List.nub actual) `shouldBe` List.sort (List.nub expected)
  other -> fail ("expected ground outputs " ++ show expected ++ "; got " ++ show other)

-- Observe current ground payloads through the closed reconstruction API. Ordinary
-- probe source is scope-relative and may correctly retain named dependencies;
-- source-fidelity tests below continue to consume that source in its original scope.
groundObservation :: String -> String -> IO [String]
groundObservation source query = case Probe.probeSnapshot "ground-snapshot" source query of
  Probe.Success outputs -> do
    closed <- mapM outputSource outputs
    concat <$> mapM observe closed
  other -> fail ("ground observation was incomplete: " ++ show other)
  where
    observe closed = case Probe.probe "closed-ground-observation" "" closed of
      Probe.Success outputs -> mapM outputSource outputs
      other -> fail ("successful ground value did not close: " ++ show other)

-- A concrete payload may still depend on an unresolved required callable.
-- Preserve that support instead of requiring an unconditional ground answer.
expectConstrained :: String -> String -> IO ()
expectConstrained source query = case Probe.probe "guard-support" source query of
  Probe.Constrained outputs -> outputs `shouldSatisfy` (not . null)
  other -> fail ("expected a successful constrained solution; got " ++ show other)

-- Check immediate canonical stability, then repeat once more to catch guard growth.
stableSource :: String -> String -> IO ()
stableSource source query = do
  first <- oneSource (Probe.probe "canonical-context" source query)
  second <- oneSource (Probe.probe "canonical-context" source first)
  second `shouldBe` first
  third <- oneSource (Probe.probe "canonical-context" source second)
  third `shouldBe` second

stableSources :: String -> String -> IO ()
stableSources source query = do
  first <- sources (Probe.probe "canonical-alternatives" source query)
  second <- sources (Probe.probe "canonical-alternatives"
    source ("...{" ++ List.intercalate ";" first ++ "}"))
  List.sort second `shouldBe` List.sort first

-- Neither public entry returns the hidden identity until called. Whole-value
-- snapshots preserve internal sharing; ordinary probes also preserve sharing
-- with the original extraction scope.
hiddenPairSource :: String
hiddenPairSource = "pair=let{hidden=free;}in{\"left\"=>(?ignored=>hidden);\"right\"=>(?ignored=>hidden)};" ++
  "eq=?v=>v=>{};independent=99;"

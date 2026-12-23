-- | Required acceptance: suspended application retains callee restrictions.
-- Missing capabilities fail normally; suspension is not a replacement for a
-- contradiction the core can already prove.
-- Snapshot probes below check concrete domains or deliberately restore a closed
-- artifact without its original lexical scope; CLI checks retain scoped probing.
module Main (main) where

import qualified Exfol.Next.Probe as Probe
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (describe, expectationFailure, hspec, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "unknown callable narrowing acceptance" $ do
    it "retains usable source for an otherwise unconstrained call" $
      Probe.probeSnapshot "open-call" "" "free 5" `shouldSatisfy` reusableSuspension
    it "rejects an atomic solution for a callee used by a suspended call" $ do
      source <- readFile fixture
      Probe.probeSnapshot "callee-refinement" source "eq f 5" `shouldBe` Probe.NoOutputs
    it "eliminates dependent suspended work under an incompatible callee refinement" $ do
      let prefix = "eq=?v=>v=>v;f=free;independent=99;"
      mapM_ (\body -> do
        let constrained = prefix ++ body
        Probe.probeSnapshot "callee-contradiction" constrained "foo" `shouldBe` Probe.NoOutputs
        Probe.probeSnapshot "callee-kind-contradiction" constrained "eq f 5" `shouldBe` Probe.NoOutputs
        Probe.probeSnapshot "independent-survival" constrained "independent"
          `shouldBe` Probe.Success [Probe.Reusable "99"])
        ["foo=f 5;incompatible=eq f 5;", "incompatible=eq f 5;foo=f 5;"]
    it "allows the suspended result itself to be an atom" $ do
      source <- readFile fixture
      Probe.probeSnapshot "result-refinement" source "eq foo 5" `shouldSatisfy` reusableSuspension
      let witness = "eq=?v=>v=>v;f=5=>5;foo=f 5;"
      Probe.probeSnapshot "result-witness" witness "eq foo 5"
        `shouldBe` Probe.Success [Probe.Reusable "5"]
    it "resumes the call after a compatible relation refinement in either order" $ do
      let prefix = "eq=?v=>v=>v;f=free;"
      mapM_ (\body -> Probe.probeSnapshot "compatible-refinement" (prefix ++ body) "foo"
        `shouldBe` Probe.Success [Probe.Reusable "7"])
        ["foo=f 5;required=eq f (5=>7);", "required=eq f (5=>7);foo=f 5;"]
    it "reconstructs the shared callee restriction with its suspended result" $ do
      source <- readFile fixture
      reconstructed <- case Probe.probeSnapshot "joint-call" source "(f,foo)" of
        Probe.Stopped (Probe.Reusable value) _ -> pure value
        other -> expectationFailure ("expected reusable joint suspension, got " ++ show other) >> pure ""
      Probe.probeSnapshot "restored-callee" ("joint=" ++ reconstructed ++ ";eq=?v=>v=>v;")
        "eq (joint 0) 5" `shouldBe` Probe.NoOutputs
    it "keeps an existing constrained callee successful while only its lookup is stopped" $ do
      source <- readFile fixture
      Probe.probeSnapshot "existing-callee" source "f" `shouldSatisfy` existingValue
      Probe.probeSnapshot "pending-call" source "foo" `shouldSatisfy` reusableSuspension
    it "does not negate the existence of a constrained callee" $ do
      source <- readFile fixture
      Probe.probeSnapshot "existing-callee-complement" source "not f" `shouldBe` Probe.NoOutputs
    it "does not use a callee's existence to discharge an unrelated variable's condition" $ do
      let source = "f=free;other=free;pending=f 5;"
      Probe.probeSnapshot "unrelated-existence-complement" source "not (7:other)"
        `shouldSatisfy` reusableSuspension
    it "retains refinable negative lookup work and stable reconstructed source" $ do
      source <- readFile fixture
      let result = Probe.probeSnapshot "negative-lookup" source "not (f 5)"
      result `shouldSatisfy` reusableSuspension
      rendered <- reusableSource result
      again <- reusableSource (Probe.probeSnapshot "negative-lookup-round-trip" ("negative=" ++ rendered ++ ";") "negative")
      again `shouldBe` rendered
      Probe.probeSnapshot "negative-lookup-empty-callee" (source ++ "required=eq f {};") "not (f 5)"
        `shouldBe` Probe.Success [Probe.Reusable "{}"]
      Probe.probeSnapshot "negative-lookup-defined-callee" (source ++ "required=eq f (5=>7);") "not (f 5)"
        `shouldBe` Probe.NoOutputs
    it "retains shared callee identity across a reconstructed negative lookup" $ do
      source <- readFile fixture
      rendered <- reusableSource (Probe.probeSnapshot "joint-negative-lookup" source "(f,not(f 5))")
      let restored = "eq=?v=>v=>v;joint=" ++ rendered ++ ";"
      Probe.probeSnapshot "negative-callee-atomic-exclusion" restored "eq (joint 0) 5"
        `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "negative-callee-empty-refinement" restored "(joint 1) : eq (joint 0) {}"
        `shouldSatisfy` existingValue
    it "preserves the restriction when the callee alone is extracted and reconstructed" $ do
      source <- readFile fixture
      rendered <- reusableSource (Probe.probeSnapshot "callee-source" source "f")
      let restored = "restored=" ++ rendered ++ ";eq=?v=>v=>v;"
      Probe.probeSnapshot "restored-callee-alone" restored "eq restored 5" `shouldBe` Probe.NoOutputs
      again <- reusableSource (Probe.probeSnapshot "callee-source-again" restored "restored")
      again `shouldBe` rendered
    it "does not infer a callee requirement from an eliminated guard target" $ do
      let source = "eq=?v=>v=>v;f=free;ignored=(f 5):...{};"
      Probe.probeSnapshot "unreached-call" source "eq f 5" `shouldBe` Probe.Success [Probe.Reusable "5"]
    it "does not infer a callee requirement when its argument has no results" $ do
      let source = "eq=?v=>v=>v;f=free;foo=f (...{});"
      Probe.probeSnapshot "absent-argument" source "foo" `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "unattempted-call" source "eq f 5" `shouldBe` Probe.Success [Probe.Reusable "5"]
    it "does not propagate a positive callee requirement out of negation" $ do
      Probe.probeSnapshot "negated-atomic-call" "" "not (5 5)"
        `shouldBe` Probe.Success [Probe.Reusable "{}"]
      mapM_ (\(expression, expected) -> do
        let source = "eq=?v=>v=>v;f=free;foo=" ++ expression ++ ";required=eq f 5;"
        Probe.probeSnapshot "negated-call-callee" source "eq f 5"
          `shouldBe` Probe.Success [Probe.Reusable "5"]
        Probe.probeSnapshot "negated-call-result" source "foo"
          `shouldBe` Probe.Success [Probe.Reusable expected])
        [("not (f 5)", "{}"), ("7 : not (f 5)", "7")]
    mapM_ (\expression ->
      it ("keeps a binding's guard local through " ++ expression) $ do
        let prefix = "eq=?v=>v=>v;f=free;domain=eq f ...{{};5=>7};"
            binding = "value=" ++ expression ++ ";"
            source = prefix ++ binding
        Probe.probeSnapshot "guard-local-empty-world" source "eq f {}"
          `shouldBe` Probe.Success [Probe.Reusable "{}"]
        Probe.probeSnapshot "guard-local-defined-world" source "eq f (5=>7)"
          `shouldBe` Probe.Success [Probe.Reusable "(5 => 7)"]
        Probe.probeSnapshot "required-guard-incompatible" source "value : eq f (5=>7)"
          `shouldBe` Probe.NoOutputs
        Probe.probeSnapshot "required-guard-compatible" source "value : eq f {}"
          `shouldSatisfy` existingValue
        let required = "required=eq f {};"
        mapM_ (\ordered -> do
          Probe.probeSnapshot "independently-required-empty-world" ordered "eq f {}"
            `shouldBe` Probe.Success [Probe.Reusable "{}"]
          Probe.probeSnapshot "independently-required-excludes-defined-world" ordered "eq f (5=>7)"
            `shouldBe` Probe.NoOutputs)
          [prefix ++ required ++ binding, source ++ required])
      [ "99:not(f 5)"
      , "let {local=99;} in local:not(f 5)"
      , "(?v=>v) (99:not(f 5))"
      , "...{99:not(f 5)}"
      , "((?v=>?ignored=>v) (99:not(f 5))) 0"
      ]
    it "preserves independently required captured matches beside a local guard" $ do
      let prefix = "eq=?v=>v=>v;f=free;domain=eq f ...{{};5=>7};"
          guarded = "value=(?v=>v) (99:not(f 5));"
          required = "required=(?ignored=>eq f {}) 0;"
      mapM_ (\source -> do
        Probe.probeSnapshot "captured-required-empty-world" source "eq f {}"
          `shouldBe` Probe.Success [Probe.Reusable "{}"]
        Probe.probeSnapshot "captured-required-excludes-defined-world" source "eq f (5=>7)"
          `shouldBe` Probe.NoOutputs)
        [prefix ++ guarded ++ required, prefix ++ required ++ guarded]
    it "keeps a partial tuple member's guard away from independent members" $ do
      let source = "eq=?v=>v=>v;f=free;domain=eq f ...{{};5=>7};pair=(99:not(f 5),123);"
      Probe.probeSnapshot "partial-tuple-guard-world" source "eq f (5=>7)"
        `shouldBe` Probe.Success [Probe.Reusable "(5 => 7)"]
      Probe.probeSnapshot "partial-tuple-independent-member" source "(pair 1) : eq f (5=>7)"
        `shouldBe` Probe.Success [Probe.Reusable "123"]
      Probe.probeSnapshot "partial-tuple-dependent-member" source "(pair 0) : eq f (5=>7)"
        `shouldBe` Probe.NoOutputs
    it "permits a cloud callee with both atomic and applicable association members" $ do
      let source = "eq=?v=>v=>v;f=free;foo=f 5;required=eq f {8;5=>7};"
      Probe.probeSnapshot "mixed-callee" source "foo" `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "keeps callable empty and nonmatching refinements while eliminating only their call result" $ do
      let prefix = "eq=?v=>v=>v;f=free;independent=99;"
      mapM_ (\(value, callFirst) -> do
        let required = "required=eq f " ++ value ++ ";"
            source = prefix ++ if callFirst
              then "foo=f 5;" ++ required
              else required ++ "foo=f 5;"
        Probe.probeSnapshot "callable-missing-input" source "foo" `shouldBe` Probe.NoOutputs
        Probe.probeSnapshot "callable-refinement-retained" source ("eq f " ++ value)
          `shouldBe` Probe.Success [Probe.Reusable value]
        Probe.probeSnapshot "callable-independent" source "independent"
          `shouldBe` Probe.Success [Probe.Reusable "99"])
        [(value, callFirst) | value <- ["{}", "(6 => 7)", "{5}"], callFirst <- [True, False]]
    it "retains restrictions and resumes two pending calls sharing a callee" $ do
      let prefix = "eq=?v=>v=>v;f=free;first=f 5;second=f 6;"
      Probe.probeSnapshot "two-calls-incompatible" prefix "eq f 5" `shouldBe` Probe.NoOutputs
      let source = prefix ++ "required=eq f {5=>7;6=>8};"
      Probe.probeSnapshot "two-calls-first" source "first" `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probeSnapshot "two-calls-second" source "second" `shouldBe` Probe.Success [Probe.Reusable "8"]
    it "retains both independent callee restrictions when their contexts are combined" $ do
      let source = "eq=?v=>v=>v;f=free;g=free;first=f 5;second=g 6;"
      rendered <- reusableSource (Probe.probeSnapshot "two-callee-contexts" source "(f,g)")
      let restored = "eq=?v=>v=>v;pair=" ++ rendered ++ ";"
      Probe.probeSnapshot "first-callee-context" restored "eq (pair 0) 5" `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "second-callee-context" restored "eq (pair 1) 6" `shouldBe` Probe.NoOutputs
    it "preserves captured restrictions without stopping the callable interface" $ do
      mapM_ (\holder -> do
        let prefix = "eq=?v=>v=>v;capture=?v=>?ignored=>v;f=free;foo=f 5;holder=" ++ holder ++ ";"
        Probe.probeSnapshot "captured-callee" prefix "eq (holder 0) 5" `shouldBe` Probe.NoOutputs
        rendered <- case Probe.probeSnapshot "captured-interface" prefix "holder" of
          Probe.Success [Probe.Reusable value] -> pure value
          Probe.Constrained [Probe.Reusable value] -> pure value
          other -> expectationFailure ("expected an existing callable interface, got " ++ show other) >> pure ""
        Probe.probeSnapshot "captured-callable-constraint" ("holder=" ++ rendered ++ ";eq=?v=>v=>v;")
          "eq (holder 0) 5" `shouldBe` Probe.NoOutputs)
        ["?ignored=>f", "capture f"]
    it "retains membership information established by a successful call" $ do
      let source = "eq=?v=>v=>v;f=free;domain=eq f ...{{};5=>7};foo=f 5;"
      Probe.probeSnapshot "successful-call" source "foo" `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probeSnapshot "successful-call-excludes-empty" source "eq f {}" `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "successful-call-callee" source "eq f (5=>7)"
        `shouldBe` Probe.Success [Probe.Reusable "(5 => 7)"]
    it "prunes an atomic callee alternative without losing a callable alternative with no matching input" $ do
      let source = "eq=?v=>v=>v;f=free;domain=eq f ...{5;{}};foo=f 5;"
      Probe.probeSnapshot "mixed-domain-missing-call" source "foo" `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "mixed-domain-empty-callee" source "eq f {}"
        `shouldBe` Probe.Success [Probe.Reusable "{}"]
      Probe.probeSnapshot "mixed-domain-atomic-callee" source "eq f 5" `shouldBe` Probe.NoOutputs
    it "freshens pending callee contexts independently across ordinary imports" $ do
      let prefix = "eq=?v=>v=>v;Template=module Pending{f=free;foo=f 5;};App=module Application{A=import Template;B=import Template;required=eq B.f (5=>8);"
          source = prefix ++ "};"
      Probe.probeSnapshot "imported-callee-restriction" source "eq App.A.f 5" `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "independent-import-result" source "App.B.foo" `shouldBe` Probe.Success [Probe.Reusable "8"]
      let refined = prefix ++ "other=eq A.f (5=>7);both=(A.foo,B.foo);};"
      Probe.probeSnapshot "two-import-results" refined "App.both"
        `shouldBe` Probe.Success [Probe.Reusable "{(0 => 7); (1 => 8)}"]
    it "does not impose one alternative's callee requirement on an independent successful alternative" $ do
      let source = "eq=?v=>v=>v;f=free;foo=...{f 5;7};"
      Probe.probeSnapshot "optional-call-callee" source "eq f 5" `shouldBe` Probe.Success [Probe.Reusable "5"]
      Probe.probeSnapshot "optional-call-result" (source ++ "required=eq f 5;") "foo"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "reports the callee contradiction through the CLI as absence, not refusal" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next" ["probe",fixture,"eq f 5"] ""
      code `shouldBe` Exit.ExitSuccess
      err `shouldBe` ""
      source <- readFile fixture
      let expected = Probe.probeReport Probe.defaultOptions fixture source "eq f 5"
      Probe.reportResult expected `shouldBe` Probe.NoOutputs
      out `shouldBe` Probe.renderReportJSON expected ++ "\n"

fixture :: FilePath
fixture = "test/next-callable/open-call.exfol"

reusableSuspension :: Probe.Result -> Bool
reusableSuspension (Probe.Stopped (Probe.Reusable _) _) = True
reusableSuspension _ = False

reusableSource :: Probe.Result -> IO String
reusableSource result = case result of
  Probe.Success [Probe.Reusable source] -> pure source
  Probe.Constrained [Probe.Reusable source] -> pure source
  Probe.Stopped (Probe.Reusable source) _ -> pure source
  other -> expectationFailure ("expected one reusable result, got " ++ show other) >> pure ""

existingValue :: Probe.Result -> Bool
existingValue (Probe.Success [Probe.Reusable _]) = True
existingValue (Probe.Constrained [Probe.Reusable _]) = True
existingValue _ = False

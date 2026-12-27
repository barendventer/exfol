-- | Reusable stopped work is not a successful symbolic value. These tests use
-- only shared language APIs and the actual command-line process.
-- Closed checkpoint tests explicitly request snapshots before restoring into an
-- empty scope or substituting their private unknowns. Same-scope module and
-- extraction-name hygiene checks keep ordinary scoped reconstruction.
module Main (main) where

import System.IO.Error (catchIOError, ioeGetErrorString)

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
  describe "guard existence with unfinished alternatives" $ do
    mapM_ (\condition -> it ("uses a known witness in " ++ condition) $
      Probe.probeSnapshot "known-guard-witness" "f=free;" ("7:" ++ condition)
        `shouldBe` Probe.Success [Probe.Reusable "7"])
      ["...{9;f(1)}", "...{f(1);9}", "...{{};f(1)}"]
    it "refutes a negative guard when a known witness already exists" $
      Probe.probeSnapshot "negative-known-witness" "f=free;" "7:not ...{9;f(1)}"
        `shouldBe` Probe.NoOutputs
    it "proves complete-product existence without completing field membership" $
      Probe.probeSnapshot "known-product-witness" "f=free;" "7:[...{9;f(1)},5]"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "does not invent a common product witness from incompatible field contexts" $ do
      let result = Probe.probeSnapshot "incompatible-product-witness" "x=free;f=free;"
            "7:[({1=>9})(x),({2=>9})(x),...{5;f(1)}]"
      -- This checks soundness, not completeness of joint absence proofs.
      -- Retaining reusable unfinished work is allowed; returning 7 is not.
      case result of
        Probe.NoOutputs -> pure ()
        Probe.Stopped (Probe.Reusable expression) _ -> stable expression
        other -> fail ("incompatible fields cannot establish existence; got " ++ show other)
    it "retains conditional witness worlds and unfinished alternatives in reusable source" $ do
      let source = "M=module Conditional{x=free;f=free;" ++
            "guarded=7:...{({3=>9})(x);f(1)};};"
      representation <- stoppedSource (Probe.probe "conditional-guard-witness" source "M")
      let restored = source ++ "Restored=" ++ representation ++ ";"
      again <- stoppedSource (Probe.probe "conditional-guard-witness" restored "Restored")
      again `shouldBe` representation
      let refine input relation = "Restored.guarded:[({" ++ input ++ "=>{}})(Restored.x),({" ++
            relation ++ "=>{}})(Restored.f)]"
      Probe.probeSnapshot "conditional-guard-witness" restored (refine "4" "{}")
        `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "conditional-guard-witness" restored (refine "3" "{}")
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probeSnapshot "conditional-guard-witness" restored (refine "4" "{1=>9}")
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "keeps a conditional known witness from refuting every negative-guard world" $ do
      let source = "M=module Conditional{x=free;f=free;" ++
            "guarded=7:not ...{({3=>9})(x);f(1)};};"
      representation <- stoppedSource (Probe.probe "conditional-negative-witness" source "M")
      let restored = source ++ "Restored=" ++ representation ++ ";"
          refine input relation = "Restored.guarded:[({" ++ input ++ "=>{}})(Restored.x),({" ++
            relation ++ "=>{}})(Restored.f)]"
      again <- stoppedSource (Probe.probe "conditional-negative-witness" restored "Restored")
      again `shouldBe` representation
      Probe.probeSnapshot "conditional-negative-witness" restored (refine "4" "{}")
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probeSnapshot "conditional-negative-witness" restored (refine "3" "{}")
        `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "conditional-negative-witness" restored (refine "4" "{1=>9}")
        `shouldBe` Probe.NoOutputs
  describe "scope-relative stopped complement support" $ do
    it "retains an ignored unbound argument through stopped application negation" $
      retainsComplementSupport
        "x=free;g=free;eq=?v=>v=>{};independent=99;"
        "not ((?ignored=>g 0) x)"
    it "retains an ignored argument when complementing a local pending context refuses" $
      retainsComplementSupport
        "x=free;eq=?v=>v=>{};independent=99;"
        "not ((?ignored=>(let{localF=free;pending=localF 0;}in localF)) x)"
    it "retains the existing argument identity through its lexical alias" $
      retainsComplementSupport
        "x=free;alias=x;g=free;eq=?v=>v=>{};independent=99;"
        "not ((?ignored=>g 0) alias)"
    it "retains two independently discarded arguments without wrapper growth" $ do
      let source = "x=free;y=free;g=free;eq=?v=>v=>{};independent=99;"
          query = "not (((?first=>?second=>g 0) x) y)"
      first <- stoppedSource (Probe.probe "multiple-negation-support" source query)
      second <- stoppedSource (Probe.probe "multiple-negation-support" source first)
      second `shouldBe` first
      third <- stoppedSource (Probe.probe "multiple-negation-support" source second)
      third `shouldBe` second
      snapshot <- stoppedSource (Probe.probeSnapshot "multiple-negation-snapshot" source query)
      closedAgain <- stoppedSource (Probe.probeSnapshot "multiple-negation-snapshot" "" snapshot)
      closedAgain `shouldBe` snapshot
      closedThird <- stoppedSource (Probe.probeSnapshot "multiple-negation-snapshot" "" closedAgain)
      closedThird `shouldBe` closedAgain
      mapM_ (\name -> do
        let refutation = "a=eq " ++ name ++ " 3;b=eq " ++ name ++ " 5;"
            restored = source ++ "saved=" ++ first ++ ";" ++ refutation
        Probe.probe "multiple-negation-direct" (source ++ refutation) query `shouldBe` Probe.NoOutputs
        Probe.probe "multiple-negation-restored" restored "saved" `shouldBe` Probe.NoOutputs
        Probe.probeSnapshot "multiple-negation-independent" restored "independent"
          `shouldBe` Probe.Success [Probe.Reusable "99"]) ["x", "y"]
    it "resumes a reconstructed complement without assuming its callee succeeds" $ do
      let source = "x=free;g=free;eq=?v=>v=>{};"
          query = "not ((?ignored=>g 0) x)"
      rendered <- stoppedSource (Probe.probe "negation-support" source query)
      mapM_ (\(refinement,expected) -> do
        let require = "selected=eq g " ++ refinement ++ ";"
        Probe.probeSnapshot "direct-negation-resume" (source ++ require) query `shouldBe` expected
        mapM_ (\program -> Probe.probeSnapshot "saved-negation-resume" program "saved"
          `shouldBe` expected)
          [source ++ "saved=" ++ rendered ++ ";" ++ require,
           source ++ require ++ "saved=" ++ rendered ++ ";"])
        [("{}", Probe.Success [Probe.Reusable "{}"]),
         ("5", Probe.Success [Probe.Reusable "{}"]),
         ("(0=>7)", Probe.NoOutputs)]
    it "does not attach an unrelated refuted argument to stopped complement work" $ do
      let source = "x=free;z=free;g=free;eq=?v=>v=>{};"
          query = "not ((?ignored=>g 0) x)"
      rendered <- stoppedSource (Probe.probe "independent-negation-support" source query)
      let restored = source ++ "saved=" ++ rendered ++ ";a=eq z 3;b=eq z 5;"
      _ <- stoppedSource (Probe.probe "independent-negation-support" restored "saved")
      Probe.probeSnapshot "independent-negation-callee" restored "eq g 5"
        `shouldBe` Probe.Success [Probe.Reusable "{}"]
  describe "reusable stopped lookup inspection" $ do
    it "retains an unresolved callable and a concrete evaluated argument" $ do
      source <- stoppedSource (Probe.probeSnapshot "stopped" "f=free;" "f(5)")
      stable source
    it "preserves one identity used as both function and argument" $ do
      source <- stoppedSource (Probe.probeSnapshot "shared-stop" "f=free;" "f(f)")
      -- One allocation, used twice, distinguishes this from independent unknowns.
      occurrences "free)" source `shouldBe` 1
      stable source
    it "retains negative constraints on a pending argument" $ do
      source <- stoppedSource (Probe.probeSnapshot "restricted-stop"
        "f=free; x=free; restricted=x:not ({3=>{}})(x);" "f(restricted)")
      source `shouldSatisfy` List.isInfixOf "not"
      stable source
    it "does not confuse a returned empty cloud with an absent argument" $ do
      source <- stoppedSource (Probe.probeSnapshot "empty-value" "f=free;" "f({})")
      stable source
      Probe.probeSnapshot "absent-argument" "f=free;" "f(...{})" `shouldBe` Probe.NoOutputs
    it "finishes normally when an earlier requirement determines the callable" $
      Probe.probeSnapshot "determined" "f=free; same=(?a,a)=>a; required=same((f,{3=>9}));" "f(3)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "preserves an independent guarded rule after an unrelated contradiction" $
      Probe.probeSnapshot "contradictory-context"
        "x=free; same=(?a,a)=>a; first=same((x,3)); second=same((x,5));"
        "((?y=>y):{})(7)" `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "retains the argument obligation even when the parameter is ignored" $ do
      source <- stoppedSource (Probe.probeSnapshot "required-argument" "f=free;" "(?ignored=>7)(f(1))")
      stable source
      instantiateUnknown source "{1=>{}}" `shouldBe` Probe.Success [Probe.Reusable "7"]
      instantiateUnknown source "{}" `shouldBe` Probe.NoOutputs
    it "retains the outer relation applied to a pending argument" $ do
      source <- stoppedSource (Probe.probeSnapshot "outer-application" "f=free;" "({3=>9})(f(1))")
      stable source
      instantiateUnknown source "{1=>3}" `shouldBe` Probe.Success [Probe.Reusable "9"]
      instantiateUnknown source "{1=>4}" `shouldBe` Probe.NoOutputs
    it "retains a pending computation in function position" $ do
      source <- stoppedSource (Probe.probeSnapshot "pending-function" "f=free;" "(f(1))(5)")
      stable source
      instantiateUnknown source "{1=>{5=>9}}" `shouldBe` Probe.Success [Probe.Reusable "9"]
      instantiateUnknown source "{1=>{}}" `shouldBe` Probe.NoOutputs
    it "preserves a repeated unknown across nested calls" $ do
      source <- stoppedSource (Probe.probeSnapshot "nested-sharing" "f=free;" "f(f(1))")
      occurrences "free)" source `shouldBe` 1
      stable source
      instantiateUnknown source "{1=>2;2=>3}" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "resumes an earlier pending callee refined by the later argument" $
      Probe.probeSnapshot "later-argument-refinement" "f=free; same=(?a,a)=>a;"
        "(f(1))(3:same((f,{1=>{3=>9}})))"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "refutes an earlier pending callee when the later argument excludes its lookup" $
      Probe.probeSnapshot "later-argument-refutation" "f=free; same=(?a,a)=>a;"
        "(f(1))(3:same((f,{})))" `shouldBe` Probe.NoOutputs
    it "propagates an already evaluated function's constraint to its pending argument" $
      Probe.probeSnapshot "function-refines-argument" "f=free; same=(?a,a)=>a;"
        "(({3=>9}):same((f,{1=>3})))(f(1))"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "retains independent unknowns in both pending application positions" $ do
      source <- stoppedSource (Probe.probeSnapshot "independent-continuations" "f=free; g=free;" "f(g(1))")
      occurrences "free)" source `shouldBe` 2
      stable source
    it "retains negative constraints through an argument continuation" $ do
      source <- stoppedSource (Probe.probeSnapshot "restricted-continuation"
        "f=free; x=free; restricted=x:not ({3=>{}})(x);" "(?ignored=>7)(f(restricted))")
      source `shouldSatisfy` List.isInfixOf "not"
      stable source
    it "does not turn pending function application with an absent argument into success" $
      Probe.probeSnapshot "pending-function-absent" "f=free;" "(f(1))(...{})"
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
    it "reports known outputs without certifying mixed work complete through the CLI" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-residuals/lookup.exfol", "...{7;f(1)}"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldSatisfy` List.isInfixOf "\"status\":\"partial\""
      output `shouldSatisfy` List.isInfixOf "\"source\":\"7\""
      output `shouldSatisfy` List.isInfixOf "\"residual\":{\"reconstruction\":\"available\""
  describe "structural stopped computations" $ do
    it "retains unfinished cloud membership instead of claiming a smaller cloud" $ do
      source <- stoppedSource (Probe.probeSnapshot "cloud-stop" "f=free;" "{7;f(1)}")
      stable source
      instantiateUnknown source "{}" `shouldBe` Probe.Success [Probe.Reusable "{7}"]
      completeOutputs (instantiateUnknown ("...(" ++ source ++ ")") "{1=>3}") ["3","7"]
    it "prunes only the absent row of a saved partial product" $ do
      source <- stoppedSource (Probe.probeSnapshot "partial-stop" "f=free;" "(f(1),7)")
      stable source
      instantiateUnknown source "{}" `shouldBe` Probe.Success [Probe.Reusable "{(1 => 7)}"]
      instantiateUnknown source "{1=>3}"
        `shouldBe` Probe.Success [Probe.Reusable "{(0 => 3); (1 => 7)}"]
    it "requires a stopped complete-product field to produce a value" $ do
      source <- stoppedSource (Probe.probeSnapshot "complete-stop" "f=free;" "[f(1),7]")
      stable source
      instantiateUnknown source "{}" `shouldBe` Probe.NoOutputs
      instantiateUnknown source "{1=>3}"
        `shouldBe` Probe.Success [Probe.Reusable "{(0 => 3); (1 => 7)}"]
    it "keeps generated continuation binders clear of extraction-scope names" $ do
      let bindings = "q0=7; q1=8; f=free;"
      source <- stoppedSource (Probe.probe "continuation-hygiene" bindings "[f(1),7]")
      again <- stoppedSource (Probe.probe "continuation-hygiene" bindings source)
      again `shouldBe` source
    it "proves complete-product absence from either definitely absent field" $ do
      Probe.probeSnapshot "complete-absence" "f=free;" "[f(1),...{}]" `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "complete-absence" "f=free;" "[...{},f(1)]" `shouldBe` Probe.NoOutputs
    it "retains a pending association key and removes only that row if it fails" $ do
      source <- stoppedSource (Probe.probeSnapshot "key-stop" "f=free;" "{f(1)=>7;2=>8}")
      stable source
      instantiateUnknown source "{}" `shouldBe` Probe.Success [Probe.Reusable "{(2 => 8)}"]
    it "does not demand a pending output at a provably incompatible key" $
      Probe.probeSnapshot "known-key" "f=free;" "({0=>7;1=>f(1)})(0)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "retains a positive guard's existence obligation" $ do
      source <- stoppedSource (Probe.probeSnapshot "guard-stop" "f=free;" "9:f(1)")
      stable source
      instantiateUnknown source "{}" `shouldBe` Probe.NoOutputs
      instantiateUnknown source "{1=>{}}" `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "does not interpret a stopped negative guard as failure" $ do
      source <- stoppedSource (Probe.probeSnapshot "negative-stop" "f=free;" "9:not f(1)")
      stable source
      instantiateUnknown source "{}" `shouldBe` Probe.Success [Probe.Reusable "9"]
      instantiateUnknown source "{1=>3}" `shouldBe` Probe.NoOutputs
    it "preserves outer logical captures beside deferred module-local names" $ do
      source <- stoppedSource (Probe.probeSnapshot "future-module-capture" "x=free;f=free;"
        "(module M{free0=7;value=x;}):f(1)")
      occurrences "free)" source `shouldBe` 2
      stable source
    it "retains qualified references inside deferred namespaces" $ do
      source <- stoppedSource (Probe.probeSnapshot "future-namespace" "f=free;"
        "(module M{namespace T{x=7;} value=T.x;}):f(1)")
      stable source
    it "preserves deferred module export keys when avoiding binder collisions" $ do
      source <- stoppedSource (Probe.probeSnapshot "future-module-export-key" "f=free;"
        "(module M{free0=7;free1=9;}):f(1)")
      restored <- case instantiateUnknown source "{1=>{}}" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        result -> fail ("expected resumed module; got " ++ show result)
      Probe.probeSnapshot "future-module-export-key" ("m=" ++ restored ++ ";") "m.free0"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probeSnapshot "future-module-export-key" ("m=" ++ restored ++ ";") "m.free1"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "retains duplicate public keys in a deferred module" $ do
      source <- stoppedSource (Probe.probeSnapshot "future-module-duplicate-key" "f=free;"
        "(module M{a=7;a=8;}):f(1)")
      restored <- case instantiateUnknown source "{1=>{}}" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        result -> fail ("expected resumed module; got " ++ show result)
      completeOutputs (Probe.probeSnapshot "future-module-duplicate-key" ("m=" ++ restored ++ ";") "m.a") ["7","8"]
  describe "mixed and multiple stopped alternatives" $ do
    it "retains a known output and the complete mixed computation" $ do
      source <- partialSource (Probe.probeSnapshot "mixed-stop" "f=free;" "...{7;f(1)}") ["7"]
      stablePartial source ["7"]
      instantiateUnknown source "{}" `shouldBe` Probe.Success [Probe.Reusable "7"]
      completeOutputs (instantiateUnknown source "{1=>3}") ["3","7"]
    it "retains several pending alternatives in one shared variable scope" $ do
      source <- stoppedSource (Probe.probeSnapshot "multiple-stops" "f=free;" "...{f(1);f(2)}")
      stable source
      occurrences "free)" source `shouldBe` 1
      instantiateUnknown source "{1=>7}" `shouldBe` Probe.Success [Probe.Reusable "7"]
      completeOutputs (instantiateUnknown source "{1=>7;2=>9}") ["7","9"]
    it "preserves a variable shared by known data and unfinished application" $ do
      result <- case Probe.probeSnapshot "shared-mixed" "f=free;" "...{f;f(1)}" of
        Probe.Partial _ (Probe.Reusable source) _ -> pure source
        other -> fail ("expected joint mixed source; got " ++ show other)
      occurrences "free)" result `shouldBe` 1
      completeOutputs (instantiateUnknown result "{1=>7}") ["{(1 => 7)}","7"]
    it "keeps incompatible branch contexts separate in mixed source" $ do
      source <- partialSource (Probe.probeSnapshot "conditional-mixed" "f=free; x=free;"
        "...{(3:({3=>{}})(x));(f(1):({5=>{}})(x))}") ["3"]
      stablePartial source ["3"]
    it "preserves complementary branch restrictions after reconstruction" $ do
      source <- partialSource (Probe.probeSnapshot "complementary-mixed" "f=free; eq=(?a,a)=>{};"
        "...{(3:eq(f,{1=>3}));(f(1):not eq(f,{1=>3}))}") ["3"]
      stablePartial source ["3"]
      instantiateUnknown source "{}" `shouldBe` Probe.NoOutputs
      instantiateUnknown source "{1=>7}" `shouldBe` Probe.Success [Probe.Reusable "7"]
      instantiateUnknown source "{1=>3}" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "resolves every alternative under an enclosing shared refinement" $
      completeOutputs (Probe.probeSnapshot "refined-mixed" "f=free; same=(?a,a)=>a;"
        "(...{f(1);7}):same((f,{1=>3}))") ["3","7"]
    it "does not let strict program preparation discard unfinished alternatives" $ do
      program <- either (fail . show) pure (Parser.parseProgram "strict-mixed"
        "f=free; main=...{IO.done;f(1)};")
      fmap (const ()) (Effects.prepare program) `shouldSatisfy` isLeft
    it "allows strict preparation to select an independent completed entry point" $ do
      program <- either (fail . show) pure (Parser.parseProgram "independent-entry"
        "f=free;pending=f(1);main=IO.done;")
      fmap (const ()) (Effects.prepare program) `shouldBe` Right ()
    it "reconstructs a successful closure which captures a pending binding" $ do
      let result = Probe.probeSnapshot "pending-capture" "f=free;pending=f(1);read=?ignored=>pending;" "read"
      source <- case result of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable closure with a pending capture; got " ++ show other)
      saved <- stoppedSource (Probe.probeSnapshot "pending-capture-round-trip" "" ("(" ++ source ++ ")(0)"))
      stable saved
      instantiateUnknown saved "{1=>9}" `shouldBe` Probe.Success [Probe.Reusable "9"]

stoppedSource :: Probe.Result -> IO String
stoppedSource (Probe.Stopped (Probe.Reusable source) _) = pure source
stoppedSource other = fail ("expected reusable stopped work; got " ++ show other)

stable :: String -> IO ()
stable source = do
  again <- stoppedSource (Probe.probeSnapshot "stopped-round-trip" "" source)
  again `shouldBe` source
  third <- stoppedSource (Probe.probeSnapshot "stopped-round-trip" "" again)
  third `shouldBe` again

partialSource :: Probe.Result -> [String] -> IO String
partialSource (Probe.Partial outputs (Probe.Reusable source) _) expected = do
  actual <- mapM reusableOutput outputs
  List.sort actual `shouldBe` List.sort expected
  pure source
partialSource other _ = fail ("expected known outputs and reusable unfinished work; got " ++ show other)

stablePartial :: String -> [String] -> IO ()
stablePartial source expected = do
  again <- partialSource (Probe.probeSnapshot "mixed-round-trip" "" source) expected
  again `shouldBe` source
  third <- partialSource (Probe.probeSnapshot "mixed-round-trip" "" again) expected
  third `shouldBe` again

completeOutputs :: Probe.Result -> [String] -> IO ()
completeOutputs (Probe.Success outputs) expected = do
  actual <- mapM reusableOutput outputs
  List.sort actual `shouldBe` List.sort expected
completeOutputs other _ = fail ("expected complete concrete outputs; got " ++ show other)

reusableOutput :: Probe.Output -> IO String
reusableOutput (Probe.Reusable source) = pure source
reusableOutput other = fail ("required reusable output; got " ++ show other)

occurrences :: String -> String -> Int
occurrences needle = length . filter (List.isPrefixOf needle) . List.tails

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

-- Test-only syntax substitution narrows the single saved unknown to a supplied
-- concrete relation. It checks the continuation's behavior, not merely its text.
instantiateUnknown :: String -> String -> Probe.Result
instantiateUnknown source replacement = case (Parser.parseExpression "saved" source, Parser.parseExpression "replacement" replacement) of
  (Right expression, Right value) -> Probe.probeSnapshot "instantiated-checkpoint" ""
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

-- Reusable source must preserve extraction-scope identity, not merely be stable
-- while the original context is unchanged. Check both orders of later discovery.
retainsComplementSupport :: String -> String -> IO ()
retainsComplementSupport source query = do
  first <- stoppedAt "initial complement" (Probe.probe "complement-support" source query)
  second <- stoppedAt "second readback" (Probe.probe "complement-support" source first)
  second `shouldBe` first
  third <- stoppedAt "third readback" (Probe.probe "complement-support" source second)
  third `shouldBe` second
  let require = "a=eq x 3;b=eq x 5;"
  Probe.probe "direct-complement-refutation" (source ++ require) query `shouldBe` Probe.NoOutputs
  mapM_ (\program -> do
    Probe.probe "saved-complement-refutation" program "saved" `shouldBe` Probe.NoOutputs
    Probe.probeSnapshot "independent-complement-refutation" program "independent"
      `shouldBe` Probe.Success [Probe.Reusable "99"])
    [source ++ "saved=" ++ first ++ ";" ++ require,
     source ++ require ++ "saved=" ++ first ++ ";"]
  _ <- stoppedAt "compatible caller refinement" (Probe.probe "compatible-complement-refinement"
    (source ++ "saved=" ++ first ++ ";a=eq x 3;") "saved")
  pure ()

-- Identify the failing phase without logging complete evaluator internals.
stoppedAt :: String -> Probe.Result -> IO String
stoppedAt stage result = catchIOError (stoppedSource result)
  (\err -> fail (stage ++ ": " ++ ioeGetErrorString err))

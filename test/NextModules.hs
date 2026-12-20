{-# LANGUAGE GADTs #-}

-- | Module boundary conformance. These tests use the same pure semantic API as
-- agent probes; no fixture linker substitutes for actual module execution.
module Main (main) where

import qualified Exfol.Next.Parser as Parser
import qualified Data.List as List
import qualified Exfol.Next.Syntax as Syntax
import qualified Exfol.Next.Probe as Probe
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "export-only spreads" $ do
    it "keeps an enclosing lexical name when a spread exports the same key" $ do
      let source = "x=99;M=module Example{...{\"x\"=>3};observed=x;};"
      Probe.probe "spread-outer-scope" source "M.observed"
        `shouldBe` Probe.Success [Probe.Reusable "99"]
      Probe.probe "spread-outer-scope" source "M.x"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "preserves enclosing lexical captures despite same-spelled re-exports" $ do
      let source = "forwarded=9;M=module Example{...{\"forwarded\"=>2};read=?ignored=>forwarded;};"
      Probe.probe "spread-capture" source "M.read(0)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
      representation <- reusable (Probe.probe "spread-capture" source "M")
      Probe.probe "spread-capture-restored" ("M=" ++ representation ++ ";") "M.read(0)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "keeps lexical scope separate from re-exports through the CLI" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-modules/spread-scope.exfol", "M.observed"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldBe` Probe.renderReportJSON (Probe.Report (Probe.Success [Probe.Reusable "1"]) [] False Nothing Probe.defaultOptions Nothing) ++ "\n"
    it "does not introduce a previously unbound lexical name" $ do
      case Probe.probe "spread-no-binder"
        "M=module Example{...{\"forwarded\"=>2};observed=forwarded;};" "M.observed" of
        Probe.Refused message -> message `shouldSatisfy` List.isInfixOf "unresolved name: forwarded"
        other -> fail ("expected an unbound lexical reference, got " ++ show other)
    it "retains overlapping exports without contaminating later lexical uses" $ do
      let source = "M=module Example{local=1;...{\"forwarded\"=>2;\"local\"=>3};observed=local;};"
      Probe.probe "spread-overlap" source "M.observed"
        `shouldBe` Probe.Success [Probe.Reusable "1"]
      Probe.probe "spread-overlap" source "M.forwarded"
        `shouldBe` Probe.Success [Probe.Reusable "2"]
      expectOutputs source "M.local" ["1", "3"]
      roundTripModule source "M"
    it "accumulates explicit binders independently of overlapping spreads" $ do
      let source = "M=module Example{...{\"x\"=>3};x=1;x=2;observed=x;};"
      expectOutputs source "M.observed" ["1", "2"]
      expectOutputs source "M.x" ["1", "2", "3"]
      roundTripModule source "M"
    it "applies export-only scope to namespace spreads too" $ do
      let source = "x=99;namespace N{...{\"x\"=>3};observed=x;}"
      Probe.probe "namespace-spread-scope" source "N.observed"
        `shouldBe` Probe.Success [Probe.Reusable "99"]
      Probe.probe "namespace-spread-scope" source "N.x"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "retains earlier explicit namespace bindings without importing spread keys" $ do
      let source = "outer=9;namespace N{local=1;...{\"outer\"=>2};}namespace N{observed=local;outside=outer;}"
      Probe.probe "namespace-binding-history" source "N.observed"
        `shouldBe` Probe.Success [Probe.Reusable "1"]
      Probe.probe "namespace-binding-history" source "N.outside"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "retains earlier namespace exports when a reopened body stops" $ do
      let source = "namespace N{a=1;...{5=>9};}namespace N{f=free;b=f(0);}"
      Probe.probe "reopened-namespace-pending" source "N.a"
        `shouldBe` Probe.Success [Probe.Reusable "1"]
      Probe.probe "reopened-namespace-pending" source "N(5)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
      Probe.probe "reopened-namespace-pending" source "N.b:({{0=>7}=>{}})(N.f)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "does not turn earlier namespace re-exports into lexical bindings when reopened" $ do
      let source = "forwarded=9;namespace N{...{\"forwarded\"=>2};}namespace N{observed=forwarded;}"
      Probe.probe "reopened-namespace-spread" source "N.observed"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
      Probe.probe "reopened-namespace-spread" source "N.forwarded"
        `shouldBe` Probe.Success [Probe.Reusable "2"]
    it "does not inherit the enclosing body's export store in child scopes" $ do
      let source = "M=module Example{...{\"outer\"=>1};Child=module Child{inside=2;};namespace Nested{inside=3;}};"
      Probe.probe "spread-child-scope" source "M.Child.outer" `shouldBe` Probe.NoOutputs
      Probe.probe "spread-child-scope" source "M.Nested.outer" `shouldBe` Probe.NoOutputs
      Probe.probe "spread-child-scope" source "M.Child.inside"
        `shouldBe` Probe.Success [Probe.Reusable "2"]
    it "retains numeric and arbitrary string association keys in a spread" $ do
      let source = "M=module Example{...{5=>9;\"proof of foo\"=>7};};"
      Probe.probe "spread-association-keys" source "M(5)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
      Probe.probe "spread-association-keys" source "M(\"proof of foo\")"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      roundTripModule source "M"
    it "retains symbolic association members rather than silently dropping them" $ do
      let source = "M=module Example{...{?x=>x};};"
      Probe.probe "spread-symbolic-association" source "M(5)"
        `shouldBe` Probe.Success [Probe.Reusable "5"]
      roundTripModule source "M"
    it "reconstructs arbitrary admitted cloud members without flattening them" $ do
      mapM_ (\members -> roundTripModule
        ("M=module Example{...{" ++ members ++ "};};") "M")
        ["5", "{5}", "5;{7};{}"]
    it "preserves correlations and independent imported contexts in re-exports" $ do
      let source = "T=module Template{x=free;...{\"pair\"=>(x,x)};};" ++
            "App=module Application{A=import T;B=import T;one=({3=>{}})(A.x);two=({4=>{}})(B.x);};"
      Probe.probe "spread-shared-context" source "App.A.pair"
        `shouldBe` Probe.Success [Probe.Reusable (renderExpected "{0=>3;1=>3}")]
      Probe.probe "spread-shared-context" source "App.B.pair"
        `shouldBe` Probe.Success [Probe.Reusable (renderExpected "{0=>4;1=>4}")]
    it "does not weaken a refined exported pair into optional fields" $ do
      let source = "T=module Template{x=free;...{\"pair\"=>(x,x)};};" ++
            "App=module Application{A=import T;required=({3=>{}})(A.x);};"
      representation <- reusable (Probe.probe "spread-fixed-fields" source "App.A.pair")
      mapM_ (\key -> do
        Probe.probe "spread-fixed-fields" source ("({" ++ key ++ "=>7})(App.A.pair)")
          `shouldBe` Probe.NoOutputs
        Probe.probe "spread-fixed-fields-restored" ("pair=" ++ representation ++ ";")
          ("({" ++ key ++ "=>7})(pair)") `shouldBe` Probe.NoOutputs)
        ["{}", "{0=>3}", "{1=>3}", "(3,4)"]
    mapM_ (\(label, definition) -> it ("preserves refined " ++ label ++ " while another export remains stopped") $ do
      let source = "T=module Template{x=free;" ++ definition ++ "target=free;later=target(0);};" ++
            "App=module Application{A=import T;required=({3=>{}})(A.x);};"
      Probe.probe "pending-fixed-fields" source "App.A.pair"
        `shouldBe` Probe.Success [Probe.Reusable (renderExpected "{0=>3;1=>3}")]
      representation <- reusable (Probe.probe "pending-fixed-fields" source "App.A.pair")
      mapM_ (\key -> do
        Probe.probe "pending-fixed-fields" source ("({" ++ key ++ "=>7})(App.A.pair)")
          `shouldBe` Probe.NoOutputs
        Probe.probe "pending-fixed-fields-restored" ("pair=" ++ representation ++ ";")
          ("({" ++ key ++ "=>7})(pair)") `shouldBe` Probe.NoOutputs)
        ["{}", "{0=>3}", "{1=>3}"])
      [("explicit pairs", "pair=(x,x);"), ("re-exported pairs", "...{\"pair\"=>(x,x)};")]
    it "retains unresolved logical-key exclusion without inventing an output" $ do
      let source = "T=module Template{x=free;pair=(x,x);required=({3=>{}})(x);target=free;later=target(0);};"
          query = "(?value => (({}=>7)(value):({\"pair\"=>{}})(key)))(T(?key))"
      -- The pending argument prevents entry into the outer association, so its
      -- key filter is not yet pushed backward into the lookup. This remains a
      -- solver gap, rather than proof of absence or permission to return 7.
      first <- case Probe.probe "logical-export-key-context" source query of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected no output and reusable unresolved exclusion, got " ++ show other)
      case Probe.probe "logical-export-key-restored" "" first of
        Probe.Stopped (Probe.Reusable second) _ -> second `shouldBe` first
        other -> fail ("expected stable unresolved exclusion, got " ++ show other)
      Probe.probe "logical-export-key-closed" source
        ("(" ++ query ++ "):({{}=>{}})(T.target)") `shouldBe` Probe.NoOutputs
    it "keeps established fields mandatory when a sibling field stops" $ do
      let source = "T=module Template{x=free;target=free;pair=(x,x,target(0));required=({3=>{}})(x);};"
          checks program = do
            Probe.probe "pending-data-fields" program
              "({{}=>7})(T.pair):({{}=>{}})(T.target)" `shouldBe` Probe.NoOutputs
            Probe.probe "pending-data-fields" program
              "({{2=>9}=>7})(T.pair):({{0=>9}=>{}})(T.target)" `shouldBe` Probe.NoOutputs
      checks source
      representation <- case Probe.probe "pending-data-module" source "T" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected stopped module, got " ++ show other)
      checks ("T=" ++ representation ++ ";")
      pairSource <- case Probe.probe "pending-data-value" source "T.pair" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected stopped data value, got " ++ show other)
      case Probe.probe "pending-data-value-restored" "" pairSource of
        Probe.Stopped (Probe.Reusable second) _ -> second `shouldBe` pairSource
        other -> fail ("expected canonical stopped data value, got " ++ show other)
      -- Restrict every anonymous allocation to a small finite cloud. This is
      -- syntax specialization, not a second evaluator. Only x=3 is admissible;
      -- the noncallable/empty target choices remove field 2, not fields 0/1.
      specialized <- case Parser.parseExpression "pending-data-specialization" pairSource of
        Left problem -> fail (show problem)
        Right expression -> pure (Syntax.renderExpression (finiteFree expression))
      Probe.probe "pending-data-specialized" "" specialized `shouldBe`
        Probe.Success [Probe.Reusable (renderExpected "{0=>3;1=>3}")]
    it "retains nonlexical re-exports beside stopped declarations" $ do
      let source = "T=module Template{...{5=>9;\"forwarded\"=>7};target=free;result=target(1);};"
      Probe.probe "pending-re-export" source "T(5)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
      Probe.probe "pending-re-export" source "T.forwarded"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      first <- case Probe.probe "pending-re-export" source "T" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable stopped module, got " ++ show other)
      case Probe.probe "pending-re-export-restored" "" first of
        Probe.Stopped (Probe.Reusable second) _ -> second `shouldBe` first
        other -> fail ("expected stable stopped module, got " ++ show other)
    it "retains and resumes pending namespace re-exports without sealing the namespace" $ do
      let source = "Base=module BaseModule{target=free;result=target(1);};" ++
            "namespace N{...Base;}"
      Probe.probe "namespace-pending-spread" source "N.result:({{1=>9}=>{}})(N.target)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
      first <- case Probe.probe "namespace-pending-spread" source "N" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable pending namespace, got " ++ show other)
      case Probe.probe "namespace-pending-spread-restored" "" first of
        Probe.Stopped (Probe.Reusable second) _ -> second `shouldBe` first
        other -> fail ("expected stable pending namespace, got " ++ show other)
    it "resumes a spread of an unfinished module through an imported context" $ do
      let source = "Base=module BaseModule{target=free;result=target(1);};" ++
            "T=module Template{...Base;};" ++
            "App=module Application{A=import T;required=({{1=>9}=>{}})(A.target);};"
      Probe.probe "pending-spread-import" source "App.A.result"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "does not admit crossed assignments after re-export reconstruction" $ do
      let source = "T=module Template{x=free;...{\"pair\"=>(x,x)};};"
      representation <- reusable (Probe.probeSnapshot "spread-correlation" source "T")
      let restored = "T=" ++ representation ++ ";"
      Probe.probeSnapshot "spread-correlation-restored" restored "({(3,4)=>7})(T.pair)"
        `shouldBe` Probe.NoOutputs
      Probe.probeSnapshot "spread-correlation-restored" restored "({(3,3)=>7})(T.pair)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      roundTripModule source "T"
  describe "namespace and module lexical boundaries" $ do
    it "keeps resumed occurrence completions separate across incompatible worlds" $ do
      let source = "Template=module Pending{target=free;result=target(1);};gate=free;" ++
            "choices=...{Template.result:(gate(0):({{1=>9}=>{}})(Template.target));" ++
            "Template.result:(gate(0):({{1=>16}=>{}})(Template.target))};"
          result = Probe.probeSnapshot "branch-completions" source "choices:({{0=>{}}=>{}})(gate)"
      result `shouldBe` Probe.Success [Probe.Reusable "9", Probe.Reusable "16"]
    it "does not import an unrelated branch assignment from a cached completion" $ do
      let source = "Template=module Pending{target=free;result=target(1);};aux=free;"
          query = "...{(aux,Template.result):[({1=>{}})(aux),({{1=>9}=>{}})(Template.target)];" ++
            "(aux,Template.result):[({2=>{}})(aux),({{1=>9}=>{}})(Template.target)]}"
      Probe.probeSnapshot "completion-ambient-context" source query `shouldBe`
        Probe.Success [Probe.Reusable (renderExpected "{0=>1;1=>9}"),
          Probe.Reusable (renderExpected "{0=>2;1=>9}")]
    it "preserves incompatible worlds when reconstructing a shared pending occurrence" $ do
      let source = "M=module Cases{target=free;result=target(1);gate=free;" ++
            "choices=...{result:(gate(0):({{1=>9}=>{}})(target));" ++
            "result:(gate(0):({{1=>16}=>{}})(target))};};"
      Probe.probe "shared-world-source" source "M.choices:({{0=>{}}=>{}})(M.gate)"
        `shouldBe` Probe.Success [Probe.Reusable "9", Probe.Reusable "16"]
      representation <- case Probe.probe "shared-world-source" source "M" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable unfinished alternatives; got " ++ show other)
      let restored = source ++ "Restored=" ++ representation ++ ";"
      case Probe.probe "shared-world-source" restored "Restored" of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` representation
        other -> fail ("expected canonical unfinished alternatives; got " ++ show other)
      Probe.probe "shared-world-source" restored "Restored.choices:({{0=>{}}=>{}})(Restored.gate)"
        `shouldBe` Probe.Success [Probe.Reusable "9", Probe.Reusable "16"]
    it "keeps unrelated caller facts out of shared mixed-progress checkpoints" $ do
      let source = "Template=module Pending{target=free;other=free;result=...{target(1);other(1)};};aux=free;" ++
            "choices=...{1:(Template.result:(({1=>{}})(aux):({{1=>9}=>{}})(Template.target)));" ++
            "2:(Template.result:(({2=>{}})(aux):({{1=>9}=>{}})(Template.target)))};"
          query = "choices:({{}=>{}})(Template.other)"
      -- Preparing choices retains mixed checkpoints in two caller worlds.
      -- Closing the pending tail must recover both, without borrowing either
      -- caller's unrelated assignment. This does not require an existential
      -- proof from only the known part of an unfinished guard.
      Probe.probe "mixed-completion-ambient-context" source query `shouldBe`
        Probe.Success [Probe.Reusable "1", Probe.Reusable "2"]
    it "uses a known guarded export without awaiting its independent pending tail" $ do
      let source = "Template=module Pending{target=free;other=free;result=...{target(1);other(1)};};aux=free;"
          query = "...{1:(Template.result:(({1=>{}})(aux):({{1=>9}=>{}})(Template.target)));" ++
            "2:(Template.result:(({2=>{}})(aux):({{1=>9}=>{}})(Template.target)))}"
          expected = [Probe.Reusable "1", Probe.Reusable "2"]
      case Probe.probe "known-export-existence" source query of
        Probe.Success outputs -> outputs `shouldBe` expected
        Probe.Partial outputs (Probe.Reusable expression) _ -> do
          outputs `shouldBe` expected
          case Probe.probe "known-export-existence-round-trip" "" expression of
            Probe.Partial again (Probe.Reusable canonical) _ -> do
              again `shouldBe` expected
              canonical `shouldBe` expression
            other -> fail ("expected reusable joint guard progress; got " ++ show other)
        other -> fail ("expected both known guard answers; got " ++ show other)
    it "reconstructs qualified pending captures without merging their refinement worlds" $ do
      let source = "Template=module Pending{target=free;result=target(1);};" ++
            "M=module Cases{gate=free;choices=...{" ++
            "Template.result:(gate(0):({{1=>9}=>{}})(Template.target));" ++
            "Template.result:(gate(0):({{1=>16}=>{}})(Template.target))};};"
          expected = Probe.Success [Probe.Reusable "9", Probe.Reusable "16"]
      Probe.probe "qualified-pending-capture" source
        "M.choices:({{0=>{}}=>{}})(M.gate)" `shouldBe` expected
      representation <- case Probe.probe "qualified-pending-capture" source "M" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable qualified pending captures; got " ++ show other)
      let restored = source ++ "Restored=" ++ representation ++ ";"
      case Probe.probe "qualified-pending-capture" restored "Restored" of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` representation
        other -> fail ("expected canonical qualified pending captures; got " ++ show other)
      Probe.probe "qualified-pending-capture" restored
        "Restored.choices:({{0=>{}}=>{}})(Restored.gate)" `shouldBe` expected
    it "preserves shared pending captures through several namespace components" $ do
      let source = "namespace Outer{Template=module Pending{target=free;result=target(1);};}" ++
            "M=module Captured{target=Outer.Template.target;result=Outer.Template.result;};"
      representation <- case Probe.probe "nested-qualified-pending" source "M" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        other -> fail ("expected reusable nested pending captures; got " ++ show other)
      let restored = source ++ "Restored=" ++ representation ++ ";"
      case Probe.probe "nested-qualified-pending" restored "Restored" of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` representation
        other -> fail ("expected canonical nested pending captures; got " ++ show other)
      Probe.probe "nested-qualified-pending" restored
        "Restored.result:({{1=>9}=>{}})(Restored.target)"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    check "qualified static namespace" "namespace Tools { number = 7; }" "Tools.number" "7"
    check "module qualified member" "M = module Example { number = 7; };" "M.number" "7"
    check "ordinary import alias" "namespace Tools { M = module Example { number = 7; }; } App = module Application { A = import Tools.M; result = A.number; };" "App.result" "7"
    check "two aliases share ordinary module definitions" "M = module Example { number = 7; }; App = module Application { A = import M; B = import M; result = (A.number, B.number); };" "App.result" "{0 => 7;1 => 7}"
    check "exported empty cloud is a present value" "M = module Example { emptyValue = {}; }; App = module Application { A = import M; result = A.emptyValue; };" "App.result" "{}"
    it "distinguishes an absent export from an exported empty cloud" $
      Probe.probe "scope" "M = module Example { present = {}; };" "M.absent" `shouldBe` Probe.NoOutputs
    check "module local lookup" "M = module Example { number = 7; copy = number; };" "M.copy" "7"
    check "module closure retains its definition environment" "outside = 7; M = module Example { f = ?x => outside; }; outside2 = 9;" "M.f(3)" "7"
    check "module local name wins over enclosing name" "number = 9; M = module Example { number = 7; f = ?x => number; };" "M.f(3)" "7"
    check "imported closure retains local definitions" "M = module Example { number = 7; f = ?x => number; }; App = module Application { A = import M; result = A.f(3); };" "App.result" "7"
    check "nested namespace qualification" "namespace Outer { namespace Inner { M = module Example { number = 7; }; } } App = module Application { A = import Outer.Inner.M; result = A.number; };" "App.result" "7"
    it "does not leak module locals into enclosing lexical scope" $
      Probe.probe "scope" "M = module Example { hidden = 7; };" "hidden" `shouldSatisfy` refused
    it "requires imports to occur within a module boundary" $
      Probe.probe "scope" "M = module Example { value = 7; }; A = import M;" "A.value" `shouldSatisfy` refused
    it "does not accept a ground value as an imported module" $
      Probe.probe "scope" "value = 7; App = module Application { A = import value; };" "App" `shouldSatisfy` refused
    it "does not silently treat unsupported fresh instantiation as an ordinary import" $
      Probe.probe "scope" "M = module Example { value = 7; }; App = module Application { A = import fresh M; result = A.value; };" "App.result" `shouldSatisfy` refused
    it "does not silently invent a concrete output for an unbound logical variable" $
      Probe.probe "scope" "M = module Example { f = ?x => ?y; };" "M.f(3)" `shouldSatisfy` notConcrete
  describe "module closure reconstruction" $ do
    it "preserves an imported closure's captured local value" $ do
      let source = "M = module Example { local = 7; f = ?x => local; }; App = module Application { A = import M; f = A.f; };"
      representation <- reusable (Probe.probe "scope" source "App.f")
      Probe.probe "reconstructed" ("f = " ++ representation ++ ";") "f(99)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      second <- reusable (Probe.probe "reconstructed" ("f = " ++ representation ++ ";") "f")
      second `shouldBe` representation
    it "preserves a captured relation used by a returned nested closure" $ do
      let source = "M = module Example { table = {3 => 9;4 => 16}; build = ?ignored => (?x => table(x)); }; App = module Application { A = import M; f = A.build(0); };"
      representation <- reusable (Probe.probe "scope" source "App.f")
      Probe.probe "reconstructed" ("f = " ++ representation ++ ";") "f(4)"
        `shouldBe` Probe.Success [Probe.Reusable "16"]
    it "reconstructs binders inside relation-valued input patterns" $ do
      representation <- reusable (Probe.probe "scope" "" "({?key => ?value} => value)")
      Probe.probe "reconstructed" ("f = " ++ representation ++ ";") "f({3 => 9})"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "preserves parameter captures beside public module keys" $ do
      representation <- reusable (Probe.probe "module-parameter-capture"
        "build=?arg=>(module M{q0=7;value=arg;});" "build")
      let source = "build=" ++ representation ++ ";m=build(9);"
      Probe.probe "module-parameter-capture" source "m.value"
        `shouldBe` Probe.Success [Probe.Reusable "9"]
      Probe.probe "module-parameter-capture" source "m.q0"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
  describe "importer refinement resumes stopped exports" $ do
    check "allows ordinary application to select an independent known export"
      pendingModule "Template(\"seven\")" "7"
    it "round-trips the whole unfinished module with one shared variable scope" $ do
      representation <- case Probe.probe "pending-module" pendingModule "Template" of
        Probe.Stopped (Probe.Reusable source) _ -> pure source
        result -> fail ("expected reusable unfinished module; got " ++ show result)
      case Probe.probe "pending-module-round-trip" "" representation of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` representation
        result -> fail ("expected reconstructed unfinished module; got " ++ show result)
    it "round-trips completed modules with retained export contexts" $ do
      let source = pendingModule ++ "App=module Application{A=import Template;required=({{}=>{}})(A.target);};"
      representation <- reusable (Probe.probe "contextual-module" source "App")
      second <- reusable (Probe.probe "contextual-module-round-trip" "" representation)
      second `shouldBe` representation
      let restored = "copy=" ++ representation ++ ";"
      Probe.probe "contextual-module-round-trip" restored "copy.A.seven"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "contextual-module-round-trip" restored "copy.A.result" `shouldBe` Probe.NoOutputs
    it "exposes an unresolved export as reusable stopped work" $ do
      source <- case Probe.probe "pending-export" pendingModule "Template.result" of
        Probe.Stopped (Probe.Reusable expression) _ -> pure expression
        result -> fail ("expected reusable stopped export; got " ++ show result)
      case Probe.probe "pending-export-round-trip" "" source of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` source
        result -> fail ("expected reusable stopped export after reconstruction; got " ++ show result)
    check "resumes a lookup through its imported shared variable"
      (pendingModule ++ "App=module Application{A=import Template; required=({{1=>9}=>{}})(A.target); result=A.result;};")
      "App.result" "9"
    check "retains independent exports when a pending lookup becomes absent"
      (pendingModule ++ "App=module Application{A=import Template; required=({{}=>{}})(A.target); result=A.result;};")
      "App.A.seven" "7"
    check "retains completed re-exports beside a pending binding"
      ("Base=module Values{seven=7;};Template=module Pending{...Base;target=free;result=target(1);};" ++
       "App=module Application{A=import Template;required=({{1=>9}=>{}})(A.target);};")
      "App.A.seven" "7"
    check "retains pending work inside an exported namespace"
      ("Template=module Pending{namespace Inner{target=free;result=target(1);}};" ++
       "App=module Application{A=import Template;required=({{1=>9}=>{}})(A.Inner.target);result=A.Inner.result;};")
      "App.result" "9"
    it "removes the export whose lookup is proved absent" $
      Probe.probe "absent-stopped-export"
        (pendingModule ++ "App=module Application{A=import Template; required=({{}=>{}})(A.target); result=A.result;};")
        "App.result" `shouldBe` Probe.NoOutputs
    check "freshens the shared context once per ordinary import"
      (pendingModule ++ "App=module Application{A=import Template; B=import Template; first=({{1=>9}=>{}})(A.target); second=({{1=>16}=>{}})(B.target); result=[A.result,B.result];};")
      "App.result" "{0=>9;1=>16}"
    check "preserves the imported target captured by an exported closure"
      ("Template=module Pending{target=free;result=target(1);read=?ignored=>result;};" ++
       "App=module Application{A=import Template;required=({{1=>9}=>{}})(A.target);result=[A.result,A.read(0)];};")
      "App.result" "{0=>9;1=>9}"
    it "does not refute a second import when the first lookup is absent" $ do
      let source = pendingModule ++ "App=module Application{A=import Template;B=import Template;required=({{}=>{}})(A.target);};"
      Probe.probe "independent-stopped-export" source "App.A.result" `shouldBe` Probe.NoOutputs
      case Probe.probe "independent-stopped-export" source "App.B.result" of
        Probe.Stopped (Probe.Reusable _) _ -> pure ()
        result -> fail ("expected independent pending export; got " ++ show result)
    it "retains successful and pending contributions to one export key" $ do
      let template = "Template=module Pending{target=free;result=7;result=target(1);};"
      case Probe.probe "mixed-export" template "Template.result" of
        Probe.Partial [Probe.Reusable "7"] (Probe.Reusable _) _ -> pure ()
        result -> fail ("expected known and pending export contributions; got " ++ show result)
      Probe.probe "mixed-export" (template ++
        "App=module Application{A=import Template;required=({{}=>{}})(A.target);};") "App.A.result"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      case Probe.probe "mixed-export" (template ++
        "App=module Application{A=import Template;required=({{1=>9}=>{}})(A.target);};") "App.A.result" of
        Probe.Success outputs -> List.sortOn show outputs `shouldBe` [Probe.Reusable "7",Probe.Reusable "9"]
        result -> fail ("expected both surviving export contributions; got " ++ show result)
    it "preserves independent exports when a retained disequality refutes a captured lookup" $ do
      let source = "Template=module Pending{input=free;target=free;result=target(input);read=?ignored=>result;seven=7;};" ++
            "App=module Application{A=import Template;negative=not({3=>{}}(A.input));targetRequired=({{3=>9}=>{}})(A.target);result=A.read(0);};"
      Probe.probe "negative-import-refinement" source "App.result" `shouldBe` Probe.NoOutputs
      Probe.probe "negative-import-refinement" source "App.A.seven"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
  describe "finite inverse solving preserves repeated output correlations" $ do
    it "returns the shared preimage for equal tuple fields" $
      Probe.probe "inverse" inverseSource "converse(f)((3,3))"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "rejects unequal tuple fields without inventing independent witnesses" $
      Probe.probe "inverse" inverseSource "converse(f)((3,4))"
        `shouldBe` Probe.NoOutputs
  describe "module fixture at the process boundary" $ do
    it "evaluates a qualified imported closure without source linking" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-modules/qualified-closure.exfol", "App.result"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldBe` Probe.renderReportJSON (Probe.Report (Probe.Success [Probe.Reusable "7"]) [] False Nothing Probe.defaultOptions Nothing) ++ "\n"
    it "resumes an imported stopped export through the actual CLI" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-modules/stopped-export.exfol", "App.result"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldBe` Probe.renderReportJSON (Probe.Report (Probe.Success [Probe.Reusable "9"]) [] False Nothing Probe.defaultOptions Nothing) ++ "\n"
  where
    check title source query expected = it title $
      Probe.probe "module-test" source query `shouldBe` Probe.Success [Probe.Reusable (renderExpected expected)]
    refused (Probe.Refused _) = True
    refused _ = False
    notConcrete (Probe.Refused _) = True
    notConcrete (Probe.Success [Probe.Unavailable _]) = True
    notConcrete _ = False

-- Keep expected syntax readable while comparing the canonical printed form.
renderExpected :: String -> String
renderExpected source = case Parser.parseExpression "expected" source of
  Left problem -> error (show problem)
  Right value -> Syntax.renderExpression value

reusable :: Probe.Result -> IO String
reusable (Probe.Success [Probe.Reusable source]) = pure source
reusable (Probe.Constrained [Probe.Reusable source]) = pure source
reusable result = fail ("required reusable closure representation; got " ++ show result)

inverseSource :: String
inverseSource = "converse = ?f => (f(?x) => x); f = ?z => (z,z);"

pendingModule :: String
pendingModule = "Template=module Pending{target=free;result=target(1);seven=7;};"

expectOutputs :: String -> String -> [String] -> IO ()
expectOutputs source query expected = case Probe.probe "spread-results" source query of
  Probe.Success outputs -> List.sortOn show outputs `shouldBe`
    List.sortOn show [Probe.Reusable (renderExpected value) | value <- expected]
  other -> fail ("expected complete export alternatives, got " ++ show other)

roundTripModule :: String -> String -> IO ()
roundTripModule source query = do
  first <- reusable (Probe.probe "spread-round-trip" source query)
  second <- reusable (Probe.probe "spread-round-trip-restored" source first)
  second `shouldBe` first

-- Restrict anonymous variable allocations in reconstructed syntax without
-- touching identifiers, literal strings or association-local introductions.
finiteFree :: Syntax.Expression -> Syntax.Expression
finiteFree expression = case expression of
  Syntax.Free -> Syntax.Select (Syntax.Choice [Syntax.Number 3, Syntax.Number 4, Syntax.Choice []])
  Syntax.Choice xs -> Syntax.Choice (map finiteFree xs)
  Syntax.Collect headExpression conditions -> Syntax.Collect (finiteFree headExpression) (map finiteFree conditions)
  Syntax.Array xs -> Syntax.Array (map finiteFree xs)
  Syntax.Complete xs -> Syntax.Complete (map finiteFree xs)
  Syntax.Apply f x -> Syntax.Apply (finiteFree f) (finiteFree x)
  Syntax.Associate a b -> Syntax.Associate (finiteFree a) (finiteFree b)
  Syntax.Guard a b -> Syntax.Guard (finiteFree a) (finiteFree b)
  Syntax.Not x -> Syntax.Not (finiteFree x)
  Syntax.Select x -> Syntax.Select (finiteFree x)
  Syntax.Quote x -> Syntax.Quote (finiteFree x)
  Syntax.Embed x -> Syntax.Embed (finiteFree x)
  Syntax.Splice x -> Syntax.Splice (finiteFree x)
  Syntax.Module name declarations -> Syntax.Module name (map declaration declarations)
  Syntax.Let declarations body -> Syntax.Let (map declaration declarations) (finiteFree body)
  Syntax.Import fresh x -> Syntax.Import fresh (finiteFree x)
  Syntax.Annotated notes x -> Syntax.Annotated notes (finiteFree x)
  Syntax.Name _ -> expression
  Syntax.Introduce _ -> expression
  Syntax.Number _ -> expression
  Syntax.Text _ -> expression
  Syntax.New -> expression
  where
    declaration (Syntax.Bind name x) = Syntax.Bind name (finiteFree x)
    declaration (Syntax.Namespace name xs) = Syntax.Namespace name (map declaration xs)
    declaration (Syntax.Spread x) = Syntax.Spread (finiteFree x)
    declaration (Syntax.AnnotatedDeclaration notes x) = Syntax.AnnotatedDeclaration notes (declaration x)

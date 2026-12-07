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
  describe "namespace and module lexical boundaries" $ do
    it "keeps resumed occurrence completions separate across incompatible worlds" $ do
      let source = "Template=module Pending{target=free;result=target(1);};gate=free;" ++
            "choices=...{Template.result:(gate(0):({{1=>9}=>{}})(Template.target));" ++
            "Template.result:(gate(0):({{1=>16}=>{}})(Template.target))};"
          result = Probe.probe "branch-completions" source "choices:({{0=>{}}=>{}})(gate)"
      result `shouldBe` Probe.Success [Probe.Reusable "9", Probe.Reusable "16"]
    it "does not import an unrelated branch assignment from a cached completion" $ do
      let source = "Template=module Pending{target=free;result=target(1);};aux=free;"
          query = "...{(aux,Template.result):[({1=>{}})(aux),({{1=>9}=>{}})(Template.target)];" ++
            "(aux,Template.result):[({2=>{}})(aux),({{1=>9}=>{}})(Template.target)]}"
      Probe.probe "completion-ambient-context" source query `shouldBe`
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
      output `shouldBe` Probe.renderJSON (Probe.Success [Probe.Reusable "7"]) ++ "\n"
    it "resumes an imported stopped export through the actual CLI" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-modules/stopped-export.exfol", "App.result"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldBe` Probe.renderJSON (Probe.Success [Probe.Reusable "9"]) ++ "\n"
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

{-# LANGUAGE GADTs #-}

-- | Module boundary conformance. These tests use the same pure semantic API as
-- agent probes; no fixture linker substitutes for actual module execution.
module Main (main) where

import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as Syntax
import qualified Exfol.Next.Probe as Probe
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "namespace and module lexical boundaries" $ do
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
  describe "finite inverse solving preserves repeated output correlations" $ do
    it "returns the shared preimage for equal tuple fields" $
      Probe.probe "inverse" inverseSource "converse(f)((3,3))"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "rejects unequal tuple fields without inventing independent witnesses" $
      Probe.probe "inverse" inverseSource "converse(f)((3,4))"
        `shouldBe` Probe.NoOutputs
  describe "module fixture at the process boundary" $
    it "evaluates a qualified imported closure without source linking" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-modules/qualified-closure.exfol", "App.result"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldBe` Probe.renderJSON (Probe.Success [Probe.Reusable "7"]) ++ "\n"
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
reusable result = fail ("required reusable closure representation; got " ++ show result)

inverseSource :: String
inverseSource = "converse = ?f => (f(?x) => x); f = ?z => (z,z);"

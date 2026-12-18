module Main (main) where

import qualified Exfol.Next.Probe as Probe
import Test.Hspec (describe, hspec, it, shouldBe, shouldSatisfy, expectationFailure)

main :: IO ()
main = hspec $ describe "selective refutation diagnostics" $ do
  it "keeps routine failed alternatives quiet by default" $ do
    let report = inspect Probe.defaultOptions "(...{5; {3=>7}})(3)"
    Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "7"]
    Probe.reportDiagnostics report `shouldBe` []
    Probe.reportTruncated report `shouldBe` False
  it "distinguishes ordinary absence from a returned empty relation" $ do
    let absent = inspect Probe.defaultOptions "({1=>7})(2)"
        empty = inspect Probe.defaultOptions "{}"
    Probe.reportResult absent `shouldBe` Probe.NoOutputs
    Probe.reportResult empty `shouldBe` Probe.Success [Probe.Reusable "{}"]
    Probe.reportDiagnostics absent `shouldBe` []
    Probe.reportDiagnostics empty `shouldBe` []
  it "exposes established refutations only when tracing is requested" $ do
    let options = Probe.defaultOptions { Probe.traceRefutations = True }
        query = "({1=>7})(2)"
        traced = inspect options query
        quiet = inspect Probe.defaultOptions query
    Probe.reportResult traced `shouldBe` Probe.reportResult quiet
    map Probe.diagnosticCode (Probe.reportDiagnostics traced)
      `shouldSatisfy` elem "proved_mismatch"
  it "bounds trace evidence without changing complete absence" $ do
    let options = Probe.defaultOptions { Probe.traceRefutations = True,
          Probe.diagnosticLimit = 1, Probe.diagnosticFrameLimit = 0 }
        report = inspect options "({1=>7; 2=>9; 3=>11})(4)"
    Probe.reportResult report `shouldBe` Probe.NoOutputs
    length (Probe.reportDiagnostics report) `shouldBe` 1
    map Probe.diagnosticPath (Probe.reportDiagnostics report) `shouldBe` [[]]
    Probe.reportTruncated report `shouldBe` True
  it "retains live unresolved diagnostics with routine tracing disabled" $ do
    let report = Probe.probeReport Probe.defaultOptions "selective" "f=free;" "f(3)"
    Probe.reportResult report `shouldSatisfy` unresolved
    Probe.reportDiagnostics report `shouldSatisfy` (not . null)
  it "reports an already completed outer binding with no alternatives" $ do
    let report = Probe.probeReport Probe.defaultOptions "selective"
          "lost=({1=>7})(2);sibling=9;" "sibling"
    Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "9"]
    map Probe.diagnosticCode (Probe.reportDiagnostics report) `shouldBe` ["binding_refuted"]
    map Probe.diagnosticPath (Probe.reportDiagnostics report) `shouldBe` [["binding","lost"]]
  it "does not diagnose a returned empty cloud or an unresolved binding as refuted" $ do
    let report = Probe.probeReport Probe.defaultOptions "selective"
          "returned={};pending=free(3);" "returned"
    Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "{}"]
    filter ((== "binding_refuted") . Probe.diagnosticCode)
      (Probe.reportDiagnostics report) `shouldBe` []
  it "keeps accumulated alternatives alive when one declaration fails" $ do
    let report = Probe.probeReport Probe.defaultOptions "selective"
          "kept=({1=>7})(2);kept=9;" "kept"
    Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "9"]
    Probe.reportDiagnostics report `shouldBe` []
  it "does not leak completed losses from dependency internals" $ do
    let report = Probe.probeReport Probe.defaultOptions "selective"
          "M=module M{lost=({1=>7})(2);kept=9;};" "M.kept"
    Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "9"]
    Probe.reportDiagnostics report `shouldBe` []
  it "enables refutation tracing when resuming a quiet checkpoint" $ do
    let initial = inspect (Probe.defaultOptions { Probe.reductionLimit = 0 }) "({1=>7})(2)"
    case Probe.reportCheckpoint initial of
      Nothing -> expectationFailure "expected a zero-budget checkpoint"
      Just checkpoint -> do
        let resumed = Probe.resumeReport (Probe.defaultOptions { Probe.traceRefutations = True }) checkpoint
        Probe.reportResult resumed `shouldBe` Probe.NoOutputs
        map Probe.diagnosticCode (Probe.reportDiagnostics resumed)
          `shouldSatisfy` elem "proved_mismatch"
  it "disables new refutation tracing when resuming a traced checkpoint" $ do
    let initial = inspect (Probe.defaultOptions { Probe.reductionLimit = 0,
          Probe.traceRefutations = True }) "({1=>7})(2)"
    case Probe.reportCheckpoint initial of
      Nothing -> expectationFailure "expected a zero-budget checkpoint"
      Just checkpoint -> do
        let resumed = Probe.resumeReport Probe.defaultOptions checkpoint
        Probe.reportResult resumed `shouldBe` Probe.NoOutputs
        Probe.reportDiagnostics resumed `shouldBe` []
        Probe.reportTruncated resumed `shouldBe` False
  where
    inspect options = Probe.probeReport options "selective" ""
    unresolved (Probe.Stopped _ _) = True
    unresolved (Probe.Partial _ _ _) = True
    unresolved _ = False

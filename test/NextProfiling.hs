module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.UUID.Types as UUID
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Next.Profile as Profile
import qualified Exfol.Next.Probe as Probe
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "bounded nonsemantic profiling" $ do
    mapM_ (\(title,source,query,options) -> it ("preserves " ++ title) $ do
      let ordinary = Probe.probeReport options "profile" source query
          (observed,cost) = Probe.probeReportProfiled options "profile" source query
      Probe.renderReportJSON observed `shouldBe` Probe.renderReportJSON ordinary
      consistent cost `shouldBe` True)
      [("success","x=3;","x",Probe.defaultOptions),
       ("no outputs","","...{}",Probe.defaultOptions),
       ("constrained success","","?x",Probe.defaultOptions),
       ("unsupported work","","unknown",Probe.defaultOptions),
       ("stopped lookup","f=free;","f(5)",Probe.defaultOptions),
       ("source parse failure","x=;","3",Probe.defaultOptions),
       ("query parse failure","","(",Probe.defaultOptions),
       ("invalid limits","","3",Probe.defaultOptions { Probe.reductionLimit = -1 }),
       ("budget pause","","3",Probe.defaultOptions { Probe.reductionLimit = 1 })]
    it "attributes preparation and reconstruction at their actual boundaries" $ do
      let (_,cost) = Probe.probeReportProfiled Probe.defaultOptions "phase" "x=3;" "x"
      map (`Profile.phaseReductions` cost) [Profile.SourceLoading,Profile.QueryPreparation,Profile.QueryEvaluation,Profile.Reconstruction]
        `shouldSatisfy` all (> 0)
    it "does not invent reconstruction work for no outputs or parse errors" $ do
      let (_,absent) = Probe.probeReportProfiled Probe.defaultOptions "absent" "" "...{}"
          (_,invalid) = Probe.probeReportProfiled Probe.defaultOptions "parse" "x=;" "3"
      Profile.phaseReductions Profile.Reconstruction absent `shouldBe` 0
      invalid `shouldBe` Profile.emptyProfile
    it "counts only consumed reductions when the next tick pauses" $ do
      let (_,cost) = Probe.probeReportProfiled (Probe.defaultOptions { Probe.reductionLimit = 1 }) "pause" "" "3"
      sum [Profile.phaseReductions phase cost | phase <- [Profile.SourceLoading,Profile.QueryPreparation,Profile.QueryEvaluation]] `shouldBe` 1
    it "retains attempted mismatching alternatives after branch elimination" $ do
      let (_,one) = Probe.probeReportProfiled Probe.defaultOptions "one" "" "({(3,?x)=>7})((3,0))"
          (result,many) = Probe.probeReportProfiled Probe.defaultOptions "many" "" "({(4,?x)=>8;(3,?y)=>7})((3,0))"
      Probe.reportResult result `shouldBe` Probe.Success [Probe.Reusable "7"]
      Profile.operationReductions Profile.Matching many `shouldSatisfy` (> Profile.operationReductions Profile.Matching one)
    it "keeps injected allocation counts and extraction references identical" $ do
      let identities = [UUID.fromWords 0 0 0 n | n <- [1..10]]
          (ordinary,remaining) = State.runState (Probe.probeReportWith Fresh.fromList Probe.defaultOptions "fresh" "tag=new;" "tag") identities
          ((observed,_),profileRemaining) = State.runState (Probe.probeReportProfiledWith Fresh.fromList Probe.defaultOptions "fresh" "tag=new;" "tag") identities
      Probe.renderReportJSON observed `shouldBe` Probe.renderReportJSON ordinary
      profileRemaining `shouldBe` remaining
      length remaining `shouldBe` 9
    it "retains consumed work when collection projection catches an unsupported image" $ do
      -- evaluateCollect consumes pattern preparation/body work before its open
      -- image raises UnsupportedEvaluation; inspectTail catches that fault.
      let query = "collect x from { ?x; }"
          ordinary = Probe.probeReport Probe.defaultOptions "caught" "" query
          (observed,cost) = Probe.probeReportProfiled Probe.defaultOptions "caught" "" query
      Probe.renderReportJSON observed `shouldBe` Probe.renderReportJSON ordinary
      Probe.reportResult observed `shouldSatisfy` (\result -> case result of Probe.Stopped {} -> True; _ -> False)
      Profile.phaseReductions Profile.QueryEvaluation cost `shouldSatisfy` (> 0)
      Profile.operationReductions Profile.Matching cost `shouldSatisfy` (> 0)
    it "resumes profile-created checkpoints without replaying nominal allocations" $ do
      let identifiers = [UUID.fromWords 0 0 0 n | n <- [1..10]]
          source = "tag=new;alias=tag;answer=(tag,alias);"
          runPlain options = State.runState (Probe.probeReportWith Fresh.fromList options "resume" source "answer") identifiers
          runProfile options = State.runState (Probe.probeReportProfiledWith Fresh.fromList options "resume" source "answer") identifiers
          (uninterrupted,afterComplete) = runPlain Probe.defaultOptions
          cuts = [runProfile (Probe.defaultOptions { Probe.reductionLimit = limit }) | limit <- [0..80]]
      cuts `shouldSatisfy` any (\((report,_),remaining) -> length remaining == 9 && maybe False (const True) (Probe.reportCheckpoint report))
      mapM_ (\((paused,_),remaining) -> do
        let (resumed,afterResume) = case Probe.reportCheckpoint paused of
              Nothing -> (paused,remaining)
              Just checkpoint -> State.runState (Probe.resumeReportWith Fresh.fromList Probe.defaultOptions checkpoint) remaining
        Probe.renderReportJSON resumed `shouldBe` Probe.renderReportJSON uninterrupted
        afterResume `shouldBe` afterComplete) cuts
    it "saturates bounded counters and explicitly reports overflow" $ do
      let one = Profile.record Profile.QueryEvaluation Profile.Other Profile.emptyProfile
          doubled = iterate (\cost -> Profile.merge cost cost) one
      Profile.overflowed (doubled !! 63) `shouldBe` False
      Profile.overflowed (doubled !! 64) `shouldBe` True
      Profile.phaseReductions Profile.QueryEvaluation (doubled !! 64) `shouldBe` maxBound
      Profile.merge Profile.emptyProfile one `shouldBe` one

consistent :: Profile.Profile -> Bool
consistent cost = sum [Profile.phaseReductions phase cost | phase <- [minBound..maxBound]]
  == sum [Profile.operationReductions operation cost | operation <- [minBound..maxBound]]

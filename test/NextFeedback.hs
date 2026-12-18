-- | Independent black-box checks for solver feedback. Explanations are separate
-- from the solution space; a cooperative stop must retain actual work.
module Main (main) where

import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Syntax as Syntax
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.UUID.Types as UUID
import Test.Hspec (describe, hspec, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "typed solver feedback" $ do
    it "preserves an ordinary complete result" $ do
      source <- fixture "finite"
      Probe.reportResult (inspect Probe.defaultOptions source "answer")
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "distinguishes absence from a returned empty cloud" $ do
      Probe.reportResult (inspect Probe.defaultOptions "" "...{}") `shouldBe` Probe.NoOutputs
      Probe.reportResult (inspect Probe.defaultOptions "" "{}")
        `shouldBe` Probe.Success [Probe.Reusable "{}"]
    it "retains a reusable unresolved lookup instead of reporting absence" $ do
      let report = inspect Probe.defaultOptions "pending=free;" "pending(3)"
      Probe.reportDiagnostics report `shouldSatisfy` (not . null)
      reusable <- stoppedSource report
      Parser.parseExpression "feedback-residual" reusable `shouldSatisfy` isRight
    it "retains completed alternatives alongside unfinished work" $ do
      source <- fixture "mixed"
      let report = inspect Probe.defaultOptions source "...answers"
      case Probe.reportResult report of
        Probe.Partial values (Probe.Reusable saved) _ -> do
          values `shouldBe` [Probe.Reusable "7"]
          Parser.parseExpression "feedback-mixed-residual" saved `shouldSatisfy` isRight
        other -> fail ("expected a known answer and unfinished work, got " ++ show other)
    it "does not turn a zero cooperative budget into a failed query" $ do
      source <- fixture "finite"
      let report = inspect (Probe.defaultOptions { Probe.reductionLimit = 0 }) source "answer"
      _ <- stoppedSource report
      Probe.reportDiagnostics report `shouldSatisfy` (not . null)
    it "bounds explanatory frames without changing the retained computation" $ do
      let source = "pending=free;"
          bounded = Probe.defaultOptions { Probe.diagnosticFrameLimit = 1 }
          ordinary = inspect Probe.defaultOptions source "pending(3)"
          limited = inspect bounded source "pending(3)"
      first <- stoppedSource ordinary
      second <- stoppedSource limited
      second `shouldBe` first
      map (length . Probe.diagnosticPath) (Probe.reportDiagnostics limited)
        `shouldSatisfy` all (<= 1)
    it "reports diagnostic truncation without changing semantic work" $ do
      let source = "pending=free;"
          quiet = Probe.defaultOptions { Probe.diagnosticLimit = 0 }
          ordinary = inspect Probe.defaultOptions source "pending(3)"
          limited = inspect quiet source "pending(3)"
      first <- stoppedSource ordinary
      second <- stoppedSource limited
      second `shouldBe` first
      Probe.reportDiagnostics limited `shouldSatisfy` null
      Probe.reportTruncated limited `shouldBe` True
    it "applies a disabled diagnostic limit to reconstruction feedback too" $ do
      let report = allocated (Probe.defaultOptions { Probe.diagnosticLimit = 0 }) "new"
      case Probe.reportResult report of
        Probe.Success [Probe.Unavailable _] -> pure ()
        other -> fail ("expected a successful value without nominal source, got " ++ show other)
      let rendered = Probe.renderReportJSON report
      rendered `shouldSatisfy` List.isInfixOf "\"diagnostics\":[]"
      rendered `shouldSatisfy` List.isInfixOf "\"diagnostics_truncated\":true"
    it "caps combined reconstruction diagnostics without losing returned values" $ do
      let report = allocated (Probe.defaultOptions { Probe.diagnosticLimit = 1 }) "...{new;new}"
      case Probe.reportResult report of
        Probe.Success [Probe.Unavailable _, Probe.Unavailable _] -> pure ()
        other -> fail ("expected two successful nominal values, got " ++ show other)
      let rendered = Probe.renderReportJSON report
      occurrences "\"code\":\"reconstruction_unavailable\"" rendered `shouldBe` 1
      rendered `shouldSatisfy` List.isInfixOf "\"diagnostics_truncated\":true"
    it "applies disabled diagnostics to parse feedback without hiding the parse error" $ do
      let report = inspect (Probe.defaultOptions { Probe.diagnosticLimit = 0 }) "broken=" "3"
          rendered = Probe.renderReportJSON report
      rendered `shouldSatisfy` List.isInfixOf "\"status\":\"parse_error\""
      rendered `shouldSatisfy` List.isInfixOf "\"diagnostics\":[]"
      rendered `shouldSatisfy` List.isInfixOf "\"diagnostics_truncated\":true"
    it "honors a zero explanatory-frame limit for supplemental diagnostics" $ do
      let report = inspect (Probe.defaultOptions { Probe.diagnosticFrameLimit = 0 }) "broken=" "3"
      Probe.renderReportJSON report `shouldSatisfy` List.isInfixOf "\"path\":[]"
    it "reports invalid invocation limits with a stable input-error code" $ do
      let report = inspect (Probe.defaultOptions { Probe.reductionLimit = -1 }) "" "3"
      Probe.reportFailure report `shouldBe` Just Probe.InvalidInput
      Probe.renderReportJSON report `shouldSatisfy` List.isInfixOf "\"failure_kind\":\"input_error\""
    it "applies diagnostic controls to unsupported matching feedback as well" $ do
      let source = "r=(?k => (?a=>a))=>k;"
          report = inspect (Probe.defaultOptions { Probe.diagnosticLimit = 0 }) source
            "r((1 => (?b=>b)))"
      Probe.reportDiagnostics report `shouldSatisfy` null
      Probe.reportTruncated report `shouldBe` True
    it "does not present a resolved temporary lookup as currently unresolved" $ do
      let source = "f=free;pending=f(3);required=({{3=>9}=>{}})(f);"
          report = inspect Probe.defaultOptions source "pending"
      Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "9"]
      filter ((== Probe.UnresolvedApplication) . Probe.diagnosticReason)
        (Probe.reportDiagnostics report) `shouldSatisfy` null
    it "does not leak unrelated module-internal stop explanations into a caller probe" $ do
      let baseline = inspect Probe.defaultOptions "outside=free;" "outside(5)"
          nested = inspect Probe.defaultOptions
            "Hidden=module Hidden{internal=free;pending=internal(3);};outside=free;" "outside(5)"
          -- Logical IDs can be refreshed or shifted by unrelated declarations.
          -- Compare explanatory obligations, not their incidental ID spelling.
          shape diagnostic = show (Probe.diagnosticReason diagnostic)
            ++ Probe.diagnosticCode diagnostic ++ Probe.diagnosticMessage diagnostic
            ++ show (Probe.diagnosticPath diagnostic) ++ show (Probe.diagnosticObligations diagnostic)
      List.sort (map shape (Probe.reportDiagnostics nested))
        `shouldBe` List.sort (map shape (Probe.reportDiagnostics baseline))
    it "does not replenish an explicit specialist budget when resuming the outer invocation" $ do
      -- Rec.runWith requests a smaller local allowance. Replenishing the
      -- invocation's allowance must not silently rewrite that explicit request.
      let source = "machine={\"done\"=>?x=>Rec.return(x)};"
          paused = inspect Probe.defaultOptions source "Rec.runWith(0)(machine)(\"done\")(3)"
      first <- checkpoint paused
      let resumed = Probe.resumeReport Probe.defaultOptions first
      _ <- checkpoint resumed
      case Probe.reportResult resumed of
        Probe.Stopped _ _ -> pure ()
        other -> fail ("outer resume bypassed the explicit zero specialist allowance: " ++ show other)
    mapM_ (\(title,source,query) -> it title $ steppedSources source query)
      [("reconstructs progressed checkpoints with a completed operand", "", "(?x=>x)(3)"),
       ("reconstructs nested application checkpoints without losing the outer call", "", "(?f=>f(3))(?x=>x)"),
       ("preserves absence for invalid scalar callees across checkpoints", "", "3(5)"),
       ("reconstructs empty-cloud checkpoints as a returned value", "", "{}"),
       ("reconstructs cloud members after completed siblings", "", "{(?x=>x)(3);(?y=>y)(5)}"),
       ("reconstructs association keys and outputs without losing siblings", "", "((?x=>x)(3))=>((?y=>y)(5))"),
       ("reconstructs precipitation over a cloud across checkpoints", "", "...{(?x=>x)(3);(?y=>y)(5)}"),
       ("reconstructs partial indexed products across checkpoints", "", "((?x=>x)(3),...{},5)"),
       ("preserves failed complete products across checkpoints", "", "[3,...{},5]"),
       ("preserves repeated query variables inside indexed products", "", "((?x,x)=>x)(?value,value):({3=>{}})(value)"),
       ("reconstructs successful guards across checkpoints", "", "((?x=>x)(7)):({3=>{}})(3)"),
       ("reconstructs failed guards across checkpoints", "", "7:({3=>{}})(5)"),
       ("reconstructs proved negation across checkpoints", "", "not ({}(3))"),
       ("reconstructs refuted negation across checkpoints", "", "not ((?x=>x)(3))"),
       ("retains callable alternatives when a beta body pauses", "", "{?x=>7;?x=>8}(3)"),
       ("retains argument alternatives when a beta body pauses", "", "(?x=>x)(...{3;5})"),
       ("preserves correlated guard alternatives across checkpoints", "", "(?v,v):...{({3=>{}})(v);({5=>{}})(v)}"),
       ("retains stopped siblings in cloud checkpoints", "", "(?f=>{1=>7;2=>f(3)})(?callee)"),
       ("retains demand lookup while ignoring an unrelated stopped row", "", "({1=>7;2=>(?f)(3)})(1)"),
       ("retains completed answers beside a stopped alternative across checkpoints", "", "(?f=>...{7;f(3)})(?callee)"),
       ("retains nested cloud guard and negation frames after a completed sibling", "", "{3;(7:not ({}(5)))}"),
       ("preserves inner binder shadowing through query checkpoint frames", "", "(?value,((?value=>value)(5))):({3=>{}})(value)"),
       ("retains query-local introduction sharing in progressed checkpoint source", "", "((?x,x)=>7)(?value,value)"),
       ("retains guard and negation semantics in progressed checkpoint source", "", "7:not ((?x,x)=>{})(3,5)"),
       ("retains module and qualified lookup semantics in progressed checkpoint source", "M=module M{f=?x=>x;};", "M.f(3)")]
    it "preserves an escaping shared variable across all checkpoint sources and later calls" $
      steppedSourcesWith (\saved -> do
        let constrain = "(?pair=>pair(1)(0):({3=>{}})(pair(0)))(" ++ saved ++ ")"
        Probe.reportResult (inspect Probe.defaultOptions "" constrain)
          `shouldBe` Probe.Success [Probe.Reusable "3"])
        "" "(?outside,(?ignored=>outside))"
    it "preserves admitted negative constraints through nested calls and checkpoints" $
      steppedSourcesWith (\saved -> do
        Probe.reportResult (inspect Probe.defaultOptions "" ("({3=>{}})(" ++ saved ++ ")"))
          `shouldBe` Probe.NoOutputs
        Probe.reportResult (inspect Probe.defaultOptions "" ("({5=>{}})(" ++ saved ++ ")"))
          `shouldBe` Probe.Success [Probe.Reusable "{}"]) ""
        "(?a=>a)(?x:not ({3=>{}})(x))"
    it "preserves shared pending obligations under later concrete callable refinements" $ do
      let query = "[?f(3),(f:({{3=>5}=>{}})(f))]"
          pauses = [inspect (Probe.defaultOptions { Probe.reductionLimit = limit }) "" query | limit <- [0..100]]
      expected <- stoppedSource (inspect Probe.defaultOptions "" query)
      pauses `shouldSatisfy` any (maybe False (const True) . Probe.reportCheckpoint)
      mapM_ (\paused -> do
        case Probe.reportCheckpoint paused of
          Nothing -> pure ()
          Just _ -> do
            saved <- stoppedSource paused
            restored <- stoppedSource (inspect Probe.defaultOptions "" saved)
            stable <- stoppedSource (inspect Probe.defaultOptions "" restored)
            stable `shouldBe` restored
            mapM_ (\candidate -> do
              actual <- instantiateSource restored candidate
              wanted <- instantiateSource expected candidate
              wanted `shouldBe` (if candidate == "{3=>5}"
                then Probe.Success [Probe.Reusable "{(0 => 5); (1 => {(3 => 5)})}"]
                else Probe.NoOutputs)
              actual `shouldBe` wanted)
              ["{}","{3=>5}","{3=>7}","{3=>5;4=>9}"]) pauses
    it "keeps concrete query-frame expectations independent of checkpoint reconstruction" $ do
      mapM_ (\(query,expected) -> Probe.reportResult (inspect Probe.defaultOptions "" query)
        `shouldBe` expected)
        [("{}",Probe.Success [Probe.Reusable "{}"]),
         ("[3,...{},5]",Probe.NoOutputs),
         ("7:({3=>{}})(5)",Probe.NoOutputs),
         ("not ({}(3))",Probe.Success [Probe.Reusable "{}"]),
         ("not ((?x=>x)(3))",Probe.NoOutputs),
         ("((?x,x)=>x)(?value,value):({3=>{}})(value)",Probe.Success [Probe.Reusable "3"])]
    it "reconstructs progressed named-allocation checkpoints without embedding another new" $ do
      let source = "tag=new;alias=tag;answer=(tag,alias);"
          identifiers = [UUID.fromWords 0 0 0 number | number <- [1..10]]
          baseline = State.runState
            (Probe.probeReportWith fresh Probe.defaultOptions "feedback-source-allocation" source "answer") identifiers
          pauses = [State.runState
            (Probe.probeReportWith fresh (Probe.defaultOptions { Probe.reductionLimit = limit })
              "feedback-source-allocation" source "answer") identifiers | limit <- [1..80]]
      pauses `shouldSatisfy` any (\(report,remaining) -> length remaining == 9
        && maybe False (const True) (Probe.reportCheckpoint report))
      mapM_ (\(paused,_) -> case Probe.reportCheckpoint paused of
        Nothing -> pure ()
        Just _ -> do
          saved <- stoppedSource paused
          let restored = State.runState
                (Probe.probeReportWith fresh Probe.defaultOptions "feedback-source-allocation" source saved) identifiers
          Probe.reportResult (fst restored) `shouldBe` Probe.reportResult (fst baseline)
          snd restored `shouldBe` snd baseline) pauses
    it "does not make an invalid root import valid by wrapping a budget checkpoint in a module" $ do
      let source = "M=module M{value=7;};A=import M;"
          query = "A.value"
          original = inspect Probe.defaultOptions source query
          paused = inspect (Probe.defaultOptions { Probe.reductionLimit = 0 }) source query
      saved <- stoppedSource paused
      let restored = inspect Probe.defaultOptions "" saved
      Probe.reportResult restored `shouldBe` Probe.reportResult original
      Probe.reportFailure restored `shouldBe` Probe.reportFailure original
  describe "local declaration refinement and reconstruction" $ do
    it "threads required uses through sequential local bindings" $ do
      let query = "let { x=free; required=({3=>{}})(x); answer=x; } in answer"
      Probe.reportResult (inspect Probe.defaultOptions "" query)
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "inherits an existing module import boundary without exporting local names" $ do
      let source = "T=module T{value=7;}; M=module M{answer=let{A=import T;}in A.value;};"
      Probe.reportResult (inspect Probe.defaultOptions source "M.answer")
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.reportResult (inspect Probe.defaultOptions source "M.A")
        `shouldBe` Probe.NoOutputs
    it "retains an enclosing module's import authority in reconstructed closures" $ do
      let source = "T=module T{value=7;}; M=module M{f=?x=>let{A=import T;}in A.value;};"
          original = inspect Probe.defaultOptions source "M.f"
      saved <- case Probe.reportResult original of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable module closure, got " ++ show other)
      Probe.reportResult (inspect Probe.defaultOptions source ("(" ++ saved ++ ")(0)"))
        `shouldBe` Probe.reportResult (inspect Probe.defaultOptions source "M.f(0)")
      Probe.reportResult (inspect Probe.defaultOptions source saved)
        `shouldBe` Probe.reportResult original
    it "does not equate root and module closures with different import authority" $ do
      let source = "T=module T{value=7;}; M=module M{f=?x=>let{A=import T;}in A.value;}; bad=?y=>let{A=import T;}in A.value;"
      Probe.reportResult (inspect Probe.defaultOptions source "({M.f=>7})(bad)")
        `shouldBe` Probe.NoOutputs
    it "preserves joint variable sharing through an authority carrier" $ do
      let source = "outside=free; T=module T{value=7;}; M=module M{f=?x=>let{A=import T;}in outside;};"
          report = inspect Probe.defaultOptions source "(outside,M.f)"
      saved <- case Probe.reportResult report of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable shared module closure, got " ++ show other)
      let query = "(?pair=>pair(1)(0):({3=>{}})(pair(0)))(" ++ saved ++ ")"
      Probe.reportResult (inspect Probe.defaultOptions source query)
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "does not turn local declarations into an import boundary" $ do
      let query = "let { M=module M{value=7;}; A=import M; } in A.value"
          result = inspect Probe.defaultOptions "" query
      Probe.reportFailure result `shouldBe` Just Probe.InvalidInput
    it "keeps independent alternatives when a local variable is refuted" $ do
      let query = "let { x=free; first=({3=>{}})(x); conflict=({4=>{}})(x); } in ...{x;7}"
      Probe.reportResult (inspect Probe.defaultOptions "" query)
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "compares private local binding names up to alpha-renaming" $ do
      let source = "f=?x=>let{a=x;}in a; g=?y=>let{b=y;}in b;"
      Probe.reportResult (inspect Probe.defaultOptions source "({f=>7})(g)")
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "canonicalizes local introductions independently of cloud order" $ do
      let source = "f=?u=>let{}in {1=>?a;2=>?b}; g=?v=>let{}in {2=>?y;1=>?x};"
      Probe.reportResult (inspect Probe.defaultOptions source "({f=>7})(g)")
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "distinguishes shared local variables from independent ones" $ do
      let source = "f=?u=>let{}in {1=>?a;2=>a}; g=?v=>let{}in {1=>?x;2=>?y};"
      Probe.reportResult (inspect Probe.defaultOptions source "({f=>7})(g)")
        `shouldBe` Probe.NoOutputs
    it "preserves enclosing captures through local declarations" $ do
      let query = "(?outer => let { alias=outer; } in alias)(9)"
      Probe.reportResult (inspect Probe.defaultOptions "" query)
        `shouldBe` Probe.Success [Probe.Reusable "9"]
    it "retains a sound result or reusable suspension for inverse local bodies" $ do
      let report = inspect Probe.defaultOptions
            "f=?x=>let{}in x; r=f(?v)=>v;" "r(3)"
      case Probe.reportResult report of
        Probe.Success [Probe.Reusable "3"] -> pure ()
        Probe.Stopped (Probe.Reusable saved) _ -> do
          Parser.parseExpression "inverse-let" saved `shouldSatisfy` isRight
          Probe.reportFailure report `shouldBe` Nothing
          let restored = inspect Probe.defaultOptions "f=?x=>let{}in x; r=f(?v)=>v;" saved
          again <- stoppedSource restored
          again `shouldBe` saved
          Probe.reportFailure restored `shouldBe` Nothing
        other -> fail ("inverse local body lost its relational obligation: " ++ show other)
    it "retains local refinements in captured callable results" $ do
      let source = "f=let { x=free; required=({3=>{}})(x); } in (?unused=>x);"
          report = inspect Probe.defaultOptions source "f"
      saved <- case Probe.reportResult report of
        Probe.Success [Probe.Reusable expression] -> pure expression
        Probe.Constrained [Probe.Reusable expression] -> pure expression
        other -> fail ("expected reusable captured result, got " ++ show other)
      Probe.reportResult (inspect Probe.defaultOptions source ("(" ++ saved ++ ")(0)"))
        `shouldBe` Probe.Success [Probe.Reusable "3"]
      Probe.reportResult (inspect Probe.defaultOptions source saved)
        `shouldBe` Probe.reportResult report
  describe "proof-only branch elimination feedback" $ do
    it "explains a proved closed-key mismatch without changing absence" $
      expectAbsenceCode "" "({1=>7})(2)" "proved_mismatch"
    it "explains an empty relation lookup without inventing a value" $
      expectAbsenceCode "" "({})(3)" "absent_lookup"
    it "explains exclusion of a primitive from callable operands" $
      expectAbsenceCode "" "5(3)" "invalid_operand"
    it "keeps a proved failed lookup usable by negation" $ do
      let query = "7:not ({1=>7})(2)"
          ordinary = inspect (Probe.defaultOptions { Probe.traceRefutations = True }) "" query
          quiet = inspect ((Probe.defaultOptions { Probe.traceRefutations = True }) { Probe.diagnosticLimit = 0 }) "" query
      Probe.reportResult ordinary `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.reportResult quiet `shouldBe` Probe.reportResult ordinary
    it "does not propagate unrelated module-internal elimination history" $ do
      let source = "M=module M{accept={1=>7};internalMiss=({2=>9})(3);};"
          report = inspect (Probe.defaultOptions { Probe.traceRefutations = True }) source "M.accept(1)"
      Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "7"]
      filter ((== "proved_mismatch") . Probe.diagnosticCode)
        (Probe.reportDiagnostics report) `shouldSatisfy` null
    it "does not explain internal export-key scanning as caller branch failure" $ do
      let report = inspect (Probe.defaultOptions { Probe.traceRefutations = True })
            "M=module M{first=7; second=9;};" "M.first"
      Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.reportDiagnostics report `shouldBe` []
    it "retains why-not feedback for caller arguments to an exported relation" $
      expectAbsenceCode "M=module M{accept={1=>7};internalMiss=({2=>9})(3);};"
        "M.accept(2)" "proved_mismatch"
    it "retains operand-exclusion feedback caused by a module caller" $
      expectAbsenceCode "M=module M{apply=?f=>f(3);};" "M.apply(5)" "invalid_operand"
    it "retains successful siblings while explaining a rejected callable alternative" $ do
      let query = "(...{5; {3=>7}})(3)"
          report = inspect (Probe.defaultOptions { Probe.traceRefutations = True }) "" query
          quiet = inspect ((Probe.defaultOptions { Probe.traceRefutations = True }) { Probe.diagnosticLimit = 0 }) "" query
      Probe.reportResult report `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.reportResult quiet `shouldBe` Probe.reportResult report
      map Probe.diagnosticCode (Probe.reportDiagnostics report) `shouldSatisfy` elem "invalid_operand"
      Probe.reportDiagnostics quiet `shouldBe` []
      Probe.reportTruncated quiet `shouldBe` True
    it "bounds proof explanations independently of semantic outcomes" $ do
      let query = "({1=>7; 2=>9; 3=>11})(4)"
          report = inspect ((Probe.defaultOptions { Probe.traceRefutations = True }) { Probe.diagnosticLimit = 1,
            Probe.diagnosticFrameLimit = 0 }) "" query
      Probe.reportResult report `shouldBe` Probe.NoOutputs
      length (Probe.reportDiagnostics report) `shouldBe` 1
      map Probe.diagnosticPath (Probe.reportDiagnostics report) `shouldBe` [[]]
      Probe.reportTruncated report `shouldBe` True
    it "resumes a zero-budget checkpoint to the uninterrupted finite answer" $ do
      source <- fixture "finite"
      let paused = inspect (Probe.defaultOptions { Probe.reductionLimit = 0 }) source "answer"
      saved <- checkpoint paused
      Probe.reportResult (Probe.resumeReport Probe.defaultOptions saved)
        `shouldBe` Probe.reportResult (inspect Probe.defaultOptions source "answer")
    it "preserves completed nominal allocations across every small budget cut" $ do
      -- Each run receives the same ten distinct identities. Replaying even one
      -- completed source declaration consumes an extra identity and is visible.
      let source = "tag=new;alias=tag;answer=(tag,alias);"
          identifiers = [UUID.fromWords 0 0 0 number | number <- [1..10]]
          uninterrupted = State.runState
            (Probe.probeReportWith fresh Probe.defaultOptions "feedback-cuts" source "answer") identifiers
          pauses = [State.runState
            (Probe.probeReportWith fresh (Probe.defaultOptions { Probe.reductionLimit = limit })
              "feedback-cuts" source "answer") identifiers | limit <- [0..80]]
      pauses `shouldSatisfy` any (\(report,remaining) -> length remaining == 9
        && maybe False (const True) (Probe.reportCheckpoint report))
      mapM_ (\(paused,afterPause) -> do
        resumed <- case Probe.reportCheckpoint paused of
          Nothing -> pure (paused,afterPause)
          Just saved -> pure (State.runState (Probe.resumeReportWith fresh Probe.defaultOptions saved) afterPause)
        Probe.reportResult (fst resumed) `shouldBe` Probe.reportResult (fst uninterrupted)
        snd resumed `shouldBe` snd uninterrupted) pauses
    it "retains a stable checkpoint when resumed again with no extra allowance" $ do
      source <- fixture "finite"
      let paused = inspect (Probe.defaultOptions { Probe.reductionLimit = 0 }) source "answer"
      first <- checkpoint paused
      let pausedAgain = Probe.resumeReport (Probe.defaultOptions { Probe.reductionLimit = 0 }) first
      second <- checkpoint pausedAgain
      Probe.reportResult (Probe.resumeReport Probe.defaultOptions second)
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "does not replay allocation before an unsupported structural match" $ do
      -- Constructing the pattern is inert, but matching its first tuple field
      -- can allocate before the later association-versus-rule obligation stops.
      -- A sound preflight may suspend before allocation. If work already ran,
      -- its reconstructed continuation must not repeat that allocation.
      let source = "r=(?k => ((?v:new), (?a=>a)))=>v;"
          query = "r((1 => (3,(?b=>b))))"
          identifiers = [UUID.fromWords 0 0 0 number | number <- [1..10]]
          (first,afterFirst) = State.runState
            (Probe.probeReportWith fresh Probe.defaultOptions "feedback-match-allocation" source query) identifiers
      saved <- stoppedSource first
      let (second,afterSecond) = State.runState
            (Probe.probeReportWith fresh Probe.defaultOptions "feedback-match-allocation" source saved) afterFirst
      _ <- stoppedSource second
      afterSecond `shouldBe` afterFirst

fixture :: String -> IO String
fixture name = readFile ("test/next-feedback/" ++ name ++ ".exfol")

inspect :: Probe.Options -> String -> String -> Probe.Report
inspect options = Probe.probeReport options "feedback"

allocated :: Probe.Options -> String -> Probe.Report
allocated options query = fst (State.runState
  (Probe.probeReportWith fresh options "feedback-nominal" "" query)
  [UUID.fromWords 0 0 0 number | number <- [1..10]])

fresh :: State.State [UUID.UUID] (Either String UUID.UUID)
fresh = do
  remaining <- State.get
  case remaining of
    [] -> pure (Left "test UUID source exhausted")
    value:rest -> State.put rest >> pure (Right value)

checkpoint :: Probe.Report -> IO Probe.InspectionCheckpoint
checkpoint report = case Probe.reportCheckpoint report of
  Just saved -> pure saved
  Nothing -> fail ("expected a resumable checkpoint, got " ++ show (Probe.reportResult report))

steppedSources :: String -> String -> IO ()
steppedSources = steppedSourcesWith (const (pure ()))

-- Narrow the one saved unknown in this fixture. This is syntax substitution,
-- not a host implementation of solving: the shared evaluator checks each case.
instantiateSource :: String -> String -> IO Probe.Result
instantiateSource source candidate = do
  expression <- either (fail . show) pure (Parser.parseExpression "saved" source)
  replacement <- either (fail . show) pure (Parser.parseExpression "candidate" candidate)
  freeCount expression `shouldBe` 1
  let replace node = case node of
        Syntax.Free -> replacement
        Syntax.Apply f a -> Syntax.Apply (replace f) (replace a)
        Syntax.Associate p r -> Syntax.Associate (replace p) (replace r)
        Syntax.Choice xs -> Syntax.Choice (map replace xs)
        Syntax.Guard x c -> Syntax.Guard (replace x) (replace c)
        Syntax.Not x -> Syntax.Not (replace x)
        Syntax.Select x -> Syntax.Select (replace x)
        Syntax.Let declarations body -> Syntax.Let (map declaration declarations) (replace body)
        Syntax.Module name declarations -> Syntax.Module name (map declaration declarations)
        _ -> node
      declaration node = case node of
        Syntax.Bind name value -> Syntax.Bind name (replace value)
        Syntax.Namespace name children -> Syntax.Namespace name (map declaration children)
        Syntax.Spread value -> Syntax.Spread (replace value)
        Syntax.AnnotatedDeclaration annotations value -> Syntax.AnnotatedDeclaration annotations (declaration value)
  pure (Probe.reportResult (inspect Probe.defaultOptions "" (Syntax.renderExpression (replace expression))))
  where
    freeCount expression = case expression of
      Syntax.Free -> 1 :: Int
      Syntax.Apply f a -> freeCount f + freeCount a
      Syntax.Associate p r -> freeCount p + freeCount r
      Syntax.Choice xs -> sum (map freeCount xs)
      Syntax.Guard x c -> freeCount x + freeCount c
      Syntax.Not x -> freeCount x
      Syntax.Select x -> freeCount x
      Syntax.Let declarations body -> sum (map declarationCount declarations) + freeCount body
      Syntax.Module _ declarations -> sum (map declarationCount declarations)
      _ -> 0
    declarationCount declaration = case declaration of
      Syntax.Bind _ value -> freeCount value
      Syntax.Namespace _ children -> sum (map declarationCount children)
      Syntax.Spread value -> freeCount value
      Syntax.AnnotatedDeclaration _ target -> declarationCount target

steppedSourcesWith :: (String -> IO ()) -> String -> String -> IO ()
steppedSourcesWith check source query = do
  let original = inspect Probe.defaultOptions source query
      pauses = [inspect (Probe.defaultOptions { Probe.reductionLimit = limit }) source query | limit <- [0..100]]
  pauses `shouldSatisfy` any (maybe False (const True) . Probe.reportCheckpoint)
  mapM_ (\(limit,paused) -> case Probe.reportCheckpoint paused of
    Nothing -> pure ()
    Just _ -> do
      saved <- stoppedSource paused
      check saved
      let restored = inspect Probe.defaultOptions source saved
      if Probe.reportResult restored == Probe.reportResult original then pure ()
        else fail ("checkpoint mismatch at budget " ++ show limit ++ " for " ++ query
          ++ "\nsource: " ++ saved ++ "\nexpected: " ++ show (Probe.reportResult original)
          ++ "\nactual: " ++ show (Probe.reportResult restored))
      continuation <- checkpoint paused
      resumed <- Probe.resumeReportWith (pure (Right (UUID.fromWords 0 0 0 1))) Probe.defaultOptions continuation
      Probe.reportResult resumed `shouldBe` Probe.reportResult original
      case Probe.reportResult restored of
        Probe.Success values -> stableValues values
        Probe.Constrained values -> stableValues values
        _ -> pure ()) (zip [0 :: Int ..] pauses)
  where
    stableValues values = mapM_ (\value -> case value of
          Probe.Reusable reconstructed ->
            Probe.reportResult (inspect Probe.defaultOptions source reconstructed)
              `shouldSatisfy` (\result -> result == Probe.Success [Probe.Reusable reconstructed]
                || result == Probe.Constrained [Probe.Reusable reconstructed])
          Probe.Unavailable explanation -> fail ("checkpoint result could not reconstruct: " ++ explanation)) values

expectAbsenceCode :: String -> String -> String -> IO ()
expectAbsenceCode source query code = do
  let report = inspect (Probe.defaultOptions { Probe.traceRefutations = True }) source query
      quiet = inspect ((Probe.defaultOptions { Probe.traceRefutations = True }) { Probe.diagnosticLimit = 0 }) source query
  Probe.reportResult report `shouldBe` Probe.NoOutputs
  Probe.reportResult quiet `shouldBe` Probe.NoOutputs
  map Probe.diagnosticCode (Probe.reportDiagnostics report) `shouldSatisfy` elem code

occurrences :: String -> String -> Int
occurrences needle = length . filter (List.isPrefixOf needle) . List.tails

stoppedSource :: Probe.Report -> IO String
stoppedSource report = case Probe.reportResult report of
  Probe.Stopped (Probe.Reusable source) _ -> pure source
  other -> fail ("expected reusable unfinished work, got " ++ show other)

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight _ = False

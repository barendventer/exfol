{-# LANGUAGE GADTs #-}

-- | Pure, versioned agent-facing inspection. This module never runs an effect
-- handler. Refused work is distinct from a successful query with no outputs.
module Exfol.Next.Probe (Result (..), Output (..), probe, probeWith, probeSnapshot, renderJSON, Options (..), defaultOptions, Report (..), probeReport, probeReportWith, renderReportJSON, InspectionDiagnostic (..), FailureKind (..), StopReason (..), InspectionCheckpoint, resumeReport, resumeReportWith, probeReportProfiled, probeReportProfiledWith) where

import qualified Exfol.Next.Profile as Profile
import qualified Data.Char as Char
import qualified Data.List as List
import qualified Data.Functor.Identity as Identity
import qualified Exfol.Fresh.Source as Fresh
import Exfol.Next.Feedback (InspectionDiagnostic (..), FailureKind (..), StopReason (..))
import Exfol.Next.Evaluation (InspectionCheckpoint)
import qualified Exfol.Next.Evaluation as Evaluation
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Format as Format
import qualified Exfol.Next.Syntax as Syntax
import qualified Numeric

-- | A rendered value or saved computation may lack a usable scoped representation.
data Output where
  Reusable :: String -> Output
  Unavailable :: String -> Output
  deriving (Eq, Show)

data Result where
  Success :: [Output] -> Result
  Constrained :: [Output] -> Result
  Stopped :: Output -> String -> Result
  Partial :: [Output] -> Output -> String -> Result
  NoOutputs :: Result
  ParseError :: String -> String -> Result
  InputError :: String -> Result
  Refused :: String -> Result
  deriving (Eq, Show)

-- | Invocation containment is independent of proof of absence.
data Options = Options { reductionLimit :: Int, diagnosticLimit :: Int, diagnosticFrameLimit :: Int, diagnosticTraversalLimit :: Int, traceRefutations :: Bool } deriving (Eq, Show)

defaultOptions :: Options
defaultOptions = Options 20000000 32 8 4096 False

-- | Diagnostics describe observation, never semantic associations or residuals.
data Report = Report
  { reportResult :: Result
  , reportDiagnostics :: [Evaluation.InspectionDiagnostic]
  , reportTruncated :: Bool
  , reportFailure :: Maybe Evaluation.FailureKind
  , reportOptions :: Options
  , reportCheckpoint :: Maybe InspectionCheckpoint
  } deriving (Show)

probeReport :: Options -> FilePath -> String -> String -> Report
probeReport options path source query = Identity.runIdentity
  (probeReportWith Fresh.unavailable options path source query)

probeReportWith :: Monad m => Fresh.Source m -> Options -> FilePath -> String -> String -> m Report
probeReportWith allocator options path source query
  | any (< 0) [reductionLimit options, diagnosticLimit options, diagnosticFrameLimit options, diagnosticTraversalLimit options] =
      pure (finalizeReport (Report (InputError "inspection limits must be nonnegative") [] False (Just InvalidInput) options Nothing))
  | otherwise = case Parser.parseProgram path source of
    Left problem -> pure (finalizeReport (Report (ParseError "source" (show problem)) [] False Nothing options Nothing))
    Right program -> case Parser.parseExpression (path ++ ":query") query of
      Left problem -> pure (finalizeReport (Report (ParseError "query" (show problem)) [] False Nothing options Nothing))
      Right expression -> do
        detailed <- Evaluation.inspectValuesDetailedWith allocator
          (Evaluation.defaultInspectionOptions { Evaluation.reductionLimit = reductionLimit options, Evaluation.diagnosticLimit = diagnosticLimit options, Evaluation.diagnosticFrameLimit = diagnosticFrameLimit options, Evaluation.diagnosticTraversalLimit = diagnosticTraversalLimit options, Evaluation.traceRefutations = traceRefutations options }) program expression
        pure (fromDetailed options detailed)

-- | Resume an opaque cooperative checkpoint without replaying its source program.
resumeReport :: Options -> InspectionCheckpoint -> Report
resumeReport options checkpoint = Identity.runIdentity (resumeReportWith Fresh.unavailable options checkpoint)

resumeReportWith :: Monad m => Fresh.Source m -> Options -> InspectionCheckpoint -> m Report
resumeReportWith allocator options checkpoint
  | any (< 0) [reductionLimit options, diagnosticLimit options, diagnosticFrameLimit options, diagnosticTraversalLimit options] =
      pure (finalizeReport (Report (InputError "inspection limits must be nonnegative") [] False (Just InvalidInput) options Nothing))
  | otherwise = fromDetailed options <$> Evaluation.resumeInspectionWith allocator
    (Evaluation.defaultInspectionOptions { Evaluation.reductionLimit = reductionLimit options,
      Evaluation.diagnosticLimit = diagnosticLimit options, Evaluation.diagnosticFrameLimit = diagnosticFrameLimit options, Evaluation.diagnosticTraversalLimit = diagnosticTraversalLimit options, Evaluation.traceRefutations = traceRefutations options }) checkpoint

fromDetailed :: Options -> Either Evaluation.InspectionFailure Evaluation.InspectionReport -> Report
fromDetailed options detailed = case detailed of
  Left failure -> finalizeReport (Report (Refused (Evaluation.failureMessage failure))
    (Evaluation.failureDiagnostics failure) (Evaluation.failureDiagnosticsTruncated failure)
    (Just (Evaluation.failureKind failure)) options Nothing)
  Right result -> finalizeReport (Report (inspectionResult (Evaluation.reportBindings result) (Evaluation.reportInspection result))
    (Evaluation.reportDiagnostics result) (Evaluation.reportDiagnosticsTruncated result) Nothing options
    (Evaluation.reportCheckpoint result))

-- Reconstruction reporting consumes no solver allowance and never changes the
-- successful/contingent result. One configured cap covers all diagnostic sources.
finalizeReport :: Report -> Report
finalizeReport report = report
  { reportDiagnostics = take limit (map trimPath entries)
  , reportTruncated = reportTruncated report || length entries > limit || framesTruncated || any ((> frameLimit) . length . diagnosticPath) entries
  }
  where
    frameLimit = max 0 (diagnosticFrameLimit (reportOptions report))
    trimPath diagnostic = diagnostic { diagnosticPath = take frameLimit (diagnosticPath diagnostic) }
    limit = max 0 (diagnosticLimit (reportOptions report))
    framesTruncated = case reportResult report of
      ParseError {} -> diagnosticFrameLimit (reportOptions report) == 0
      _ -> False
    auxiliary = case reportResult report of
      ParseError stage message -> [InspectionDiagnostic ParseFailure "parse_error" message
        (take (max 0 (diagnosticFrameLimit (reportOptions report))) [stage]) [] []]
      InputError message -> [InspectionDiagnostic InvalidInvocation "input_error" message [] [] []]
      _ -> []
    entries = reportDiagnostics report ++ auxiliary ++ [InspectionDiagnostic ReconstructionUnavailable
      "reconstruction_unavailable" message [] [] [] | Unavailable message <- outputs]
    outputs = case reportResult report of
      Success values -> values
      Constrained values -> values
      Stopped residual _ -> [residual]
      Partial values residual _ -> residual:values
      _ -> []

inspectionResult :: [([String], [Evaluation.Value])] -> Evaluation.Inspection -> Result
inspectionResult bindings inspection = fst (inspectionResultWith
  (\value -> (Evaluation.reconstructValueIn bindings value, Profile.emptyProfile))
  (\values -> (Evaluation.reconstructValuesIn bindings values, Profile.emptyProfile))
  (\saved -> (Evaluation.reconstructLookupIn bindings saved, Profile.emptyProfile)) inspection)

-- Follow the ordinary reconstruction topology once: joint constrained results,
-- separate closed outputs, and one residual. Rendering consumes no reductions.
inspectionResultWith :: (Evaluation.Value -> (Either String Syntax.Expression, Profile.Profile))
  -> ([Evaluation.Value] -> (Either String Syntax.Expression, Profile.Profile))
  -> (Evaluation.SavedLookup -> (Either String Syntax.Expression, Profile.Profile))
  -> Evaluation.Inspection -> (Result, Profile.Profile)
inspectionResultWith one joint saved inspection = case Evaluation.inspectionOutcome inspection of
  Just (Evaluation.StoppedOutcome lookupValue) -> let (output, cost) = reconstruct (saved lookupValue)
    in (Stopped output "some work remains unresolved", cost)
  Just (Evaluation.MixedOutcome values lookupValue) ->
    let (rendered, cost) = outputs values
        (residual, residualCost) = reconstruct (saved lookupValue)
    in (Partial rendered residual "some alternatives remain unresolved; the residual retains the whole expression", Profile.merge cost residualCost)
  Just (Evaluation.CompleteOutcome []) -> (NoOutputs, Profile.emptyProfile)
  Just (Evaluation.CompleteOutcome values) -> let (rendered,cost) = outputs values
    in ((if any Evaluation.hasLogicalContext values then Constrained else Success) rendered, cost)
  Nothing -> (Refused "internal evaluation error: result context was not reified", Profile.emptyProfile)
  where
    outputs values
      | any Evaluation.hasLogicalContext values = let (output,cost) = reconstruct (joint values) in ([output],cost)
      | otherwise = foldr collect ([],Profile.emptyProfile) (map (reconstruct . one) values)
    collect (output,cost) (rest,remaining) = (output:rest,Profile.merge cost remaining)
    reconstruct (expression,cost) = (either Unavailable (Reusable . Format.formatExpression) expression,cost)

-- | Opt-in bounded observations, returned independently of the ordinary report.
-- Parsing/rendering are host work and deliberately have no invented reductions.
-- Allocation, failure, pause and reconstruction follow the same actions once.
probeReportProfiled :: Options -> FilePath -> String -> String -> (Report, Profile.Profile)
probeReportProfiled options path source query = Identity.runIdentity
  (probeReportProfiledWith Fresh.unavailable options path source query)

probeReportProfiledWith :: Monad m => Fresh.Source m -> Options -> FilePath -> String -> String -> m (Report, Profile.Profile)
probeReportProfiledWith allocator options path source query
  | any (< 0) [reductionLimit options, diagnosticLimit options, diagnosticFrameLimit options, diagnosticTraversalLimit options] =
      pure (finalizeReport (Report (InputError "inspection limits must be nonnegative") [] False (Just InvalidInput) options Nothing), Profile.emptyProfile)
  | otherwise = case Parser.parseProgram path source of
    Left problem -> pure (finalizeReport (Report (ParseError "source" (show problem)) [] False Nothing options Nothing), Profile.emptyProfile)
    Right program -> case Parser.parseExpression (path ++ ":query") query of
      Left problem -> pure (finalizeReport (Report (ParseError "query" (show problem)) [] False Nothing options Nothing), Profile.emptyProfile)
      Right expression -> do
        (detailed,cost) <- Evaluation.inspectValuesDetailedProfiledWith allocator
          (Evaluation.defaultInspectionOptions { Evaluation.reductionLimit = reductionLimit options, Evaluation.diagnosticLimit = diagnosticLimit options, Evaluation.diagnosticFrameLimit = diagnosticFrameLimit options, Evaluation.diagnosticTraversalLimit = diagnosticTraversalLimit options, Evaluation.traceRefutations = traceRefutations options }) program expression
        pure $ case detailed of
          Left _ -> (fromDetailed options detailed,cost)
          Right result ->
            let bindings = Evaluation.reportBindings result
                (outcome,reconstruction) = inspectionResultWith
                  (Evaluation.reconstructValueInProfiled bindings)
                  (Evaluation.reconstructValuesInProfiled bindings)
                  (Evaluation.reconstructLookupInProfiled bindings) (Evaluation.reportInspection result)
                report = finalizeReport (Report outcome (Evaluation.reportDiagnostics result)
                  (Evaluation.reportDiagnosticsTruncated result) Nothing options (Evaluation.reportCheckpoint result))
            in (report,Profile.merge cost reconstruction)

-- | Additive v1 diagnostics; old rendering remains available to existing callers.
renderReportJSON :: Report -> String
renderReportJSON report = init (renderJSONStatus (failureStatus <$> reportFailure report) (reportResult report)) ++
  ",\"diagnostics\":[" ++ List.intercalate "," (take entryLimit entries) ++
  "],\"diagnostics_truncated\":" ++ (if reportTruncated report || length entries > entryLimit || supplementalFramesTruncated || any ((> frameLimit) . length . diagnosticPath) (reportDiagnostics report) then "true" else "false") ++
  ",\"failure_kind\":" ++ maybe "null" (string . failureStatus) (reportFailure report) ++
  ",\"checkpoint\":" ++ (case reportCheckpoint report of Nothing -> "null"; Just _ -> "\"in_process_only\"") ++ "}"
  where
    frameLimit = max 0 (diagnosticFrameLimit (reportOptions report))
    entryLimit = max 0 (diagnosticLimit (reportOptions report))
    supplementalFramesTruncated = case reportResult report of
      ParseError {} -> diagnosticFrameLimit (reportOptions report) == 0
      _ -> False
    entries = map diagnostic (reportDiagnostics report) ++ supplemental (reportResult report)
    supplemental result = case result of
      ParseError stage message -> if reported "parse_error" then [] else [plain "parse_error" message [stage]]
      InputError message -> if reported "input_error" then [] else [plain "input_error" message []]
      Success values -> unavailable values
      Constrained values -> unavailable values
      Stopped residual _ -> unavailable [residual]
      Partial values residual _ -> unavailable (residual:values)
      _ -> []
    reported code = any ((== code) . diagnosticCode) (reportDiagnostics report)
    unavailable values
      | any ((== "reconstruction_unavailable") . diagnosticCode) (reportDiagnostics report) = []
      | otherwise = [plain "reconstruction_unavailable" message [] | Unavailable message <- values]
    plain code message path = "{\"code\":" ++ string code ++ ",\"message\":" ++ string message ++
      ",\"path\":" ++ strings (take (max 0 (diagnosticFrameLimit (reportOptions report))) path) ++ ",\"variables\":[],\"obligations\":[]}"
    diagnostic item = "{\"code\":" ++ string (Evaluation.diagnosticCode item) ++
      ",\"message\":" ++ string (Evaluation.diagnosticMessage item) ++
      ",\"path\":" ++ strings (take frameLimit (Evaluation.diagnosticPath item)) ++
      ",\"variables\":[" ++ List.intercalate "," (map show (Evaluation.diagnosticVariables item)) ++
      "],\"obligations\":" ++ strings (Evaluation.diagnosticObligations item) ++ "}"
    strings items = "[" ++ List.intercalate "," (map string items) ++ "]"

-- | Parse source and query independently, then evaluate in source lexical scope.
-- Annotations retain their advisory meaning; this probe does not execute checks.
--
-- >>> probe "example" "x = {};" "x"
-- Success [Reusable "{}"]
-- >>> probe "example" "" "...{}"
-- NoOutputs
-- >>> case probe "example" "f = free;" "f(5)" of Stopped (Reusable _) _ -> True; _ -> False
-- True
probe :: FilePath -> String -> String -> Result
probe path source query = Identity.runIdentity (probeWith Fresh.unavailable path source query)

-- | Inject construction-time nominal allocation without installing external
-- execution handlers. Reusable sources refer to the original extraction scope.
probeWith :: Monad m => Fresh.Source m -> FilePath -> String -> String -> m Result
probeWith = probeInWith True

-- | Observe a detached snapshot of the current solution space. Unlike 'probe',
-- reconstructed source has no external binding paths: it cannot replace a shared
-- binding while preserving future refinements in the original scope. Values
-- which cannot close report unavailable reconstruction. Evaluation, completion
-- and constrained-result classification are unchanged; no effects are executed.
probeSnapshot :: FilePath -> String -> String -> Result
probeSnapshot path source query = Identity.runIdentity
  (probeInWith False Fresh.unavailable path source query)

probeInWith :: Monad m => Bool -> Fresh.Source m -> FilePath -> String -> String -> m Result
probeInWith scoped allocator path source query = case Parser.parseProgram path source of
  Left problem -> pure (ParseError "source" (show problem))
  Right program -> case Parser.parseExpression (path ++ ":query") query of
    Left problem -> pure (ParseError "query" (show problem))
    Right expression -> do
      result <- Evaluation.inspectValuesWith allocator program expression
      pure $ case result of
        Left problem -> Refused problem
        Right (extractionBindings, inspection) ->
          let bindings = if scoped then extractionBindings else []
          in case Evaluation.inspectionOutcome inspection of
          Just (Evaluation.StoppedOutcome saved) -> Stopped
            (case Evaluation.reconstructLookupIn bindings saved of
              Left problem -> Unavailable problem
              Right sourceExpression -> Reusable (Format.formatExpression sourceExpression))
            "application of an unresolved logical variable remains unresolved"
          Just (Evaluation.MixedOutcome values saved) -> Partial
            (if any Evaluation.hasLogicalContext values then [case Evaluation.reconstructValuesIn bindings (map snapshot values) of
                Left problem -> Unavailable problem
                Right sourceExpression -> Reusable (Format.formatExpression sourceExpression)]
              else map (reconstruct bindings) values)
            (case Evaluation.reconstructLookupIn bindings saved of
              Left problem -> Unavailable problem
              Right sourceExpression -> Reusable (Format.formatExpression sourceExpression))
            "some alternatives remain unresolved; the residual retains the whole expression"
          Just (Evaluation.CompleteOutcome []) -> NoOutputs
          Just (Evaluation.CompleteOutcome values)
            | any Evaluation.hasLogicalContext values -> Constrained [case Evaluation.reconstructValuesIn bindings (map snapshot values) of
                Left problem -> Unavailable problem
                Right sourceExpression -> Reusable (Format.formatExpression sourceExpression)]
            | otherwise -> Success (map (reconstruct bindings) values)
          Nothing -> Refused "internal evaluation error: result context was not reified"
  where
    -- Discharge closed proof substitutions only for an explicitly detached
    -- snapshot. Classification above still observes the original joint result.
    snapshot = if scoped then id else Evaluation.project
    reconstruct bindings value = case Evaluation.reconstructValueIn bindings (snapshot value) of
      Left problem -> Unavailable problem
      Right expression -> Reusable (Format.formatExpression expression)

-- | Protocol version 1. An unavailable representation is never a residual source
-- claim. Stopped work has a separate residual field and no successful values.
-- Refusals do not expose partially completed alternatives.
renderJSON :: Result -> String
renderJSON = renderJSONStatus Nothing

renderJSONStatus :: Maybe String -> Result -> String
renderJSONStatus status result = "{\"protocol\":\"exfol.probe\",\"version\":1,\"annotations\":\"unexecuted\"," ++ body ++ "}"
  where
    body = case result of
      Stopped residual message -> "\"status\":\"stopped\",\"values\":[],\"residual\":" ++ output residual ++ ",\"message\":" ++ string message
      Partial values residual message -> "\"status\":\"partial\",\"values\":[" ++ List.intercalate "," (map output values) ++ "]"
        ++ ",\"residual\":" ++ output residual ++ ",\"message\":" ++ string message
      Constrained outputs -> "\"status\":\"constrained\",\"values\":[" ++ List.intercalate "," (map output outputs) ++ "]"
      Success outputs -> "\"status\":\"success\",\"values\":[" ++ List.intercalate "," (map output outputs) ++ "]"
      NoOutputs -> "\"status\":\"no_outputs\",\"values\":[]"
      ParseError stage message -> "\"status\":\"parse_error\",\"stage\":" ++ string stage ++ ",\"message\":" ++ string message
      InputError message -> "\"status\":\"input_error\",\"message\":" ++ string message
      Refused message -> "\"status\":" ++ string (maybe "refused" id status) ++ ",\"message\":" ++ string message
    output (Reusable source) = "{\"reconstruction\":\"available\",\"source\":" ++ string source ++ "}"
    output (Unavailable message) = "{\"reconstruction\":\"unavailable\",\"message\":" ++ string message ++ "}"

failureStatus :: FailureKind -> String
failureStatus kind = case kind of
  InvalidInput -> "input_error"
  ImplementationError -> "implementation_error"
  ResourceStop -> "resource_stop"
  UnsupportedEvaluation -> "refused"

-- JSON escapes differ from Haskell string escapes (notably control characters).
string :: String -> String
string text = "\"" ++ concatMap escape text ++ "\""
  where
    escape '"' = "\\\""
    escape '\\' = "\\\\"
    escape character
      | Char.ord character < 32 = let digits = Numeric.showHex (Char.ord character) ""
        in "\\u" ++ replicate (4 - length digits) '0' ++ digits
      | otherwise = [character]

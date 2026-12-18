-- | Small, evaluator-independent inspection contracts. Tooling can read this
-- module without depending on logical contexts, saved work or evaluator state.
-- Diagnostics are nonsemantic: they never establish success or failure.
module Exfol.Next.Feedback
  ( InspectionOptions (..), defaultInspectionOptions
  , FailureKind (..), StopReason (..)
  , InspectionDiagnostic (..), InspectionFailure (..)
  ) where

-- | Resource policy and bounded, nonsemantic diagnostic presentation.
data InspectionOptions = InspectionOptions
  { reductionLimit :: Int
  , diagnosticLimit :: Int
  , diagnosticFrameLimit :: Int
  , diagnosticTraversalLimit :: Int
  , traceRefutations :: Bool
  } deriving (Eq, Show)

defaultInspectionOptions :: InspectionOptions
defaultInspectionOptions = InspectionOptions 20000000 32 8 4096 False

data FailureKind = InvalidInput | ImplementationError | ResourceStop | UnsupportedEvaluation
  deriving (Eq, Show)
data StopReason = ReductionBudget | UnsupportedMatching | UnsupportedInverse
  | UnsupportedGuard | AllocationDependency | UnresolvedApplication
  | UnsupportedNormalization | UnsupportedLiteralEquality | ReconstructionUnavailable
  | InvalidInvocation | ParseFailure | ExplicitEvaluationBudget
  | ProvedMismatch | AbsentLookup | InvalidOperand
  deriving (Eq, Show)
data InspectionDiagnostic = InspectionDiagnostic
  { diagnosticReason :: StopReason
  , diagnosticCode :: String
  , diagnosticMessage :: String
  , diagnosticPath :: [String]
  , diagnosticVariables :: [Int]
  , diagnosticObligations :: [String]
  } deriving (Eq, Show)
data InspectionFailure = InspectionFailure
  { failureKind :: FailureKind
  , failureMessage :: String
  , failureDiagnostics :: [InspectionDiagnostic]
  , failureDiagnosticsTruncated :: Bool
  } deriving (Eq, Show)

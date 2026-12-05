{-# LANGUAGE GADTs #-}
{-# LANGUAGE PatternSynonyms #-}
{-# LANGUAGE ViewPatterns #-}

-- | Package-private recursive representation shared by the evaluator layers.
-- The public facade exports abstract values/results and read-only views. Only
-- this internal package boundary sees constructors; tables retain their own
-- hidden constructor and are matched through a read-only pattern.
module Exfol.Evaluator.Types
  ( Value (..), ValueView (..), TermView (..)
  , Relation (..), GuardedRule (..), Environment (..), EvaluationError (..)
  , ComputationView (..), ResidualContextView (..), StopDiagnostic (..)
  , Residual (..), ResidualView (..), ConstrainedResult (..)
  , ConstrainedView (..), Refinements (..), Context (..)
  , EvaluationOutcome (..), BranchDiagnostic (..), OutcomeView (..), OutcomeExistence (..)
  , Alternative (..), EqualityResult (..), EqualityPolicy (..)
  , Checkpoint (..), EvaluationMode (..), Table
  , pattern Table ) where

import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.UUID.Types as UUID
import qualified Exfol.Core as Core
import qualified Exfol.Constraint as Constraint
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax
import qualified Exfol.Evaluator.Table as Tables

-- | Values of the supported evaluator fragment. Constructors are private.
-- Eq/Ord compare representations for storage and deduplication. This is exact
-- extensional equality for ground finite/cofinite tables only; symbolic rule
-- equality is alpha-normalized syntax, not general semantic equality. Logical
-- IDs identify shared unknowns, rather than deciding equality of their solutions.
data Value where
  Boolean :: Bool -> Value
  Integer :: Integer -> Value
  Text :: String -> Value
  Tag :: Core.TagId -> Value
  Tuple :: [Value] -> Value
  Logical :: Int -> Value
  RelationValue :: Relation -> Value
  deriving (Eq, Ord, Show)

-- | Read-only structural inspection without exposing unchecked constructors.
-- In 'RelationTable', True denotes an identity background. Each exception gives
-- the complete outputs at that input, including [] for an excluded input.
data ValueView where
  BooleanValue :: Bool -> ValueView
  IntegerValue :: Integer -> ValueView
  TextValue :: String -> ValueView
  TagValue :: Core.TagId -> ValueView
  TupleValues :: [Value] -> ValueView
  LogicalVariable :: Int -> ValueView
  GuardedRules :: [(TermView, TermView, [(Value,TermView)])] -> ValueView
  SymbolicRules :: [(TermView, TermView)] -> ValueView
  PropertyDomainValue :: Syntax.RelationProperty -> Bool -> ValueView
  KindDomainValue :: [Syntax.ValueKind] -> ValueView
  RelationTable :: Bool -> [(Value, [Value])] -> ValueView
  deriving (Eq, Show)

-- | Structural rule inspection. Parameter IDs are local to each association;
-- all occurrences with the same ID share its binder, including output-only IDs.
data TermView where
  ParameterTerm :: Int -> TermView
  GroundTerm :: Value -> TermView
  CapturedValueTerm :: Value -> TermView
  TupleTerms :: [TermView] -> TermView
  ApplicationTerms :: TermView -> TermView -> TermView
  CombinedTerms :: Syntax.Binary -> TermView -> TermView -> TermView
  EnclosingTerm :: TermView -> TermView
  NestedRelationTerms :: [(TermView,TermView,[(Value,TermView)])] -> TermView
  deriving (Eq, Show)

-- Read-only matching preserves the table constructor's private invariant.
type Table = Tables.Table Value

pattern Table :: Bool -> Map.Map Value [Value] -> Table
pattern Table background rows <- (Tables.view -> (background,rows))
{-# COMPLETE Table #-}

data Relation where
  PropertyRelation :: Syntax.RelationProperty -> Bool -> Relation
  KindRelation :: [Syntax.ValueKind] -> Relation
  TableRelation :: Table -> Relation
  Rules :: [Pattern.Rule Value] -> Relation
  Guarded :: [GuardedRule] -> Relation
  deriving (Eq, Ord, Show)

-- Input, output, and exclusion arguments share one local scope. Smart
-- construction normalizes them together. Pairing each relation with its argument
-- avoids a parallel-list invariant. Excluded relations are closed values with
-- their own local binders; an exclusion means no output exists at its argument.
data GuardedRule = GuardedRule (Pattern.Term Value) (Pattern.Term Value) [(Relation,Pattern.Term Value)]
  deriving (Eq, Ord, Show)

-- | Eager lexical bindings retain conditional alternatives. The nonempty list
-- of module contexts is a disjunction, not independently chosen variable sets.
-- Required definitions refine it immutably; inspection never updates it.
-- The final set tracks this module/session's own source allocations, separately
-- from issued identities inherited or restored from dependencies. It is used
-- only when sealing ownership metadata, never as a value-equality component.
data Environment = Environment (Map.Map [String] [Alternative]) (Set.Set [String]) (Set.Set UUID.UUID) Constraint.Supply [Refinements] (Set.Set UUID.UUID)
  deriving (Show)

-- | A located diagnostic. Unsupported is reported explicitly, not as no match.
data EvaluationError where
  EvaluationError :: Syntax.Span -> String -> EvaluationError
  deriving (Eq, Show)

-- | A finite description of work whose result has not been determined. Operands
-- are already evaluated values or nested work, never source names or thunks.
-- This is a stopped computation, not a constructed relation with deferred then.
data ComputationView where
  RefinedComputation :: [(Int, Value)] -> [(Value,Value)] -> [(Value,[Syntax.ValueKind])] -> [(Value,Syntax.RelationProperty)] -> ComputationView -> ComputationView
  ValueOperand :: Value -> ComputationView
  OutsideComputation :: ComputationView -> ComputationView -> ComputationView -> ComputationView
  LookupComputation :: ComputationView -> ComputationView -> ComputationView
  ReduceComputation :: ComputationView -> ComputationView
  TupleComputation :: [ComputationView] -> ComputationView
  UnaryComputation :: Syntax.Unary -> ComputationView -> ComputationView
  BinaryComputation :: Syntax.Binary -> ComputationView -> ComputationView -> ComputationView
  deriving (Eq, Show)

-- | Read-only session variables and joint equality refinements for stopped work.
-- Rule-local binders are not included. Richer formulas remain separate solver data.
data ResidualContextView where
  RefinedVariables :: [Int] -> [(Int, Value)] -> [(Value,Value)] -> [(Value,[Syntax.ValueKind])] -> [(Value,Syntax.RelationProperty)] -> ResidualContextView
  UnrestrictedVariables :: [Int] -> ResidualContextView
  deriving (Eq, Show)

-- | Explanations are separate from semantic work and never determine equality.
data StopDiagnostic = StopDiagnostic Syntax.Span String
  deriving (Eq, Show)

-- | The snapshot retains lexical values and allocation contexts without replaying
-- effects. Every free logical ID was allocated in this environment's session.
data Residual = Residual ComputationView Environment [StopDiagnostic]
  deriving (Show)

-- | Read-only stopped work, its joint variable context, and separate diagnostics.
data ResidualView = ResidualView
  { residualComputation :: ComputationView
  , residualContext :: ResidualContextView
  , residualDiagnostics :: [StopDiagnostic]
  } deriving (Eq, Show)

-- | Results can be known even when further branches are still undetermined.
-- Construction is private, so empty completed successes cannot be fabricated.
data ConstrainedResult = ConstrainedResult Value Refinements
  deriving (Eq, Ord, Show)

-- | A value together with joint restrictions on session variables. No diagnostic
-- data participates. Equalities specialize variables; disequalities exclude
-- values while retaining the full remaining solution space.
data ConstrainedView = ConstrainedView
  { constrainedValue :: Value
  , constrainedRefinements :: [(Int, Value)]
  , constrainedDisequalities :: [(Value,Value)]
  , constrainedKinds :: [(Value,[Syntax.ValueKind])]
  , constrainedProperties :: [(Value,Syntax.RelationProperty)]
  } deriving (Eq, Show)

-- A private acyclic substitution, retained joint disequalities and outer-kind
-- masks. Masks are intersected after substitution; no component is independently
-- mutable solver state. Relation properties belong in this joint context,
-- rather than introducing additional runtime value kinds.
data Refinements = Refinements (Map.Map Int Value) [(Value,Value)] [(Value,[Syntax.ValueKind])] [(Value,Syntax.RelationProperty)]
  deriving (Eq, Ord, Show)

-- Unsolved descriptions preserve repeated equations and all exclusions.
data Context = Context [(Int,Value)] [(Value,Value)] [(Value,[Syntax.ValueKind])] [(Value,Syntax.RelationProperty)]

-- | Optional explanation for an eliminated branch, outside semantic relations
-- and constraints. The computation retains the conflicting operands as evidence.
data BranchDiagnostic = EliminatedBranch ComputationView String
  deriving (Eq, Show)

-- | Opaque successful alternatives and remaining stopped computations. Existence
-- and completion are inspected separately; a successful value may be symbolic.
-- Diagnostic records are deliberately outside every relation and joint context.
data EvaluationOutcome = EvaluationOutcome [Value] [ConstrainedResult] [Residual] [BranchDiagnostic]
  deriving (Show)

-- | Observe proved absence, unconditional success, constrained success, or
-- incomplete work without treating an unresolved branch as success or failure.
data OutcomeView where
  ConstrainedResults :: [Value] -> NonEmpty.NonEmpty ConstrainedResult -> [Residual] -> OutcomeView
  ProvedFailure :: OutcomeView
  CompleteResults :: NonEmpty.NonEmpty Value -> OutcomeView
  IncompleteResults :: [Value] -> NonEmpty.NonEmpty Residual -> OutcomeView
  deriving (Show)

-- | Existence of a joint solution and completion are separate. A satisfiable
-- constrained branch proves existence, not success for every caller assignment.
data OutcomeExistence = CertainlyEmpty | CertainlyNonempty | ExistenceUndetermined
  deriving (Eq, Show)

-- Internal branches separate successful values from conditional computations.
data Alternative = Ready Value | Constrained Value Refinements | Pending ComputationView [StopDiagnostic]
  deriving (Show)

-- | A proof result, not an equality constraint. Undetermined never means unequal.
-- Logical IDs are meaningful only within a single evaluation session; comparisons
-- involving unknowns quantify over all assignments admitted by that session.
data EqualityResult where
  ProvenEqual :: EqualityResult
  ProvenDifferent :: EqualityResult
  Undetermined :: String -> EqualityResult
  deriving (Eq, Show)

-- | Policies for diagnostic partial equalities. These are not the comparison
-- semantics of bare assert. Permissive acceptance retains the unprovable result.
data EqualityPolicy = RequireProof | PermitUnprovable
  deriving (Eq, Show)

-- Checkpoints hold evaluated operands, never AST thunks or replayable effects.
data Checkpoint where
  EqualityCheckpoint :: Syntax.Located Syntax.Declaration -> [Alternative] -> [Alternative] -> Checkpoint
  BindingCheckpoint :: Syntax.Located Syntax.Expression -> [String] -> Checkpoint

data EvaluationMode = StrictEvaluation | PreserveResiduals

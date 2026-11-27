{-# LANGUAGE GADTs #-}

-- | Review-stage representation, not an interpreter or solver.
--
-- Terms may contain logical variables. A shared constraint describes their joint
-- assignments. Constructors intentionally do not enforce a normal form yet.
-- No derived equality on terms pretends to decide extensional or alpha equality.
module Exfol.Core
  ( VariableId (..)
  , TagId (..)
  , BindingId (..)
  , Term (..)
  , Association (..)
  , Relation (..)
  , Constraint (..)
  , SolutionSpace (..)
  , SemanticContext (..)
  , Diagnostic (..)
  , Provenance (..)
  , ConstraintContext (..)
  , semanticContext
  , BindingExpectation (..)
  , Definition (..)
  , LookupResult (..)
  , unconstrained
  , inconsistent
  , identity
  , emptyRelation
  , isExplicitlyInconsistent
  ) where

import qualified Data.UUID.Types as UUID
import qualified Data.Set as Set
import qualified Numeric.Natural as Natural

-- | Internal logical identity; source spelling belongs to presentation metadata.
-- Allocation/freshening and alpha-normalization are not implemented yet.
newtype VariableId = VariableId Natural.Natural
  deriving (Eq, Ord, Show)

-- | Nominal identity supplied by an allocator, independent of source spelling.
-- UUID generation is injected by the evaluator; constructing this wrapper alone
-- does not establish freshness. Identity is preserved through aliases/imports.
data TagId where
  TagId :: UUID.UUID -> TagId
  deriving (Eq, Ord, Show)

-- | A lexical binding reference, separate from a tag or a relation's contents.
-- Persistence and resolution are future work.
newtype BindingId = BindingId Natural.Natural
  deriving (Eq, Ord, Show)

-- | Value/term structure. A 'Variable' can be an output even when the input does
-- not determine it. 'Tuple' can also encode symbolic expressions using fresh tags.
-- There is deliberately no evaluator-specific application constructor here.
data Term where
  Boolean :: Bool -> Term
  Integer :: Integer -> Term
  Text :: String -> Term
  Tag :: TagId -> Term
  Tuple :: [Term] -> Term
  RelationValue :: Relation -> Term
  Reference :: BindingId -> Term
  Variable :: VariableId -> Term
  deriving (Show)

-- | A symbolic association with explicit local binders and a joint constraint.
-- Variables outside the binder set refer to an enclosing lexical context.
-- Later scope validation must reject dangling references and freshen local binders
-- when rules are combined. Output-only binders are permitted.
--
-- WARNING: this exported review-stage constructor permits invalid binder sets.
-- Producers/transformations must not treat the field as automatically validated.
-- Replace raw construction with scope-safe or validated construction before those
-- operations are implemented. Occurrence traversal must cover constraints and
-- nested binders as well as input/output; occurrences alone cannot distinguish a
-- local binder from an outer capture. Prefer correctness to cached bookkeeping.
data Association where
  Association ::
    { boundVariables :: Set.Set VariableId
    , input :: Term
    , output :: Term
    , condition :: Constraint
    } -> Association
  deriving (Show)

-- | An association table, including symbolic rows. The list is a review-stage
-- storage representation, not ordered choice. Set deduplication, alpha-equivalence,
-- and canonicalization are future work. Overlay is not represented as a lazy node.
newtype Relation = Relation { associations :: [Association] }
  deriving (Show)

-- | A recursive formula over terms and variables, preserving correlations.
-- 'AllOf' [] is true; 'AnyOf' [] is false. 'OneOf' has finite candidates, not an
-- enumeration procedure. Nesting these constructors represents mixed cases.
-- 'OutsideDomain' records the exclusion needed by guards and overlay; its solver
-- must be defined on a supported terminating fragment before use.
data Constraint where
  Equal :: Term -> Term -> Constraint
  AllOf :: [Constraint] -> Constraint
  AnyOf :: [Constraint] -> Constraint
  OneOf :: Term -> [Term] -> Constraint
  OutsideDomain :: Term -> Relation -> Constraint
  deriving (Show)

-- | Variables of interest and their shared formula. Separate per-variable domains
-- are insufficient: (x=a AND y=1) OR (x=b AND y=2) must retain the pairing.
data SolutionSpace where
  SolutionSpace ::
    { variables :: Set.Set VariableId
    , refinements :: Constraint
    } -> SolutionSpace
  deriving (Show)

-- | The semantic portion of a context. Diagnostics never occur inside a relation
-- or formula, so eliminated rows cannot participate in subsequent operations.
newtype SemanticContext = SemanticContext { solutionSpace :: SolutionSpace }
  deriving (Show)

-- | Explanations only: these constructors assert no solver result themselves.
-- A witness is optional; contradictions need not have a satisfying example.
data Diagnostic where
  Conflict :: String -> [Constraint] -> Maybe Term -> Diagnostic
  EliminatedAssociation :: Association -> [Constraint] -> Maybe Term -> Diagnostic
  deriving (Show)

newtype Provenance = Provenance { diagnostics :: [Diagnostic] }
  deriving (Show)

-- | Diagnostic metadata accompanies rather than changes a semantic context.
data ConstraintContext where
  ConstraintContext ::
    { semantics :: SemanticContext
    , provenance :: Provenance
    } -> ConstraintContext
  deriving (Show)

-- | Discard explanation metadata before semantic operations.
semanticContext :: ConstraintContext -> SemanticContext
semanticContext = semantics

-- | Expectation for a checked definition or independently checked let/parameter
-- binding. An unsatisfiable rule-local branch is instead removed.
data BindingExpectation where
  RequireNonempty :: BindingExpectation
  RequireEmpty :: BindingExpectation
  deriving (Eq, Show)

-- | 'DeclareEmpty' models @empty name@; 'Define' carries either a nonempty
-- expectation or the assertion in @empty name = expression@. Names and concrete
-- syntax belong in a future frontend. Evaluating/checking definitions is not yet
-- implemented.
data Definition expression where
  DeclareEmpty :: Definition expression
  Define :: BindingExpectation -> expression -> Definition expression
  deriving (Show)

-- | Failure is absence of solutions, not a returned false or empty relation value.
-- Successful results may remain symbolic, with correlations in 'resultSpace'.
-- The constructor currently permits malformed empty successes; a solver-facing
-- smart constructor will enforce the invariant when lookup is implemented.
data LookupResult where
  NoMatch :: LookupResult
  Matches ::
    { resultTerms :: [Term]
    , resultSpace :: SolutionSpace
    } -> LookupResult
  deriving (Show)

-- | No refinements: every assignment is permitted.
--
-- >>> case unconstrained of AllOf [] -> True; _ -> False
-- True
unconstrained :: Constraint
unconstrained = AllOf []

-- | No alternatives: no assignment is permitted.
--
-- >>> isExplicitlyInconsistent inconsistent
-- True
inconsistent :: Constraint
inconsistent = AnyOf []

-- | Recognize only the explicit bottom representation; this is NOT a solver.
-- In particular, an unrecognized contradiction is not evidence of satisfiability.
--
-- >>> isExplicitlyInconsistent (Equal (Integer 1) (Integer 2))
-- False
-- >>> isExplicitlyInconsistent unconstrained
-- False
isExplicitlyInconsistent :: Constraint -> Bool
isExplicitlyInconsistent constraint = case constraint of
  AnyOf [] -> True
  _ -> False

-- | The empty relation value, distinct from a failed lookup.
--
-- >>> length (associations emptyRelation)
-- 0
emptyRelation :: Relation
emptyRelation = Relation []

-- | One symbolic association, locally binding the same variable on both sides.
--
-- >>> length (associations identity)
-- 1
identity :: Relation
identity =
  let variable = VariableId 0
  in Relation
      [Association (Set.singleton variable)
        (Variable variable) (Variable variable) unconstrained]

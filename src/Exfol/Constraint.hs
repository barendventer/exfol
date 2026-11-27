{-# LANGUAGE GADTs #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

-- | Finite scoped constraints and a conservative structural simplifier.
-- A scope parameter is a Haskell implementation invariant, not an Exfol type.
-- 'build' behaves like runST: variables cannot escape except in a sealed bundle.
-- Atoms must be closed with respect to this module's variables; an atom's own
-- nested binders are opaque and are never renamed by these operations.
module Exfol.Constraint
  ( Variable, Term, Formula, Builder, Bundle
  , fresh, parameter, atom, tuple, equal, allOf, anyOf, unrestricted, inconsistent
  , build, importBundle, substituteTerm, substituteFormula
  , TermView (..), FormulaView (..), BundleView (..), inspect
  , AtomEquality (..), Satisfiability (..), Simplification, simplifyWith
  , satisfiability, solutions
  , Supply, emptySupply, allocate
  ) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.Map.Strict as Map
import qualified Exfol.Pattern as Pattern
import Exfol.Pattern (AtomEquality (..))

-- Nominal roles prevent coercing variables or builders between scopes.
type role Variable nominal
newtype Variable s = Variable Int deriving (Eq, Ord)
type role Term nominal representational
data Term s a where
  Parameter :: Variable s -> Term s a
  Atom :: a -> Term s a
  Product :: [Term s a] -> Term s a

type role Formula nominal representational
data Formula s a where
  Equal :: Term s a -> Term s a -> Formula s a
  AllOf :: [Formula s a] -> Formula s a
  AnyOf :: [Formula s a] -> Formula s a

type role Builder nominal representational nominal
newtype Builder s a b = Builder (State.State Int b)
  deriving (Functor, Applicative, Monad)

-- Existential scope: consumers must import, not reuse the original variables.
data Bundle a where
  Bundle :: [Term s a] -> Formula s a -> Bundle a

-- | Read-only views. IDs are local labels, never transferable variable handles.
data TermView a = ParameterView Int | AtomView a | TupleView [TermView a]
  deriving (Eq, Show)
data FormulaView a = EqualityView (TermView a) (TermView a)
                   | ConjunctionView [FormulaView a] | DisjunctionView [FormulaView a]
  deriving (Eq, Show)
data BundleView a = BundleView [TermView a] (FormulaView a)
  deriving (Eq, Show)

fresh :: Builder s a (Variable s)
fresh = Builder $ State.state (\n -> (Variable n, n + 1))
parameter :: Variable s -> Term s a
parameter = Parameter
atom :: a -> Term s a
atom = Atom
tuple :: [Term s a] -> Term s a
tuple = Product
equal :: Term s a -> Term s a -> Formula s a
equal = Equal
allOf :: [Formula s a] -> Formula s a
allOf = AllOf
anyOf :: [Formula s a] -> Formula s a
anyOf = AnyOf
unrestricted :: Formula s a
unrestricted = AllOf []
inconsistent :: Formula s a
inconsistent = AnyOf []

-- | Seal a context and its roots. Constraint-only variables remain in scope.
-- Unused allocations do not affect its representation. This is alpha
-- normalization only: conjunction order and redundant equalities are retained.
--
-- >>> inspect (build (do x <- fresh; pure ([parameter x, parameter x], unrestricted)) :: Bundle String)
-- BundleView [ParameterView 0,ParameterView 0] (ConjunctionView [])
build :: (forall s. Builder s a ([Term s a], Formula s a)) -> Bundle a
build action = case State.evalState (runBuilder action) 0 of
  (roots, formula) -> Bundle roots formula

runBuilder :: Builder s a b -> State.State Int b
runBuilder (Builder action) = action

-- | Import the whole joint context with fresh variables. Importing twice makes
-- independent copies; repeated references within each copy keep their identity.
-- Renaming descends through a finite tree and never examines opaque atoms.
importBundle :: Bundle a -> Builder s a ([Term s a], Formula s a)
importBundle bundle = do
  let BundleView roots formula = inspect bundle
      ids = variables roots formula
  replacements <- traverse (const fresh) ids
  let renaming = Map.fromList (zip ids replacements)
      term node = case node of
        ParameterView n -> Parameter (renaming Map.! n)
        AtomView value -> Atom value
        TupleView xs -> Product (map term xs)
      constraint node = case node of
        EqualityView x y -> Equal (term x) (term y)
        ConjunctionView xs -> AllOf (map constraint xs)
        DisjunctionView xs -> AnyOf (map constraint xs)
  pure (map term roots, constraint formula)

-- | Simultaneous, one-step substitution. Replacements are not themselves
-- substituted: even x->y, y->x terminates. Duplicate keys use the last entry.
-- Scoped handles ensure replacements cannot introduce an out-of-scope variable.
substituteTerm :: [(Variable s, Term s a)] -> Term s a -> Term s a
substituteTerm replacements = walk
  where
    table = Map.fromList replacements
    walk node = case node of
      Parameter v -> Map.findWithDefault node v table
      Atom _ -> node
      Product xs -> Product (map walk xs)

substituteFormula :: [(Variable s, Term s a)] -> Formula s a -> Formula s a
substituteFormula replacements = walk
  where
    term = substituteTerm replacements
    walk node = case node of
      Equal x y -> Equal (term x) (term y)
      AllOf xs -> AllOf (map walk xs)
      AnyOf xs -> AnyOf (map walk xs)

-- | Canonical first-occurrence numbering across roots and the entire formula.
-- Comparing these views compares representations, not logical equivalence.
inspect :: Bundle a -> BundleView a
inspect (Bundle roots formula) = State.evalState action Map.empty
  where
    action = BundleView <$> traverse term roots <*> constraint formula
    term node = case node of
      Parameter (Variable n) -> do
        names <- State.get
        case Map.lookup n names of
          Just index -> pure (ParameterView index)
          Nothing -> do
            let index = Map.size names
            State.put (Map.insert n index names)
            pure (ParameterView index)
      Atom value -> pure (AtomView value)
      Product xs -> TupleView <$> traverse term xs
    constraint node = case node of
      Equal x y -> EqualityView <$> term x <*> term y
      AllOf xs -> ConjunctionView <$> traverse constraint xs
      AnyOf xs -> DisjunctionView <$> traverse constraint xs

variables :: [TermView a] -> FormulaView a -> [Int]
variables roots formula = Map.keys (Map.fromList [(n, ()) | n <- concatMap term roots ++ constraint formula])
  where
    term (ParameterView n) = [n]
    term (AtomView _) = []
    term (TupleView xs) = concatMap term xs
    constraint (EqualityView x y) = term x ++ term y
    constraint (ConjunctionView xs) = concatMap constraint xs
    constraint (DisjunctionView xs) = concatMap constraint xs

-- | An allocation-only context for the current evaluator. Every allocated
-- variable is a root; there is no separately maintained next-ID counter.
newtype Supply = Supply (Bundle ())

instance Show Supply where
  show (Supply bundle) = show (inspect bundle)

emptySupply :: Supply
emptySupply = Supply (build (pure ([], unrestricted)))

-- | Extend an allocation context and return the new local display IDs. This
-- preserves existing root IDs and formulas. This does not solve constraints.
allocate :: Int -> Supply -> ([Int], Supply)
allocate count (Supply previous) =
  let BundleView oldRoots _ = inspect previous
      oldCount = length oldRoots
      updated = build $ do
        (roots, formula) <- importBundle previous
        newVariables <- sequence (replicate (max 0 count) fresh)
        pure (roots ++ map parameter newVariables, formula)
  in ([oldCount .. oldCount + max 0 count - 1], Supply updated)

-- | Existence of a solution, separate from completeness of branch discharge.
-- One proved branch establishes satisfiability even if others remain undecided.
data Satisfiability = Inconsistent | Satisfiable | Undetermined
  deriving (Eq, Show)

-- Private construction ensures a proved status is derived from actual branches.
data Simplification a = Simplification [Bundle a]

-- | All surviving alternatives, including residual obligations. Roots are
-- specialized jointly, in their original positional order. Import each bundle
-- as a whole; root positions, rather than new display IDs, identify the original
-- requested terms. Constraints-only variables are existentially quantified.
solutions :: Simplification a -> [Bundle a]
solutions (Simplification branches) = branches

satisfiability :: Simplification a -> Satisfiability
satisfiability (Simplification []) = Inconsistent
satisfiability (Simplification branches)
  | any proved branches = Satisfiable
  | otherwise = Undetermined
  where
    proved (Bundle _ (AllOf [])) = True
    proved _ = False

-- | Solve structural equalities and finite Boolean combinations. Only sound
-- atom decisions may be supplied. Unknown atom equalities remain in the formula;
-- they are never converted to failure or presumed satisfiable. Products and atoms
-- are disjoint: adapters must encode tuple payloads as products consistently.
-- This preserves the complete union of solution sets, not one chosen model.
-- Representation comparisons and bare Exfol assertions do not use this solver.
--
-- >>> let input = build (do x <- fresh; pure ([parameter x], equal (parameter x) (atom "a")))
-- >>> let result = simplifyWith (\a b -> if a == b then EqualAtoms else DifferentAtoms) input
-- >>> satisfiability result
-- Satisfiable
-- >>> map inspect (solutions result)
-- [BundleView [AtomView "a"] (ConjunctionView [])]
--
-- Termination: formula traversal distributes a finite tree of alternatives.
-- Every branch carries an occurs-checked acyclic substitution. Each equation is
-- processed by 'Pattern.unifyWith'; there is no repeated fixed-point search.
-- Alternatives can grow exponentially, but their number remains finite.
simplifyWith :: (a -> a -> AtomEquality) -> Bundle a -> Simplification a
simplifyWith compareAtoms (Bundle roots formula) = Simplification
  [ Bundle (map (restore . Pattern.substitute bindings . term) roots)
      (AllOf [Equal (restore x) (restore y) | (x,y) <- pending])
  | (bindings, pending) <- solve formula (Map.empty, []) ]
  where
    term node = case node of
      Parameter (Variable n) -> Pattern.Variable n
      Atom value -> Pattern.Atom value
      Product xs -> Pattern.Product (map term xs)
    restore node = case node of
      Pattern.Variable n -> Parameter (Variable n)
      Pattern.Atom value -> Atom value
      Pattern.Product xs -> Product (map restore xs)
    solve node state@(bindings, pending) = case node of
      Equal x y -> case Pattern.unifyWith compareAtoms bindings [(term x, term y)] of
        Nothing -> []
        Just (updated, obligations) -> [(updated, pending ++ obligations)]
      AllOf xs -> foldl (\states child -> concatMap (solve child) states) [state] xs
      AnyOf xs -> concatMap (\child -> solve child state) xs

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
  , fresh, parameter, atom, tuple, equal, different, outsideFiniteDomain, allOf, anyOf, unrestricted, inconsistent
  , build, importBundle, substituteTerm, substituteFormula
  , TermView (..), FormulaView (..), BundleView (..), inspect
  , AtomEquality (..), Satisfiability (..), Simplification, simplifyWith
  , satisfiability, solutions, solutionBranches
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
  Different :: Term s a -> Term s a -> Formula s a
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
                   | DisequalityView (TermView a) (TermView a)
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

-- | Exact disequality of finite terms; unresolved restrictions remain data.
different :: Term s a -> Term s a -> Formula s a
different = Different

-- | Exclusion from an explicitly constructed finite domain. Domain members can
-- be arbitrary finite terms; this conjoins disequalities without enumerating the
-- complement. The evaluator adapter uses closed keys of existing tables.
--
-- >>> let excluded = build (do x <- fresh; pure ([parameter x], outsideFiniteDomain [atom "a"] (parameter x)))
-- >>> satisfiability (simplifyWith (\a b -> if a == b then EqualAtoms else DifferentAtoms) excluded)
-- Satisfiable
outsideFiniteDomain :: [Term s a] -> Term s a -> Formula s a
outsideFiniteDomain domain value = AllOf [Different value member | member <- domain]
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
        DisequalityView x y -> Different (term x) (term y)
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
      Different x y -> Different (term x) (term y)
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
      Different x y -> DisequalityView <$> term x <*> term y
      AllOf xs -> ConjunctionView <$> traverse constraint xs
      AnyOf xs -> DisjunctionView <$> traverse constraint xs

variables :: [TermView a] -> FormulaView a -> [Int]
variables roots formula = Map.keys (Map.fromList [(n, ()) | n <- concatMap term roots ++ constraint formula])
  where
    term (ParameterView n) = [n]
    term (AtomView _) = []
    term (TupleView xs) = concatMap term xs
    constraint (EqualityView x y) = term x ++ term y
    constraint (DisequalityView x y) = term x ++ term y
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
data Simplification a = Simplification [(Satisfiability, Bundle a)]

-- | All surviving alternatives, including residual obligations. Roots are
-- specialized jointly, in their original positional order. Import each bundle
-- as a whole; root positions, rather than new display IDs, identify the original
-- requested terms. Constraints-only variables are existentially quantified.
solutions :: Simplification a -> [Bundle a]
solutions (Simplification branches) = map snd branches

-- | Per-branch existence proof status. Satisfiable branches may still retain
-- symbolic disequalities; a witness proves existence without replacing roots.
solutionBranches :: Simplification a -> [(Satisfiability, Bundle a)]
solutionBranches (Simplification branches) = branches

satisfiability :: Simplification a -> Satisfiability
satisfiability (Simplification []) = Inconsistent
satisfiability (Simplification branches)
  | any ((== Satisfiable) . fst) branches = Satisfiable
  | otherwise = Undetermined

-- | Solve structural equalities, disequalities and finite Boolean combinations. Only sound
-- atom decisions may be supplied. Unknown atom equalities remain in the formula;
-- they are never converted to failure or presumed satisfiable. Products and atoms
-- are disjoint: adapters must encode tuple payloads as products consistently.
-- Satisfiable disequalities stay symbolic. Their existence witness uses distinct
-- fresh tuple arities and is never substituted into the returned roots.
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
-- A negative branch is checked once after substitution. Its witness has one
-- finite tuple per remaining variable, with arities bounded by the greatest
-- existing arity plus the finite variable count. Witness validation descends
-- structurally. Alternatives can grow exponentially but remain finite.
simplifyWith :: (a -> a -> AtomEquality) -> Bundle a -> Simplification a
simplifyWith compareAtoms (Bundle roots formula) = Simplification
  [ result
  | (bindings, pending, exclusions) <- solve formula (Map.empty, [], [])
  , Just result <- [finish bindings pending exclusions] ]
  where
    term node = case node of
      Parameter (Variable n) -> Pattern.Variable n
      Atom value -> Pattern.Atom value
      Product xs -> Pattern.Product (map term xs)
    restore node = case Pattern.firstOrder node of
      Just first -> restoreFirst first
      Nothing -> error "The first-order constraint kernel cannot introduce nested relation constructors"
    restoreFirst node = case node of
      Pattern.FirstVariable n -> Parameter (Variable n)
      Pattern.FirstAtom value -> Atom value
      Pattern.FirstProduct xs -> Product (map restoreFirst xs)
    solve node state@(bindings, pending, exclusions) = case node of
      Equal x y -> case Pattern.unifyWith compareAtoms bindings [(term x, term y)] of
        Nothing -> []
        Just (updated, obligations) -> [(updated, pending ++ obligations, exclusions)]
      Different x y -> [(bindings,pending,(term x,term y):exclusions)]
      AllOf xs -> foldl (\states child -> concatMap (solve child) states) [state] xs
      AnyOf xs -> concatMap (\child -> solve child state) xs
    finish bindings pending exclusions =
      let substitute = Pattern.substitute bindings
          output = map (substitute . term) roots
          pairs = [(substitute x,substitute y) | (x,y) <- reverse exclusions]
          classified = [(pair,compareTerms x y) | pair@(x,y) <- pairs]
          retained = [pair | (pair,UnknownAtoms) <- classified]
          allTerms = output ++ concat [[x,y] | (x,y) <- retained]
          ids = Map.keys (Map.fromList [(n,()) | t <- allTerms, n <- Pattern.variableIds t])
          -- Distinct fresh tuple arities separate every free variable from every
          -- existing tuple constructor and each other. This finite witness is
          -- used only to prove existence, never substituted into returned roots.
          width t = case t of
            Pattern.Product xs -> maximum (length xs : map width xs)
            _ -> 0
          frontier = 1 + maximum (0 : map width allTerms)
          witness = Map.fromList [(n,Pattern.Product (replicate arity (Pattern.Product []))) | (n,arity) <- zip ids [frontier..]]
          witnessed = all (\(x,y) -> compareTerms (Pattern.substitute witness x) (Pattern.substitute witness y) == DifferentAtoms) retained
          status = if null pending && witnessed then Satisfiable else Undetermined
          residual = AllOf ([Equal (restore x) (restore y) | (x,y) <- pending]
                       ++ [Different (restore x) (restore y) | (x,y) <- retained])
      in if any ((== EqualAtoms) . snd) classified then Nothing
         else Just (status,Bundle (map restore output) residual)
    compareTerms left right = case (left,right) of
      (Pattern.Variable x, Pattern.Variable y) | x == y -> EqualAtoms
      (Pattern.Atom x, Pattern.Atom y) -> compareAtoms x y
      (Pattern.Product xs, Pattern.Product ys)
        | length xs /= length ys -> DifferentAtoms
        | otherwise -> combine (zipWith compareTerms xs ys)
      (Pattern.Atom _,Pattern.Product _) -> DifferentAtoms
      (Pattern.Product _,Pattern.Atom _) -> DifferentAtoms
      _ -> case Pattern.unifyWith compareAtoms Map.empty [(left,right)] of
        Nothing -> DifferentAtoms -- finite occurs-check contradiction
        Just _ -> UnknownAtoms
    combine comparisons
      | DifferentAtoms `elem` comparisons = DifferentAtoms
      | all (== EqualAtoms) comparisons = EqualAtoms
      | otherwise = UnknownAtoms

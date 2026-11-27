{-# LANGUAGE GADTs #-}

-- | First-order association rules. Every variable in a rule is local to that
-- rule: captures must already have been resolved to atoms by the caller. There
-- is no independently maintained binder set that can disagree with occurrences.
-- Rule construction canonicalizes variable names by first occurrence.
module Exfol.Pattern
  ( Term (..), Rule, rule, sides, compose, match, substitute, variableIds
  , AtomEquality (..), unifyWith
  ) where

import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set

-- | Finite first-order terms. Atoms are opaque, ground host values.
data Term a where
  Variable :: Int -> Term a
  Atom :: a -> Term a
  Product :: [Term a] -> Term a
  deriving (Eq, Ord, Show)

data Rule a = Rule (Term a) (Term a)
  deriving (Eq, Ord, Show)

-- | Construct a closed rule with implicit, association-local binders, including
-- output-only variables. Renaming source parameters cannot affect this form.
rule :: Term a -> Term a -> Rule a
rule input output = Rule (rename input) (rename output)
  where
    ids = List.nub (occurrences input ++ occurrences output)
    names = Map.fromList (zip ids [0 ..])
    rename term = case term of
      Variable v -> Variable (names Map.! v)
      Atom a -> Atom a
      Product xs -> Product (map rename xs)

sides :: Rule a -> (Term a, Term a)
sides (Rule input output) = (input, output)

occurrences :: Term a -> [Int]
occurrences term = case term of
  Variable v -> [v]
  Atom _ -> []
  Product xs -> concatMap occurrences xs

variableIds :: Term a -> [Int]
variableIds = Set.toAscList . Set.fromList . occurrences

-- | Fully apply an acyclic unifier. Cycles are excluded by the occurs check.
substitute :: Map.Map Int (Term a) -> Term a -> Term a
substitute bindings term = case term of
  Variable v -> maybe term (substitute bindings) (Map.lookup v bindings)
  Atom _ -> term
  Product xs -> Product (map (substitute bindings) xs)

-- | The caller supplies sound equality decisions for opaque, closed atoms.
-- Unknown equality is an obligation, never a structural inequality proof.
data AtomEquality = EqualAtoms | DifferentAtoms | UnknownAtoms
  deriving (Eq, Show)

-- | Refine an acyclic substitution and retain undecided atom equalities.
-- Variables are eliminated with an occurs check; tuple equations decompose.
-- Termination uses the lexicographic measure (remaining variables, equation
-- tree size). A binding decreases the first component; decomposition decreases
-- the second. Atom comparisons must themselves terminate. No retry loop occurs.
unifyWith :: (a -> a -> AtomEquality) -> Map.Map Int (Term a)
          -> [(Term a, Term a)]
          -> Maybe (Map.Map Int (Term a), [(Term a, Term a)])
unifyWith compareAtoms initial = solve initial []
  where
    solve bindings pending [] = Just (bindings, reverse pending)
    solve bindings pending ((left, right):rest) =
      let x = substitute bindings left
          y = substitute bindings right
          continue = solve bindings pending rest
          bind v t = if v `elem` variableIds t then Nothing
                     else solve (Map.insert v t bindings) pending rest
      in case (x, y) of
        (Variable v, Variable w) | v == w -> continue
        (Variable v, t) -> bind v t
        (t, Variable v) -> bind v t
        (Product xs, Product ys)
          | length xs == length ys -> solve bindings pending (zip xs ys ++ rest)
          | otherwise -> Nothing
        (Atom a, Atom b) -> case compareAtoms a b of
          EqualAtoms -> continue
          DifferentAtoms -> Nothing
          UnknownAtoms -> solve bindings ((x,y):pending) rest
        _ -> Nothing

unify :: Eq a => [(Term a, Term a)] -> Maybe (Map.Map Int (Term a))
unify equations = fmap fst (unifyWith comparison Map.empty equations)
  where
    comparison x y = if x == y then EqualAtoms else DifferentAtoms

-- | Specialize a rule to a ground input. Remaining output variables keep their
-- local IDs; callers freshen these when exporting a result to another scope.
match :: Eq a => Rule a -> Term a -> Maybe (Term a)
match (Rule input output) actual = do
  bindings <- unify [(input, actual)]
  pure (substitute bindings output)

-- | Eager relational composition. Freshen the second rule before unifying the
-- intermediate terms, preserving correlations and output-only variables.
compose :: Eq a => Rule a -> Rule a -> Maybe (Rule a)
compose (Rule input middle) (Rule next output) = do
  let offset = 1 + maximum (-1 : occurrences input ++ occurrences middle)
      fresh term = case term of
        Variable v -> Variable (v + offset)
        Atom a -> Atom a
        Product xs -> Product (map fresh xs)
  bindings <- unify [(middle, fresh next)]
  pure (rule (substitute bindings input) (substitute bindings (fresh output)))

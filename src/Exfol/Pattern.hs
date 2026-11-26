{-# LANGUAGE GADTs #-}

-- | First-order association rules. Every variable in a rule is local to that
-- rule: captures must already have been resolved to atoms by the caller. There
-- is no independently maintained binder set that can disagree with occurrences.
-- Rule construction canonicalizes variable names by first occurrence.
module Exfol.Pattern
  ( Term (..), Rule, rule, sides, compose, match, substitute, variableIds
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

-- Unification consumes equations or eliminates a variable. The occurs check
-- forbids infinite terms; finite structural descent and variable elimination
-- establish termination. Atoms must have decidable equality.
unify :: Eq a => [(Term a, Term a)] -> Maybe (Map.Map Int (Term a))
unify = solve Map.empty
  where
    solve bindings [] = Just bindings
    solve bindings ((left, right):rest) =
      let x = substitute bindings left
          y = substitute bindings right
          bind v t = if v `elem` variableIds t then Nothing
                     else solve (Map.insert v t bindings) rest
      in if x == y then solve bindings rest else case (x, y) of
        (Variable v, t) -> bind v t
        (t, Variable v) -> bind v t
        (Product xs, Product ys) | length xs == length ys -> solve bindings (zip xs ys ++ rest)
        _ -> Nothing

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

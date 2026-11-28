{-# LANGUAGE GADTs #-}

-- | Scoped association data and its terminating first-order kernel. Nested
-- constructors distinguish local binders from explicit enclosing references.
-- Binder occurrences are derived, never stored as an independently maintained
-- set. Rule construction canonicalizes names by first occurrence.
module Exfol.Pattern
  ( Term (..), FirstOrder (..), firstOrder, Rule, rule, sides, compose, match, substitute, variableIds
  , ScopedRule, scoped, scopedSides, capture, isClosed, closeParentM, mapAtoms, atoms, hasNested, hasCalls, rename
  , AtomEquality (..), unifyWith
  ) where

import qualified Exfol.Syntax as Syntax
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set

-- | Finite scoped constructor terms. Atoms are opaque host values; callers
-- must track any session variables contained inside their own atom values.
data Term a where
  Variable :: Int -> Term a
  Atom :: a -> Term a
  Product :: [Term a] -> Term a
  -- | Finite operand template, specialized and eagerly constructed on application.
  Combine :: Syntax.Binary -> Term a -> Term a -> Term a
  -- | A finite call template; execution is restricted by the evaluator.
  Invoke :: Term a -> Term a -> Term a
  -- | A finite relation constructor; each row introduces an independent scope.
  Nested :: [ScopedRule a] -> Term a
  -- | An explicit reference to the immediately enclosing association scope.
  Capture :: Term a -> Term a
  deriving (Eq, Ord, Show)

-- | The constraint kernel accepts only this first-order subset. Conversion is
-- checked, so its consumers never need a partial match on nested constructors.
data FirstOrder a where
  FirstVariable :: Int -> FirstOrder a
  FirstAtom :: a -> FirstOrder a
  FirstProduct :: [FirstOrder a] -> FirstOrder a

firstOrder :: Term a -> Maybe (FirstOrder a)
firstOrder term = case term of
  Variable n -> Just (FirstVariable n)
  Atom a -> Just (FirstAtom a)
  Product xs -> FirstProduct <$> traverse firstOrder xs
  Nested _ -> Nothing
  Combine _ _ _ -> Nothing
  Invoke _ _ -> Nothing
  Capture _ -> Nothing

-- | Construction is encapsulated so local binders always canonicalize jointly
-- across input, output and guards. Capture references are outside this scope.
data ScopedRule a where
  ScopedRule :: Term a -> Term a -> [(a,Term a)] -> ScopedRule a
  deriving (Eq, Ord, Show)

scoped :: Term a -> Term a -> [(a,Term a)] -> ScopedRule a
scoped input output guards = case sides (rule input (Product (output:map snd guards))) of
  (left,Product (right:arguments)) -> ScopedRule left right (zip (map fst guards) arguments)
  _ -> error "Canonicalization must preserve a nonempty product"

scopedSides :: ScopedRule a -> (Term a,Term a,[(a,Term a)])
scopedSides (ScopedRule input output guards) = (input,output,guards)

-- | Do not retain a scope reference around a closed term. In particular, a
-- specialized capture must have the same representation as its literal value.
capture :: Term a -> Term a
capture term | isClosed term && not (executesCall term) = term
             | otherwise = Capture term

-- A closed call is still a computation, unlike a closed value constructor.
-- Moving it across a scope could change when its fresh outputs are allocated.
executesCall :: Term a -> Bool
executesCall term = case term of
  Invoke _ _ -> True
  Combine _ a b -> executesCall a || executesCall b
  Product xs -> any executesCall xs
  Capture x -> executesCall x
  _ -> False

-- | Closed with respect to this scope and all ancestors, allowing child locals.
isClosed :: Term a -> Bool
isClosed = closed 0
  where
    closed :: Int -> Term b -> Bool
    closed depth (Variable _) = depth > 0
    closed _ (Atom _) = True
    closed depth (Product xs) = all (closed depth) xs
    closed depth (Combine _ a b) = closed depth a && closed depth b
    closed depth (Invoke a b) = closed depth a && closed depth b
    closed depth (Capture x) = closed (depth-1) x
    closed depth (Nested rows) = all (\(ScopedRule a b gs) -> all (closed (depth+1)) (a:b:map snd gs)) rows

-- Transform the parent's terms without touching this scope's local variables.
-- Descending another binder transforms the parent expression one level further
-- out. These traversals are finite and never execute a constructed relation.
mapParent :: (Term a -> Term a) -> Term a -> Term a
mapParent f term = case term of
  Capture x -> capture (f x)
  Product xs -> Product (map (mapParent f) xs)
  Combine op a b -> Combine op (mapParent f a) (mapParent f b)
  Invoke a b -> Invoke (mapParent f a) (mapParent f b)
  Nested rows -> Nested (map (mapScoped (mapParent (mapParent f))) rows)
  _ -> term

-- | Specialize immediate-parent references to closed materialized values while
-- retaining references to a child's own locals below deeper binders. Failure
-- reports an invalid reference instead of fabricating a value. Finite traversal.
closeParentM :: Monad m => (Term a -> m (Term a)) -> Term a -> m (Term a)
closeParentM f term = case term of
  Capture x -> f x
  Product xs -> Product <$> traverse (closeParentM f) xs
  Combine op a b -> Combine op <$> closeParentM f a <*> closeParentM f b
  Invoke a b -> Invoke <$> closeParentM f a <*> closeParentM f b
  Nested rows -> Nested <$> traverse (mapScopedM (mapParentM (closeParentM f))) rows
  _ -> pure term

mapParentM :: Monad m => (Term a -> m (Term a)) -> Term a -> m (Term a)
mapParentM f term = case term of
  Capture x -> capture <$> f x
  Product xs -> Product <$> traverse (mapParentM f) xs
  Combine op a b -> Combine op <$> mapParentM f a <*> mapParentM f b
  Invoke a b -> Invoke <$> mapParentM f a <*> mapParentM f b
  Nested rows -> Nested <$> traverse (mapScopedM (mapParentM (mapParentM f))) rows
  _ -> pure term

mapScopedM :: Monad m => (Term a -> m (Term a)) -> ScopedRule a -> m (ScopedRule a)
mapScopedM f (ScopedRule a b gs) = do
  left <- f a
  right <- f b
  guards <- traverse (\(r,x) -> (,) r <$> f x) gs
  pure (scoped left right guards)

mapScoped :: (Term a -> Term a) -> ScopedRule a -> ScopedRule a
mapScoped f (ScopedRule a b gs) = scoped (f a) (f b) [(r,f x) | (r,x) <- gs]

mapCurrent :: (Int -> Term a) -> Term a -> Term a
mapCurrent f term = case term of
  Variable n -> f n
  Product xs -> Product (map (mapCurrent f) xs)
  Combine op a b -> Combine op (mapCurrent f a) (mapCurrent f b)
  Invoke a b -> Invoke (mapCurrent f a) (mapCurrent f b)
  Nested rows -> Nested (map (mapScoped (mapParent (mapCurrent f))) rows)
  _ -> term

-- | Simultaneous renaming, unlike recursive substitution. The latter would
-- incorrectly chase a fresh ID that also occurs as a key in a renaming map.
rename :: (Int -> Int) -> Term a -> Term a
rename f = mapCurrent (Variable . f)

-- | Change value atoms without renaming any local or enclosing binder.
mapAtoms :: (a -> a) -> Term a -> Term a
mapAtoms f term = case term of
  Atom a -> Atom (f a)
  Product xs -> Product (map (mapAtoms f) xs)
  Combine op a b -> Combine op (mapAtoms f a) (mapAtoms f b)
  Invoke a b -> Invoke (mapAtoms f a) (mapAtoms f b)
  Capture x -> capture (mapAtoms f x)
  Nested rows -> Nested [scoped (mapAtoms f a) (mapAtoms f b)
    [(f r,mapAtoms f x) | (r,x) <- gs] | ScopedRule a b gs <- rows]
  _ -> term

atoms :: Term a -> [a]
atoms term = case term of
  Atom a -> [a]
  Product xs -> concatMap atoms xs
  Combine _ a b -> atoms a ++ atoms b
  Invoke a b -> atoms a ++ atoms b
  Capture x -> atoms x
  Nested rows -> concat [atoms a ++ atoms b ++ concat [r:atoms x | (r,x) <- gs] | ScopedRule a b gs <- rows]
  _ -> []

hasNested :: Term a -> Bool
hasNested term = case term of
  Nested _ -> True
  Combine _ _ _ -> True
  Invoke _ _ -> True
  Capture _ -> True
  Product xs -> any hasNested xs
  _ -> False

-- | Detect executable call templates without inspecting opaque host value atoms.
-- Nested scopes are deliberately included: this is a conservative boundary.
hasCalls :: Term a -> Bool
hasCalls term = case term of
  Invoke _ _ -> True
  Combine _ a b -> hasCalls a || hasCalls b
  Product xs -> any hasCalls xs
  Capture x -> hasCalls x
  Nested rows -> any (\(ScopedRule a b gs) -> any hasCalls (a:b:map snd gs)) rows
  _ -> False

data Rule a = Rule (Term a) (Term a)
  deriving (Eq, Ord, Show)

-- | Construct a closed rule with implicit, association-local binders, including
-- output-only variables. Renaming source parameters cannot affect this form.
rule :: Term a -> Term a -> Rule a
rule input output = Rule (canonical input) (canonical output)
  where
    ids = List.nub (occurrences input ++ occurrences output)
    names = Map.fromList (zip ids [0 ..])
    canonical = mapCurrent (\v -> Variable (names Map.! v))

sides :: Rule a -> (Term a, Term a)
sides (Rule input output) = (input, output)

occurrences :: Term a -> [Int]
occurrences term = case term of
  Variable v -> [v]
  Atom _ -> []
  Product xs -> concatMap occurrences xs
  Combine _ a b -> occurrences a ++ occurrences b
  Invoke a b -> occurrences a ++ occurrences b
  Capture _ -> []
  Nested rows -> concat [collectAt 1 a ++ collectAt 1 b ++ concatMap (collectAt 1 . snd) gs | ScopedRule a b gs <- rows]
  where
    collectAt :: Int -> Term b -> [Int]
    collectAt depth term' = case term' of
      Capture x | depth == 1 -> occurrences x
                | otherwise -> collectAt (depth-1) x
      Product xs -> concatMap (collectAt depth) xs
      Combine _ a b -> collectAt depth a ++ collectAt depth b
      Invoke a b -> collectAt depth a ++ collectAt depth b
      Nested rows -> concat [collectAt (depth+1) a ++ collectAt (depth+1) b ++ concatMap (collectAt (depth+1) . snd) gs | ScopedRule a b gs <- rows]
      _ -> []

variableIds :: Term a -> [Int]
variableIds = Set.toAscList . Set.fromList . occurrences

-- | Fully apply an acyclic unifier. Cycles are excluded by the occurs check.
substitute :: Map.Map Int (Term a) -> Term a -> Term a
substitute bindings = mapCurrent (\v -> maybe (Variable v) (substitute bindings) (Map.lookup v bindings))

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
        (Invoke _ _, _) -> solve bindings ((x,y):pending) rest
        (_, Invoke _ _) -> solve bindings ((x,y):pending) rest
        (Combine _ _ _, _) -> solve bindings ((x,y):pending) rest
        (_, Combine _ _ _) -> solve bindings ((x,y):pending) rest
        (Nested _, _) -> solve bindings ((x,y):pending) rest
        (_, Nested _) -> solve bindings ((x,y):pending) rest
        (Capture _, _) -> solve bindings ((x,y):pending) rest
        (_, Capture _) -> solve bindings ((x,y):pending) rest
        _ -> Nothing

unify :: Eq a => [(Term a, Term a)] -> Maybe (Map.Map Int (Term a))
unify equations = case unifyWith comparison Map.empty equations of
  Just (bindings,[]) -> Just bindings
  _ -> Nothing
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
      fresh = mapCurrent (\v -> Variable (v+offset))
  bindings <- unify [(middle, fresh next)]
  pure (rule (substitute bindings input) (substitute bindings (fresh output)))

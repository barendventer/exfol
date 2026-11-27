{-# LANGUAGE GADTs #-}

-- | Eager finite/cofinite association tables, independent of symbolic rules and
-- evaluator state. Every operation traverses finite exceptions. Construction is
-- private: smart constructors deduplicate outputs and omit background-equal rows.
module Exfol.Evaluator.Table
  ( Table, view, canonical, empty, identity, outputs, union, binary, unary ) where

import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Exfol.Syntax as Syntax

-- | The Boolean selects either no default associations or global identity.
-- Empty output sets are holes; an output that is itself an empty value is not.
data Table a where
  Table :: Bool -> Map.Map a [a] -> Table a
  deriving (Eq, Ord, Show)

-- | Read-only decomposition. Callers cannot bypass canonical construction.
view :: Table a -> (Bool, Map.Map a [a])
view (Table background rows) = (background,rows)

-- | No associations.
empty :: Table a
empty = Table False Map.empty

-- | One symbolic identity background, without concrete-domain enumeration.
identity :: Table a
identity = Table True Map.empty

unique :: Ord a => [a] -> [a]
unique = Set.toAscList . Set.fromList

outputs :: Ord a => Table a -> a -> [a]
outputs (Table diagonal exceptions) input =
  Map.findWithDefault (if diagonal then [input] else []) input exceptions

-- | Normalize finite rows against their background, keeping holes explicit.
--
-- >>> let holes = canonical True (Map.singleton (1 :: Int) [])
-- >>> outputs holes 1
-- []
-- >>> outputs holes 2
-- [2]
-- >>> view (canonical True (Map.singleton (1 :: Int) [1, 1]))
-- (True,fromList [])
canonical :: Ord a => Bool -> Map.Map a [a] -> Table a
canonical diagonal entries = Table diagonal $ Map.mapMaybeWithKey normalize entries
  where
    normalize input values =
      let normalized = unique values
          background = if diagonal then [input] else []
      in if normalized == background then Nothing else Just normalized

-- The only possible deviations from the background occur at these finitely many
-- inputs. This makes eager overlay/composition closed in this fragment.
combine :: Ord a => (Bool -> Bool -> Bool) -> (Table a -> Table a -> a -> [a])
        -> Table a -> Table a -> Table a
combine background at first@(Table a xs) second@(Table b ys) =
  canonical (background a b) (Map.fromList [(x, at first second x) | x <- unique (Map.keys xs ++ Map.keys ys)])

union :: Ord a => Table a -> Table a -> Table a
union first second = combine (||) (\f g x -> outputs f x ++ outputs g x) first second

binary :: Ord a => Syntax.Binary -> Table a -> Table a -> Table a
binary Syntax.Else = combine (||) $ \f g x -> case outputs f x of
  [] -> outputs g x
  values -> values
binary Syntax.Then = combine (&&) $ \f g x -> concatMap (outputs g) (outputs f x)

unary :: Ord a => Syntax.Unary -> Table a -> Table a
unary Syntax.If relation@(Table diagonal exceptions) = canonical diagonal $
  Map.fromList [(x, if null (outputs relation x) then [] else [x]) | x <- Map.keys exceptions]
unary Syntax.Unless relation = case unary Syntax.If relation of
  Table diagonal exceptions -> canonical (not diagonal) $
    Map.mapWithKey (\x values -> if null values then [x] else []) exceptions
unary Syntax.Converse (Table diagonal exceptions) = canonical diagonal $
  Map.fromList [(y, backward y) | y <- unique (Map.keys exceptions ++ concat (Map.elems exceptions))]
  where backward y = [x | (x, values) <- Map.toList exceptions, y `elem` values]
          ++ [y | diagonal && Map.notMember y exceptions]

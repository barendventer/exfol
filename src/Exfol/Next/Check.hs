{-# LANGUAGE GADTs #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Pure check interpretation, independent of evaluator strategy. The host
-- supplies observations from isolated immutable contexts: checking must not
-- refine the program or replay resolved effects. This module does not evaluate
-- surface syntax or interpret syntax equality as value equality.
module Exfol.Next.Check (Observation (..), Outcome (..), check) where

import qualified Data.List as List
import qualified Exfol.Next.Syntax as Syntax

-- | Completion is essential: a finite prefix is not the complete solution set.
data Observation a where
  Completed :: [a] -> Observation a
  Suspended :: [a] -> Observation a
  NotEvaluated :: String -> Observation a

deriving instance Eq a => Eq (Observation a)
deriving instance Show a => Show (Observation a)

data Outcome where
  Passed :: Outcome
  Disproved :: String -> Outcome
  Unresolved :: String -> Outcome
  Unexecuted :: String -> Outcome

deriving instance Eq Outcome
deriving instance Show Outcome

-- | Interpret the three bootstrap check annotations. The observer must preserve
-- joint contexts, and equality on @a@ must be canonical literal value equality.
-- The second callback observes a choice value's members (not its call results).
-- Expected output sets are evaluated in the same lexical scope on an isolated
-- copy. Unknown annotations are unexecuted; they are never silently passed.
-- All traversals here are finite; termination of observation is a host obligation.
check :: Eq a
      => (Syntax.Expression -> Observation a)
      -> (a -> Maybe [a])
      -> Syntax.Expression
      -> Syntax.Annotation
      -> Outcome
check observe members subject (Syntax.Annotation name arguments) =
  case (name, arguments) of
    (["check", "empty"], []) -> case observe subject of
      Completed [] -> Passed
      Completed (_:_) -> Disproved "expected no outputs"
      Suspended (_:_) -> Disproved "an output already disproves emptiness"
      Suspended [] -> Unresolved "output existence is unresolved"
      NotEvaluated reason -> Unexecuted reason
    (["check", "residual"], []) -> case observe subject of
      Suspended _ -> Passed
      Completed _ -> Disproved "expected unresolved work"
      NotEvaluated reason -> Unexecuted reason
    (["check", "equal"], [expected]) -> case observe expected of
      Completed [value] -> case members value of
        Just expectedMembers -> compareResults expectedMembers (observe subject)
        Nothing -> Unexecuted "expected one choice value describing the output set"
      Completed _ -> Unexecuted "expected expression must return exactly one choice value"
      Suspended _ -> Unresolved "expected output set is unresolved"
      NotEvaluated reason -> Unexecuted reason
    (["check", operation], _) | operation `elem` ["equal", "empty", "residual"] ->
      Unexecuted "invalid check argument count"
    _ -> Unexecuted "unrecognized annotation"
  where
    compareResults :: Eq b => [b] -> Observation b -> Outcome
    compareResults expected observation = case observation of
      Completed actual
        | sameSet expected actual -> Passed
        | otherwise -> Disproved "actual output set differs from expected output set"
      Suspended _ -> Unresolved "complete output set is unresolved"
      NotEvaluated reason -> Unexecuted reason
    sameSet :: Eq b => [b] -> [b] -> Bool
    sameSet left right =
      let uniqueLeft = List.nub left
          uniqueRight = List.nub right
      in length uniqueLeft == length uniqueRight && all (`elem` uniqueRight) uniqueLeft

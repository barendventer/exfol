{-# LANGUAGE BangPatterns #-}
-- | Bounded, nonsemantic reduction observations. Counters saturate at Word64;
-- merging is constant space and never retains values, scopes or source text.
module Exfol.Next.Profile
  ( Profile, Phase (..), Operation (..), emptyProfile, zero, merge, record,
    phaseReductions, operationReductions, overflowed, renderJSON ) where

import qualified Data.List as List
import Data.Word (Word64)

data Phase = SourceLoading | QueryPreparation | QueryEvaluation | Reconstruction
  deriving (Eq, Ord, Show, Enum, Bounded)
data Operation = Other | Lookup | Matching | Unification | RequestExecution
  deriving (Eq, Ord, Show, Enum, Bounded)
-- Fixed cardinality: four phase counters and five operation counters.
data Profile = Profile !Word64 !Word64 !Word64 !Word64 !Word64 !Word64 !Word64 !Word64 !Word64 !Bool
  deriving (Eq, Show)
emptyProfile :: Profile
emptyProfile = Profile 0 0 0 0 0 0 0 0 0 False
zero :: Profile
zero = emptyProfile
phaseReductions :: Phase -> Profile -> Word64
phaseReductions phase (Profile a b c d _ _ _ _ _ _) = case phase of
  SourceLoading -> a; QueryPreparation -> b; QueryEvaluation -> c; Reconstruction -> d
operationReductions :: Operation -> Profile -> Word64
operationReductions operation (Profile _ _ _ _ a b c d e _) = case operation of
  Other -> a; Lookup -> b; Matching -> c; Unification -> d; RequestExecution -> e
overflowed :: Profile -> Bool
overflowed (Profile _ _ _ _ _ _ _ _ _ value) = value
-- | Saturating addition of independent observations. Every field uses the
-- same overflow rule; a previously saturated profile stays marked.
--
-- >>> let p = record QueryEvaluation Matching emptyProfile
-- >>> phaseReductions QueryEvaluation (merge p p)
-- 2
-- >>> overflowed (iterate (\x -> merge x x) p !! 64)
-- True
merge :: Profile -> Profile -> Profile
merge (Profile a b c d e f g h i overflow) (Profile j k l m n o p q r otherOverflow) =
  let add x y = if maxBound - x < y then maxBound else x + y
      exceeded x y = maxBound - x < y
  in Profile (add a j) (add b k) (add c l) (add d m) (add e n) (add f o) (add g p) (add h q) (add i r)
    (overflow || otherOverflow || or [exceeded a j,exceeded b k,exceeded c l,exceeded d m,exceeded e n,exceeded f o,exceeded g p,exceeded h q,exceeded i r])
-- | One existing successful fuel decrement, counted once on each axis.
-- Direct field updates avoid allocating a temporary profile/list per tick.
--
-- >>> let p = record QueryEvaluation Matching emptyProfile
-- >>> (phaseReductions QueryEvaluation p, operationReductions Matching p)
-- (1,1)
record :: Phase -> Operation -> Profile -> Profile
record phase operation (Profile a b c d e f g h i overflow) =
  let increment value = if value == maxBound then maxBound else value + 1
      p selected value = if phase == selected then increment value else value
      o selected value = if operation == selected then increment value else value
      phaseFull = case phase of
        SourceLoading -> a == maxBound
        QueryPreparation -> b == maxBound
        QueryEvaluation -> c == maxBound
        Reconstruction -> d == maxBound
      operationFull = case operation of
        Other -> e == maxBound
        Lookup -> f == maxBound
        Matching -> g == maxBound
        Unification -> h == maxBound
        RequestExecution -> i == maxBound
  in Profile (p SourceLoading a) (p QueryPreparation b) (p QueryEvaluation c) (p Reconstruction d)
      (o Other e) (o Lookup f) (o Matching g) (o Unification h) (o RequestExecution i)
      (overflow || phaseFull || operationFull)
renderJSON :: Profile -> String
renderJSON profile = "{\"unit\":\"semantic_reductions\",\"phases\":{" ++ fields
  [("source_loading",phaseReductions SourceLoading profile),("query_preparation",phaseReductions QueryPreparation profile),
   ("query_evaluation",phaseReductions QueryEvaluation profile),("reconstruction",phaseReductions Reconstruction profile)] ++
  "},\"operations\":{" ++ fields [("other",operationReductions Other profile),("lookup",operationReductions Lookup profile),
  ("matching",operationReductions Matching profile),("unification",operationReductions Unification profile),
  ("request_execution",operationReductions RequestExecution profile)] ++ "},\"overflowed\":" ++
  (if overflowed profile then "true" else "false") ++ ",\"unmeasured\":[\"host_parsing\",\"host_rendering\",\"wall_time\"]}"
  where fields entries = List.intercalate "," ["\"" ++ key ++ "\":" ++ show value | (key,value) <- entries]

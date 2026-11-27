{-# LANGUAGE GADTs #-}

-- | Finite guarded association construction. Exclusions reference already
-- constructed relations, not deferred operator expressions. Normalizing a
-- temporary product keeps input, output, and guards in one binder scope.
module Exfol.Evaluator.Guard
  ( rules, construct, unary, binary, existence, outsideKnown ) where

import Exfol.Evaluator.Types
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Table as Tables
import qualified Exfol.Pattern as Pattern
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map

pack :: Pattern.Term Value -> Pattern.Term Value -> [(Relation,Pattern.Term Value)] -> GuardedRule
pack input output guards = case Pattern.sides (Pattern.rule input (Pattern.Product (output : map snd guards))) of
  (normalizedInput, Pattern.Product (normalizedOutput:arguments)) ->
    GuardedRule normalizedInput normalizedOutput (zip (map fst guards) arguments)
  _ -> error "Pattern.rule must preserve a constructed nonempty product"

unpack :: GuardedRule -> (Pattern.Term Value,Pattern.Term Value,[(Relation,Pattern.Term Value)])
unpack (GuardedRule input output guards) = (input,output,guards)

rules :: Relation -> [GuardedRule]
rules (Guarded associations) = associations
rules (Rules associations) = [pack input output [] | rule <- associations, let (input,output) = Pattern.sides rule]
rules (TableRelation (Table True rows)) | Map.null rows = [pack (Pattern.Variable 0) (Pattern.Variable 0) []]
rules (TableRelation (Table background rows)) =
  [pack (Values.groundTerm input) (Values.groundTerm output) [] | (input,outputs) <- Map.toList rows, output <- outputs]
  ++ [pack (Pattern.Variable 0) (Pattern.Variable 0)
       [(TableRelation (Tables.canonical False (Map.map (const [Tuple []]) rows)),Pattern.Variable 0)] | background]

-- | Delete exclusions proved irrelevant and branches proved impossible. A
-- remaining exclusion is exact relational data, never assumed satisfied.
construct :: [GuardedRule] -> Relation
construct associations
  | all (null . guardsOf) surviving = Values.fromRules
      [Pattern.rule input output | association <- surviving, let (input,output,_) = unpack association]
  | otherwise = Guarded (Values.unique surviving)
  where
    surviving = [pack input output guards | association <- associations,
      let (input,output,original) = unpack association,
      not (any (\(relation,argument) -> covers relation argument) original),
      let guards = [(relation,argument) | (relation,argument) <- original, outsideTerm relation argument /= Just True]]
    guardsOf association = let (_,_,guards) = unpack association in guards

-- A successful syntactic match against rigid parameter markers establishes
-- coverage for every assignment. Failed rigid matching does not disprove it.
covers :: Relation -> Pattern.Term Value -> Bool
covers relation term = case relation of
  Rules associations -> any (\rule -> case Pattern.match rule (rigid term) of Just _ -> True; Nothing -> False) associations
  TableRelation (Table True rows) | Map.null rows -> True
  _ -> outsideTerm relation term == Just False
  where
    rigid (Pattern.Variable identifier) = Pattern.Atom (Logical identifier)
    rigid (Pattern.Product children) = Pattern.Product (map rigid children)
    rigid (Pattern.Atom value) = Values.groundTerm value

outsideTerm :: Relation -> Pattern.Term Value -> Maybe Bool
outsideTerm (TableRelation (Table False rows)) _ | Map.null rows = Just True
outsideTerm relation term = case ground term of
  Just value -> outsideKnown relation value
  Nothing -> Nothing

ground :: Pattern.Term Value -> Maybe Value
ground (Pattern.Variable _) = Nothing
ground (Pattern.Atom value) = Just value
ground (Pattern.Product children) = Tuple <$> traverse ground children

-- | Decide concrete domain absence by finite rule matching and structural
-- descent into exclusions. Unknown symbolic inputs are deliberately not guessed.
-- A nested exclusion always refers to an older, smaller constructed value.
outsideKnown :: Relation -> Value -> Maybe Bool
outsideKnown _ value | Values.hasLogical value || Values.hasSymbolicRelation value = Nothing
outsideKnown (TableRelation table) value = Just (null (Tables.outputs table value))
outsideKnown relation value
  | any (== Just True) matches = Just False
  | all (== Just False) matches = Just True
  | otherwise = Nothing
  where
    matches = map match (rules relation)
    match (GuardedRule input output guards) = case Pattern.match
      (Pattern.rule input (Pattern.Product (output : map snd guards))) (Values.groundTerm value) of
      Nothing -> Just False
      Just (Pattern.Product (_:arguments)) -> conjunction (zipWith outsideTerm (map fst guards) arguments)
      _ -> Nothing
    conjunction results | Just False `elem` results = Just False
                        | all (== Just True) results = Just True
                        | otherwise = Nothing

unary :: Syntax.Unary -> Relation -> Relation
unary Syntax.Unless relation = construct [pack variable variable [(relation,variable)]]
  where variable = Pattern.Variable 0
unary operator relation = construct [case operator of
    Syntax.If -> pack input input guards
    Syntax.Converse -> pack output input guards
  | association <- rules relation, let (input,output,guards) = unpack association]

binary :: Syntax.Binary -> Relation -> Relation -> Relation
binary Syntax.Else first second = construct (rules first ++
  [pack input output (guards ++ [(first,input)]) | association <- rules second, let (input,output,guards) = unpack association])
binary Syntax.Then first second = construct [composed | left <- rules first, right <- rules second, Just composed <- [compose left right]]

compose :: GuardedRule -> GuardedRule -> Maybe GuardedRule
compose left right = do
  let (input,middle,guards) = unpack left
      (next,output,otherGuards) = unpack right
      offset = 1 + maximum (-1 : concatMap Pattern.variableIds (input : middle : map snd guards))
      fresh term = case term of
        Pattern.Variable n -> Pattern.Variable (n+offset)
        Pattern.Product xs -> Pattern.Product (map fresh xs)
        Pattern.Atom value -> Pattern.Atom value
  (bindings,_) <- Pattern.unifyWith compareAtoms Map.empty [(middle,fresh next)]
  let substitute = Pattern.substitute bindings
  pure (pack (substitute input) (substitute (fresh output))
    ([(relation,substitute term) | (relation,term) <- guards]
      ++ [(relation,substitute (fresh term)) | (relation,term) <- otherGuards]))
  where
    compareAtoms a b = if a == b then Pattern.EqualAtoms else Pattern.DifferentAtoms

-- | A finite witness search proves existence only when every guard is checked.
-- Failure to find a witness is unknown, never emptiness. The candidates do not
-- replace binders in the stored association or become returned lookup results.
existence :: Relation -> Maybe Bool
existence (TableRelation (Table background rows)) = Just (background || any (not . null) (Map.elems rows))
existence (Rules associations) = Just (not (null associations))
existence relation@(Guarded associations)
  | null associations = Just False
  | any witnessed associations = Just True
  | otherwise = Nothing
  where
    candidates = [Integer 0, Boolean False, Tuple [], Tuple (replicate (1 + maximum (0 : arities relation)) (Integer 0))]
      ++ atoms relation ++ instances relation
    witnessed association =
      let (input,output,guards) = unpack association
          ids = Values.unique (concatMap Pattern.variableIds (input : output : map snd guards))
          assignments = [Map.fromList [(n,Values.groundTerm value) | n <- ids] | value <- candidates]
            ++ [Map.fromList [(n,Values.groundTerm (Tuple (replicate (n+1) (Integer 0)))) | n <- ids]]
          works substitution = case (ground (Pattern.substitute substitution input), ground (Pattern.substitute substitution output)) of
            (Just _,Just _) -> all (\(guard,term) -> outsideTerm guard (Pattern.substitute substitution term) == Just True) guards
            _ -> False
      in any works assignments
    arities (TableRelation (Table _ rows)) = concatMap valueArities (Map.keys rows ++ concat (Map.elems rows))
    arities (Rules rs) = concat [termArities a ++ termArities b | r <- rs, let (a,b) = Pattern.sides r]
    arities (Guarded rs) = concat [concatMap termArities (a:b:map snd gs) ++ concatMap (arities . fst) gs | GuardedRule a b gs <- rs]
    termArities (Pattern.Product xs) = length xs : concatMap termArities xs
    termArities (Pattern.Atom value) = valueArities value
    termArities _ = []
    valueArities (Tuple xs) = length xs : concatMap valueArities xs
    valueArities _ = []
    instances target = [value | association <- rules target, let (input,_,_) = unpack association,
      let substitution = Map.fromList [(n,Pattern.Atom (Integer 0)) | n <- Pattern.variableIds input],
      Just value <- [ground (Pattern.substitute substitution input)]]
      ++ case target of
        Guarded associations' -> concat [instances nested | GuardedRule _ _ guards <- associations', (nested,_) <- guards]
        _ -> []
    atoms (TableRelation (Table _ rows)) = Map.keys rows ++ concat (Map.elems rows)
    atoms (Rules rs) = concat [termAtoms a ++ termAtoms b | r <- rs, let (a,b) = Pattern.sides r]
    atoms (Guarded rs) = concat [concatMap termAtoms (a:b:map snd gs) ++ concatMap (atoms . fst) gs | GuardedRule a b gs <- rs]
    termAtoms (Pattern.Atom value) = [value]
    termAtoms (Pattern.Product xs) = concatMap termAtoms xs
    termAtoms _ = []

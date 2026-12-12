{-# LANGUAGE GADTs #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Bootstrap execution syntax after hygienic array elaboration. Generated
-- references occupy a different namespace from source names. Sharing stores an
-- entire result set, including absence, rather than selecting a witness.
module Exfol.Next.Core (Expression (..), lower) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Exfol.Next.Syntax as Surface

data Expression where
  Name :: [String] -> Expression
  Local :: Int -> Expression
  Introduce :: String -> Expression
  Number :: Integer -> Expression
  Text :: String -> Expression
  Free :: Expression
  New :: Expression
  Collect :: Expression -> [Expression] -> Expression
  Choice :: [Expression] -> Expression
  Apply :: Expression -> Expression -> Expression
  Associate :: Expression -> Expression -> Expression
  Guard :: Expression -> Expression -> Expression
  Not :: Expression -> Expression
  Select :: Expression -> Expression
  Share :: Int -> Expression -> Expression -> Expression
  Let :: [Surface.Declaration] -> Surface.Expression -> Expression
  Module :: String -> [Surface.Declaration] -> Expression
  Import :: Bool -> Expression -> Expression
  Unsupported :: Surface.Expression -> Expression

deriving instance Eq Expression
deriving instance Show Expression

-- | Eliminate array syntax before execution or matching. Quotation payloads
-- remain surface syntax: elaboration must not cross a quotation stage.
--
-- >>> lower (Surface.Array [Surface.Number 7])
-- Choice [Associate (Number 0) (Number 7)]
-- >>> lower (Surface.Complete [])
-- Guard (Choice []) (Not (Select (Choice [])))
lower :: Surface.Expression -> Expression
lower source = State.evalState (expression False source) 0
  where
    expression :: Bool -> Surface.Expression -> State.State Int Expression
    expression patternContext node = case node of
      Surface.Name name -> pure (Name name)
      Surface.Introduce name -> pure (Introduce name)
      Surface.Number number -> pure (Number number)
      Surface.Text text -> pure (Text text)
      Surface.New -> pure New
      Surface.Free -> pure Free
      Surface.Array fields -> indexed <$> mapM (expression patternContext) fields
      Surface.Complete fields -> do
        values <- mapM (expression patternContext) fields
        -- A parameter-bearing field is matched, not executed. Its matched row
        -- establishes existence. Closed field computations still use the same
        -- shared result sets and whole-value guard as expression construction.
        let names = concatMap introductions values
            canShare field = not patternContext ||
              (null (introductions field) && not (mentions names field))
        parts <- mapM (\field -> if canShare field then do
          identifier <- fresh
          pure (Local identifier, Just (identifier, field))
          else pure (field, Nothing)) values
        let references = map fst parts
            shared = [binding | (_, Just binding) <- parts]
            checks = if patternContext then [Local identifier | (identifier, _) <- shared]
                     else references
            condition = Not (Select (Choice (map Not checks)))
        pure (foldr (\(identifier, value) body -> Share identifier value body)
          (Guard (indexed references) condition) shared)
      Surface.Collect headExpression conditions -> Collect <$> expression False headExpression <*> mapM (expression False) conditions
      Surface.Choice members -> Choice <$> mapM (expression patternContext) members
      Surface.Apply f x -> Apply <$> expression patternContext f <*> expression patternContext x
      Surface.Associate p r -> Associate <$> expression True p <*> expression patternContext r
      Surface.Guard v c -> Guard <$> expression patternContext v <*> expression False c
      Surface.Not c -> Not <$> expression False c
      Surface.Select c -> Select <$> expression patternContext c
      Surface.Let declarations body -> pure (Let declarations body)
      Surface.Module name declarations -> pure (Module name declarations)
      Surface.Import generative target -> Import generative <$> expression patternContext target
      Surface.Annotated _ target -> expression patternContext target
      _ -> pure (Unsupported node)
    fresh :: State.State Int Int
    fresh = do
      identifier <- State.get
      State.put (identifier + 1)
      pure identifier
    indexed :: [Expression] -> Expression
    indexed fields = Choice (zipWith (Associate . Number) [0..] fields)

-- Conservative dependency discovery for the bootstrap pattern fragment.
introductions :: Expression -> [String]
introductions node = case node of
  Introduce name -> [name]
  Choice xs -> concatMap introductions xs
  Associate p r -> introductions p ++ introductions r
  Apply f x -> introductions f ++ introductions x
  Guard v c -> introductions v ++ introductions c
  Not x -> introductions x
  Select x -> introductions x
  Share _ x y -> introductions x ++ introductions y
  _ -> []

mentions :: [String] -> Expression -> Bool
mentions names node = case node of
  Name [name] -> elem name names
  Collect h cs -> any (mentions names) (h:cs)
  Choice xs -> any (mentions names) xs
  Associate p r -> mentions names p || mentions names r
  Apply f x -> mentions names f || mentions names x
  Guard v c -> mentions names v || mentions names c
  Not x -> mentions names x
  Select x -> mentions names x
  Share _ x y -> mentions names x || mentions names y
  _ -> False

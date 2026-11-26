{-# LANGUAGE GADTs #-}
module Main (main) where

import qualified Data.Set as Set
import qualified Exfol.Core as Core
import qualified Test.Hspec as Hspec

main :: IO ()
main = Hspec.hspec $ Hspec.describe "Core representations" $ do
  Hspec.it "binds the same identity variable on both sides" $
    case Core.associations Core.identity of
      [Core.Association bound (Core.Variable x) (Core.Variable y) (Core.AllOf [])] -> do
        x `Hspec.shouldBe` y
        bound `Hspec.shouldBe` Set.singleton x
      other -> Hspec.expectationFailure ("Unexpected identity: " ++ show other)
  Hspec.it "keeps diagnostic provenance outside the solution space" $ do
    let variable = Core.VariableId 0
        space = Core.SolutionSpace (Set.singleton variable) Core.inconsistent
        semantic = Core.SemanticContext space
        plain = Core.ConstraintContext semantic (Core.Provenance [])
        explained = Core.ConstraintContext semantic
          (Core.Provenance [Core.Conflict "contradiction" [] Nothing])
        bottom context = Core.isExplicitlyInconsistent
          (Core.refinements (Core.solutionSpace (Core.semanticContext context)))
    bottom plain `Hspec.shouldBe` True
    bottom explained `Hspec.shouldBe` True
  Hspec.it "does not mistake equality to an empty relation for explicit bottom" $
    Core.isExplicitlyInconsistent
      (Core.Equal (Core.Variable (Core.VariableId 0)) (Core.RelationValue Core.emptyRelation))
      `Hspec.shouldBe` False
  Hspec.it "represents a returned empty relation as success" $ do
    let result = Core.Matches [Core.RelationValue Core.emptyRelation]
          (Core.SolutionSpace Set.empty Core.unconstrained)
    case result of
      Core.Matches [Core.RelationValue relation] _ ->
        length (Core.associations relation) `Hspec.shouldBe` 0
      other -> Hspec.expectationFailure ("Unexpected lookup result: " ++ show other)

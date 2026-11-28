module Main (main) where

import qualified Exfol.Pattern as Pattern
import qualified Data.Map.Strict as Map
import qualified Test.Hspec as H

main :: IO ()
main = H.hspec $ do
  H.describe "Nested association scope invariants" $ do
    H.it "derives enclosing occurrences without including child formal binders" $ do
      let term :: Pattern.Term String
          term = Pattern.Nested [Pattern.scoped (Pattern.Variable 7)
            (Pattern.Product [Pattern.capture (Pattern.Variable 5),Pattern.Variable 7])
            [("domain",Pattern.capture (Pattern.Variable 9))]]
      Pattern.variableIds term `H.shouldBe` [5,9]
    H.it "renames enclosing IDs simultaneously without touching child locals" $ do
      let term :: Pattern.Term String
          term = Pattern.Nested [Pattern.scoped (Pattern.Variable 8)
            (Pattern.Product [Pattern.capture (Pattern.Variable 0),Pattern.Variable 8,Pattern.capture (Pattern.Variable 1)]) []]
          expected = Pattern.Nested [Pattern.scoped (Pattern.Variable 0)
            (Pattern.Product [Pattern.capture (Pattern.Variable 1),Pattern.Variable 0,Pattern.capture (Pattern.Variable 0)]) []]
      Pattern.rename (1 -) term `H.shouldBe` expected
    H.it "specializes captured constraints while preserving the nested local binder" $ do
      let term :: Pattern.Term String
          term = Pattern.Nested [Pattern.scoped (Pattern.Variable 8)
            (Pattern.Product [Pattern.capture (Pattern.Variable 5),Pattern.Variable 8])
            [("domain",Pattern.capture (Pattern.Variable 5))]]
          expected = Pattern.Nested [Pattern.scoped (Pattern.Variable 0)
            (Pattern.Product [Pattern.Atom "closed",Pattern.Variable 0]) [("domain",Pattern.Atom "closed")]]
      Pattern.substitute (Map.singleton 5 (Pattern.Atom "closed")) term `H.shouldBe` expected

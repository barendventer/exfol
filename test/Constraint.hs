module Main (main) where

import qualified Exfol.Constraint as C
import Test.Hspec (describe, it, hspec, shouldBe, shouldNotBe)

shared :: C.Bundle String
shared = C.build $ do
  x <- C.fresh
  y <- C.fresh
  pure ([C.tuple [C.parameter x, C.parameter x, C.parameter y]],
    C.anyOf [C.allOf [C.equal (C.parameter x) (C.atom "a"), C.equal (C.parameter y) (C.atom "1")],
             C.allOf [C.equal (C.parameter x) (C.atom "b"), C.equal (C.parameter y) (C.atom "2")]])

main :: IO ()
main = hspec $ describe "Scope-safe shared contexts" $ do
  it "retains aliasing and joint disjunctive alternatives" $
    C.inspect shared `shouldBe` C.BundleView [C.TupleView [C.ParameterView 0,C.ParameterView 0,C.ParameterView 1]]
      (C.DisjunctionView [C.ConjunctionView [C.EqualityView (C.ParameterView 0) (C.AtomView "a"), C.EqualityView (C.ParameterView 1) (C.AtomView "1")],
                          C.ConjunctionView [C.EqualityView (C.ParameterView 0) (C.AtomView "b"), C.EqualityView (C.ParameterView 1) (C.AtomView "2")]])
  it "freshens independent imports without losing internal correlations" $ do
    let combined = C.build $ do
          (left, l) <- C.importBundle shared
          (right, r) <- C.importBundle shared
          pure (left ++ right, C.allOf [l,r])
    case C.inspect combined of
      C.BundleView roots _ -> roots `shouldBe`
        [C.TupleView [C.ParameterView 0,C.ParameterView 0,C.ParameterView 1],
         C.TupleView [C.ParameterView 2,C.ParameterView 2,C.ParameterView 3]]
  it "does not capture a destination variable during import" $ do
    let combined = C.build $ do
          x <- C.fresh
          (roots, formula) <- C.importBundle shared
          pure (C.parameter x : roots, formula)
    case C.inspect combined of
      C.BundleView roots _ -> roots `shouldBe`
        [C.ParameterView 0,C.TupleView [C.ParameterView 1,C.ParameterView 1,C.ParameterView 2]]
  it "retains variables mentioned only in constraints" $ do
    let hidden = C.build $ do
          x <- C.fresh
          pure ([], C.equal (C.parameter x) (C.atom "a"))
        imported = C.build (C.importBundle hidden)
    C.inspect imported `shouldBe` C.BundleView [] (C.EqualityView (C.ParameterView 0) (C.AtomView "a"))
  it "ignores binder allocation order and unused allocations" $ do
    let left = C.build $ do
          x <- C.fresh
          y <- C.fresh
          pure ([C.parameter x,C.parameter y], C.equal (C.parameter x) (C.parameter y))
        right = C.build $ do
          _ <- C.fresh
          y <- C.fresh
          x <- C.fresh
          pure ([C.parameter x,C.parameter y], C.equal (C.parameter x) (C.parameter y))
    C.inspect (left :: C.Bundle String) `shouldBe` C.inspect right
  it "distinguishes unrestricted and inconsistent contexts" $
    C.inspect (C.build (pure ([], C.unrestricted)) :: C.Bundle String) `shouldNotBe`
      C.inspect (C.build (pure ([], C.inconsistent)))
  it "substitutes simultaneously through tuples and all alternatives" $ do
    let result = C.build $ do
          x <- C.fresh
          y <- C.fresh
          let replacements = [(x,C.parameter y),(y,C.atom "done")]
          pure ([C.substituteTerm replacements (C.tuple [C.parameter x,C.parameter y])],
            C.substituteFormula replacements (C.anyOf [C.equal (C.parameter x) (C.parameter y),C.inconsistent]))
    C.inspect result `shouldBe` C.BundleView [C.TupleView [C.ParameterView 0,C.AtomView "done"]]
      (C.DisjunctionView [C.EqualityView (C.ParameterView 0) (C.AtomView "done"),C.DisjunctionView []])
  it "does not chase cyclic substitutions" $ do
    let result = C.build $ do
          x <- C.fresh
          y <- C.fresh
          pure ([C.substituteTerm [(x,C.parameter y),(y,C.parameter x)] (C.tuple [C.parameter x,C.parameter y])],C.unrestricted)
    C.inspect (result :: C.Bundle String) `shouldBe` C.BundleView [C.TupleView [C.ParameterView 0,C.ParameterView 1]] (C.ConjunctionView [])
  it "never rewrites opaque atoms containing their own binder labels" $ do
    let original = C.build (pure ([C.atom "local ?v0"], C.unrestricted))
    C.inspect (C.build (C.importBundle original)) `shouldBe` C.inspect original
  it "extends evaluator supplies without reusing existing IDs" $ do
    let (first,supply) = C.allocate 2 C.emptySupply
        (second,_) = C.allocate 3 supply
    first `shouldBe` [0,1]
    second `shouldBe` [2,3,4]

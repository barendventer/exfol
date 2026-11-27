module Main (main) where

import qualified Exfol.Constraint as C
import qualified Data.List as List
import Test.Hspec (describe, it, hspec, shouldBe)

compareAtoms :: String -> String -> C.AtomEquality
compareAtoms a b = if a == b then C.EqualAtoms else C.DifferentAtoms

solve :: C.Bundle String -> C.Simplification String
solve = C.simplifyWith compareAtoms

views :: C.Simplification a -> [C.BundleView a]
views = map C.inspect . C.solutions

main :: IO ()
main = hspec $ describe "Terminating structural constraint simplifier" $ do
  it "distinguishes unrestricted from inconsistent contexts" $ do
    C.satisfiability (solve (C.build (pure ([],C.unrestricted)))) `shouldBe` C.Satisfiable
    C.satisfiability (solve (C.build (pure ([],C.inconsistent)))) `shouldBe` C.Inconsistent
  it "propagates substitutions transitively through all roots" $ do
    let context = C.build $ do
          x <- C.fresh
          y <- C.fresh
          pure ([C.parameter x,C.parameter y],C.allOf [C.equal (C.parameter x) (C.parameter y),C.equal (C.parameter y) (C.atom "a")])
    views (solve context) `shouldBe` [C.BundleView [C.AtomView "a",C.AtomView "a"] (C.ConjunctionView [])]
  it "retains output aliases without requiring them to be concrete" $ do
    let context = C.build $ do
          x <- C.fresh
          y <- C.fresh
          pure ([C.tuple [C.parameter x,C.parameter y]],C.equal (C.parameter x) (C.parameter y))
    views (solve context) `shouldBe` [C.BundleView [C.TupleView [C.ParameterView 0,C.ParameterView 0]] (C.ConjunctionView [])]
  it "rejects direct and indirect infinite tuple equations" $ do
    let direct = C.build $ do
          x <- C.fresh
          pure ([C.parameter x],C.equal (C.parameter x) (C.tuple [C.parameter x]))
        indirect = C.build $ do
          x <- C.fresh
          y <- C.fresh
          pure ([C.parameter x],C.allOf [C.equal (C.parameter x) (C.parameter y),C.equal (C.parameter y) (C.tuple [C.parameter x])])
    C.satisfiability (solve direct) `shouldBe` C.Inconsistent
    C.satisfiability (solve indirect) `shouldBe` C.Inconsistent
  it "rejects tuple arity and atom/tuple conflicts" $ do
    let first = C.build (pure ([],C.equal (C.tuple []) (C.tuple [C.atom "a"])))
        second = C.build (pure ([],C.equal (C.atom "a") (C.tuple [])))
    map (C.satisfiability . solve) [first,second] `shouldBe` [C.Inconsistent,C.Inconsistent]
  it "keeps only correlated alternatives and eliminates contradictory branches" $ do
    let context = C.build $ do
          x <- C.fresh
          y <- C.fresh
          let pair a b = C.allOf [C.equal (C.parameter x) (C.atom a),C.equal (C.parameter y) (C.atom b)]
          pure ([C.parameter x,C.parameter y],C.anyOf [pair "a" "1",pair "b" "2",C.allOf [pair "a" "1",pair "b" "2"]])
    views (solve context) `shouldBe`
      [C.BundleView [C.AtomView "a",C.AtomView "1"] (C.ConjunctionView []),
       C.BundleView [C.AtomView "b",C.AtomView "2"] (C.ConjunctionView [])]
  it "propagates requirements both before and after a disjunction" $ do
    let context after = C.build $ do
          x <- C.fresh
          let alternatives = C.anyOf [C.equal (C.parameter x) (C.atom "a"),C.equal (C.parameter x) (C.atom "b")]
              requirement = C.equal (C.parameter x) (C.atom "b")
          pure ([C.parameter x],C.allOf (if after then [alternatives,requirement] else [requirement,alternatives]))
    views (solve (context False)) `shouldBe` views (solve (context True))
    views (solve (context True)) `shouldBe` [C.BundleView [C.AtomView "b"] (C.ConjunctionView [])]
  it "retains unknown atom equality instead of claiming inequality or existence" $ do
    let context = C.build (pure ([C.atom "a"],C.equal (C.atom "a") (C.atom "b")))
        result = C.simplifyWith (\_ _ -> C.UnknownAtoms) context
    C.satisfiability result `shouldBe` C.Undetermined
    views result `shouldBe` [C.BundleView [C.AtomView "a"] (C.ConjunctionView [C.EqualityView (C.AtomView "a") (C.AtomView "b")])]
  it "preserves unresolved branches even when another branch proves existence" $ do
    let context = C.build (pure ([],C.anyOf [C.unrestricted,C.equal (C.atom "a") (C.atom "b")]))
        result = C.simplifyWith (\_ _ -> C.UnknownAtoms) context
    C.satisfiability result `shouldBe` C.Satisfiable
    length (C.solutions result) `shouldBe` 2
  it "a known contradiction dominates an unknown equality" $ do
    let context = C.build (pure ([],C.allOf [C.equal (C.atom "a") (C.atom "b"),C.equal (C.tuple []) (C.atom "a")]))
    C.satisfiability (C.simplifyWith (\_ _ -> C.UnknownAtoms) context) `shouldBe` C.Inconsistent
  it "preserves unknown equality after substitution and import" $ do
    let context = C.build $ do
          x <- C.fresh
          pure ([C.parameter x],C.allOf [C.equal (C.parameter x) (C.atom "a"),C.equal (C.parameter x) (C.atom "b")])
        result = C.simplifyWith (\_ _ -> C.UnknownAtoms) context
    views result `shouldBe` [C.BundleView [C.AtomView "a"] (C.ConjunctionView [C.EqualityView (C.AtomView "a") (C.AtomView "b")])]
    map (\bundle -> C.inspect (C.build (C.importBundle bundle))) (C.solutions result) `shouldBe` views result
  it "re-simplifying a residual reaches the same representation" $ do
    let context = C.build (pure ([],C.equal (C.atom "a") (C.atom "b")))
        simplify = C.simplifyWith (\_ _ -> C.UnknownAtoms)
        once = simplify context
    concatMap (views . simplify) (C.solutions once) `shouldBe` views once
  describe "finite reference checks" $
    mapM_ (\index -> it ("preserves every assignment in generated formula " ++ show index) $ referenceCase index) [0..63]

-- Evaluate the original and simplified solution sets over the same small domain.
-- Each case combines correlated alternatives with contradictory or shared-variable
-- requirements. Compare full root tuples, never independent candidate sets.
referenceCase :: Int -> IO ()
referenceCase index = do
  let bit :: Int -> Bool
      bit n = (index `div` (2 ^ n)) `mod` 2 == 1
      original = C.build $ do
        x <- C.fresh
        y <- C.fresh
        let term a b = C.allOf [C.equal (C.parameter x) (C.atom a),C.equal (C.parameter y) (C.atom b)]
            alternatives = C.anyOf ([term "a" "a" | bit 0] ++ [term "a" "b" | bit 1] ++ [term "b" "a" | bit 2] ++ [term "b" "b" | bit 3])
            extra = if bit 4 then C.equal (C.parameter x) (C.parameter y) else C.unrestricted
            restriction = if bit 5 then C.equal (C.parameter y) (C.atom "b") else C.unrestricted
        pure ([C.parameter x,C.parameter y],C.allOf [alternatives,extra,restriction])
      actual = List.sort (List.nub (concatMap enumerate (views (solve original))))
      expected = List.sort (List.nub (enumerate (C.inspect original)))
  actual `shouldBe` expected
  C.satisfiability (solve original) `shouldBe` if null expected then C.Inconsistent else C.Satisfiable

enumerate :: C.BundleView String -> [[String]]
enumerate (C.BundleView roots formula) =
  [map (value assignment) roots | x <- ["a","b"], y <- ["a","b"], let assignment = [x,y], holds assignment formula]
  where
    value assignment term = case term of
      C.ParameterView n -> assignment !! n
      C.AtomView a -> a
      C.TupleView _ -> error "reference generator uses atom roots"
    holds assignment node = case node of
      C.EqualityView x y -> value assignment x == value assignment y
      C.DisequalityView x y -> value assignment x /= value assignment y
      C.ConjunctionView xs -> all (holds assignment) xs
      C.DisjunctionView xs -> any (holds assignment) xs

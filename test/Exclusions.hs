module Main (main) where

import qualified Data.List.NonEmpty as NonEmpty
import qualified Exfol.Constraint as C
import qualified Exfol.Evaluator as E
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as H

comparison :: String -> String -> C.AtomEquality
comparison a b = if a == b then C.EqualAtoms else C.DifferentAtoms

checked :: Show a => Either a b -> IO b
checked (Right result) = pure result
checked (Left problem) = H.expectationFailure (show problem) >> fail (show problem)

source :: String
source = "seed = {0 => ?x} x = seed(0) yes = {?v => ?v} eq = {[?a, ?a] => yes} f = {1 => false; 2 => {}} fallback = f else yes "

environment :: IO E.Environment
environment = checked (Parser.parseProgram "exclusions" source) >>= checked . E.evaluateProgram

query :: String -> IO E.EvaluationOutcome
query text = do
  env <- environment
  expression <- checked (Parser.parseExpression "query" text)
  checked (E.evaluateExpressionOutcome env expression)

views :: E.EvaluationOutcome -> [(String,[(Int,String)],[(String,String)])]
views result = case E.inspectOutcome result of
  E.ConstrainedResults _ results _ ->
    [(E.renderValue value,[(n,E.renderValue term) | (n,term) <- bindings],[(E.renderValue a,E.renderValue b) | (a,b) <- exclusions])
    | item <- NonEmpty.toList results, let E.ConstrainedView value bindings exclusions _ _ = E.inspectConstrained item]
  _ -> []

main :: IO ()
main = H.hspec $ do
  H.describe "Scoped disequalities" $ do
    H.it "retains an exclusion without choosing its existence witness as the result" $ do
      let bundle = C.build $ do
            x <- C.fresh
            pure ([C.parameter x],C.different (C.parameter x) (C.atom "a"))
          result = C.simplifyWith comparison bundle
      C.satisfiability result `H.shouldBe` C.Satisfiable
      map C.inspect (C.solutions result) `H.shouldBe`
        [C.BundleView [C.ParameterView 0] (C.ConjunctionView [C.DisequalityView (C.ParameterView 0) (C.AtomView "a")])]
    H.it "finite exclusions do not make the unrestricted universe finite" $ do
      let bundle = C.build $ do
            x <- C.fresh
            pure ([C.parameter x],C.allOf [C.different (C.parameter x) (C.atom a) | a <- ["a","b"]])
      C.satisfiability (C.simplifyWith comparison bundle) `H.shouldBe` C.Satisfiable
    H.it "rejects equalities that contradict an exclusion in either order" $
      mapM_ (\reverseOrder -> do
        let bundle = C.build $ do
              x <- C.fresh
              let requirements = [C.different (C.parameter x) (C.atom "a"),C.equal (C.parameter x) (C.atom "a")]
              pure ([C.parameter x],C.allOf (if reverseOrder then reverse requirements else requirements))
        C.satisfiability (C.simplifyWith comparison bundle) `H.shouldBe` C.Inconsistent) [False,True]
    H.it "propagates a satisfying equality through the exclusion" $ do
      let bundle = C.build $ do
            x <- C.fresh
            pure ([C.parameter x],C.allOf [C.different (C.parameter x) (C.atom "a"),C.equal (C.parameter x) (C.atom "b")])
      map C.inspect (C.solutions (C.simplifyWith comparison bundle)) `H.shouldBe`
        [C.BundleView [C.AtomView "b"] (C.ConjunctionView [])]
    H.it "recognizes self-disequality and aliased self-disequality as contradictions" $ do
      let bundle = C.build $ do
            x <- C.fresh
            y <- C.fresh
            pure ([C.parameter x],C.allOf [C.different (C.parameter x) (C.parameter y),C.equal (C.parameter x) (C.parameter y)])
      C.satisfiability (C.simplifyWith comparison bundle) `H.shouldBe` C.Inconsistent
    H.it "discharges the complement of a finite occurs-check contradiction" $ do
      let bundle = C.build $ do
            x <- C.fresh
            pure ([C.parameter x],C.different (C.parameter x) (C.tuple [C.parameter x]))
      map C.inspect (C.solutions (C.simplifyWith comparison bundle)) `H.shouldBe`
        [C.BundleView [C.ParameterView 0] (C.ConjunctionView [])]
    H.it "does not call differing opaque representations semantically unequal" $ do
      let bundle = C.build (pure ([],C.different (C.atom "a") (C.atom "b")))
          result = C.simplifyWith (\_ _ -> C.UnknownAtoms) bundle
      C.satisfiability result `H.shouldBe` C.Undetermined
      map C.inspect (C.solutions result) `H.shouldBe`
        [C.BundleView [] (C.ConjunctionView [C.DisequalityView (C.AtomView "a") (C.AtomView "b")])]
    H.it "retains undecided positive obligations even when exclusions have witnesses" $ do
      let bundle = C.build $ do
            x <- C.fresh
            pure ([C.parameter x],C.allOf [C.equal (C.atom "a") (C.atom "b"),C.different (C.parameter x) (C.atom "a")])
      C.satisfiability (C.simplifyWith (\_ _ -> C.UnknownAtoms) bundle) `H.shouldBe` C.Undetermined
    H.it "imports exclusion-only variables with fresh, correlated binders" $ do
      let original = C.build $ do
            x <- C.fresh
            pure ([],C.different (C.parameter x) (C.atom "a"))
          combined = C.build $ do
            (xs,a) <- C.importBundle original
            (ys,b) <- C.importBundle original
            pure (xs ++ ys,C.allOf [a,b])
      C.inspect combined `H.shouldBe` C.BundleView [] (C.ConjunctionView
        [C.DisequalityView (C.ParameterView 0) (C.AtomView "a"),C.DisequalityView (C.ParameterView 1) (C.AtomView "a")])
    H.it "substitutes through negative constraints before deciding them" $ do
      let bundle = C.build $ do
            x <- C.fresh
            pure ([],C.substituteFormula [(x,C.atom "a")] (C.different (C.parameter x) (C.atom "a")))
      C.satisfiability (C.simplifyWith comparison bundle) `H.shouldBe` C.Inconsistent
    H.it "re-simplifying symbolic exclusions preserves the result" $ do
      let bundle = C.build $ do
            x <- C.fresh
            pure ([C.parameter x],C.different (C.parameter x) (C.atom "a"))
          once = C.simplifyWith comparison bundle
      concatMap (map C.inspect . C.solutions . C.simplifyWith comparison) (C.solutions once)
        `H.shouldBe` map C.inspect (C.solutions once)
  H.describe "Finite/cofinite domain guards on unknown inputs" $ do
    H.it "unless preserves the input and excludes every defined key, including false/empty outputs" $ do
      result <- query "(unless f)(x)"
      views result `H.shouldMatchList`
        [("?v0 (unrestricted)",[],[("?v0 (unrestricted)","1"),("?v0 (unrestricted)","2")])]
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
    H.it "supports empty-relation keys as an excluded unit domain" $ do
      result <- query "(unless { {} => {} })(x)"
      views result `H.shouldMatchList` [("?v0 (unrestricted)",[],[("?v0 (unrestricted)","{}")])]
    H.it "positive and negative guards cannot both match one unknown" $ do
      result <- query "[(if f)(x), (unless f)(x)]"
      E.outcomeExistence result `H.shouldBe` E.CertainlyEmpty
    H.it "overlay retains explicit left results and a complementary identity background" $ do
      result <- query "fallback(x)"
      views result `H.shouldMatchList`
        [("false",[(0,"1")],[]),("{}",[(0,"2")],[]),
         ("?v0 (unrestricted)",[],[("?v0 (unrestricted)","1"),("?v0 (unrestricted)","2")])]
    H.it "later refinements reject a forbidden background input" $ do
      result <- query "[eq([x, 1]), (unless f)(x)]"
      E.outcomeExistence result `H.shouldBe` E.CertainlyEmpty
    H.it "later refinements discharge satisfied exclusions without changing the original input" $ do
      result <- query "[eq([x, 3]), (unless f)(x), x]"
      views result `H.shouldMatchList` [("[{ ?x => ?x }, 3, 3]",[(0,"3")],[])]
    H.it "known tuple shape makes numeric exclusions irrelevant" $ do
      result <- query "(unless f)([x])"
      case E.inspectOutcome result of
        E.CompleteResults values -> map E.renderValue (NonEmpty.toList values) `H.shouldBe` ["[?v0 (unrestricted)]"]
        other -> H.expectationFailure (show other)
    H.it "retains exclusions through unsupported later work and diagnostic stripping" $ do
      result <- query "[(unless f)(x), x(0)]"
      case E.inspectOutcome result of
        E.IncompleteResults [] residuals -> case E.residualContext (E.inspectResidual (NonEmpty.head residuals)) of
          E.RefinedVariables _ [] exclusions _ _ -> length exclusions `H.shouldBe` 2
          other -> H.expectationFailure (show other)
        other -> H.expectationFailure (show other)
      E.equalOutcomeRepresentations result (E.stripOutcomeDiagnostics result) `H.shouldBe` True
  H.describe "Symbolic lookup agrees with concrete table lookup after refinement" $
    mapM_ (\(relation,input) -> H.it (relation ++ " at " ++ input) $ do
      env <- environment
      expression <- checked (Parser.parseExpression "concrete" ("(" ++ relation ++ ")(" ++ input ++ ")"))
      expected <- checked (E.evaluateExpression env expression)
      symbolic <- query ("[eq([x, " ++ input ++ "]), (" ++ relation ++ ")(x)]")
      let actual = case E.inspectOutcome symbolic of
            E.ProvedFailure -> []
            E.ConstrainedResults _ results [] ->
              [E.renderValue output | item <- NonEmpty.toList results,
                E.TupleValues [_,output] <- [E.inspectValue (E.constrainedValue (E.inspectConstrained item))]]
            _ -> ["unexpected incomplete/unconditional result"]
      actual `H.shouldMatchList` map E.renderValue expected)
      [(relation,input) | relation <- ["if f","unless f","fallback","(unless f) else (if f)"],
        input <- ["0","1","2","3","false","{}","[]"]]

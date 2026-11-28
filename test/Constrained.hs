module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.UUID as UUID
import qualified Exfol.Fresh as Fresh
import qualified Data.List.NonEmpty as NonEmpty
import qualified Exfol.Evaluator as E
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as H

source :: String
source = "seed = { 0 => ?x } x = seed(0) y = seed(0) yes = { ?v => ?v } eq = { [?a, ?a] => yes } "

run :: String -> String -> IO E.EvaluationOutcome
run extra query = do
  program <- checked (Parser.parseProgram "constrained" (source ++ extra))
  env <- checked (E.evaluateProgram program)
  expression <- checked (Parser.parseExpression "query" query)
  checked (E.evaluateExpressionOutcome env expression)

checked :: Show a => Either a b -> IO b
checked (Right value) = pure value
checked (Left problem) = H.expectationFailure (show problem) >> fail (show problem)

conditional :: E.EvaluationOutcome -> [(String,[(Int,String)])]
conditional result = case E.inspectOutcome result of
  E.ConstrainedResults _ values _ ->
    [(E.renderValue value,[(n,E.renderValue restriction) | (n,restriction) <- bindings])
      | item <- NonEmpty.toList values, let E.ConstrainedView value bindings _ _ _ = E.inspectConstrained item]
  _ -> []

main :: IO ()
main = H.hspec $ H.describe "Constrained lookup and composition" $ do
  H.it "returns yes with its caller restriction, without stopped work" $ do
    result <- run "" "eq([x, 5])"
    conditional result `H.shouldMatchList` [("{ ?x => ?x }",[(0,"5")])]
    E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
    case E.inspectOutcome result of
      E.ConstrainedResults [] _ [] -> pure ()
      other -> H.expectationFailure (show other)
  H.it "propagates constraints to a sibling tuple component" $ do
    result <- run "" "[eq([x, 5]), x]"
    conditional result `H.shouldMatchList` [("[{ ?x => ?x }, 5]",[(0,"5")])]
  H.it "does not propagate one branch's restriction into a different branch" $ do
    result <- run "f = { 1 => 10; 2 => 20 }" "[f(x), x]"
    conditional result `H.shouldMatchList` [("[10, 1]",[(0,"1")]),("[20, 2]",[(0,"2")])]
  H.it "conjoins correlations across alternatives rather than taking independent candidates" $ do
    result <- run "f = { 1 => 10; 2 => 20 }" "[f(x), f(x), x]"
    conditional result `H.shouldMatchList` [("[10, 10, 1]",[(0,"1")]),("[20, 20, 2]",[(0,"2")])]
  H.it "proves jointly contradictory tuple branches empty" $ do
    result <- run "" "[eq([x, 5]), eq([x, 6])]"
    E.outcomeExistence result `H.shouldBe` E.CertainlyEmpty
  H.it "keeps independently allocated unknowns independent" $ do
    result <- run "" "[eq([x, 5]), eq([y, 6]), x, y]"
    conditional result `H.shouldMatchList` [("[{ ?x => ?x }, { ?x => ?x }, 5, 6]",[(0,"5"),(1,"6")])]
  H.it "propagates alias equality through the joint context" $ do
    result <- run "" "[eq([x, y]), eq([y, 5]), x, y]"
    conditional result `H.shouldMatchList` [("[{ ?x => ?x }, { ?x => ?x }, 5, 5]",[(0,"5"),(1,"5")])]
  H.it "consumes a constrained value as the input of a later lookup" $ do
    result <- run "f = { 1 => 10; 2 => 20 } g = { 10 => true; 20 => false }" "g(f(x))"
    conditional result `H.shouldMatchList` [("true",[(0,"1")]),("false",[(0,"2")])]
  H.it "removes a constrained branch whose next lookup fails" $ do
    result <- run "f = { 1 => 10; 2 => 20 } g = { 20 => false }" "g(f(x))"
    conditional result `H.shouldMatchList` [("false",[(0,"2")])]
  H.it "can consume a constrained relation-valued target" $ do
    result <- run "maker = { 1 => { 5 => true }; 2 => { 5 => false } }" "maker(x)(5)"
    conditional result `H.shouldMatchList` [("true",[(0,"1")]),("false",[(0,"2")])]
  H.it "preserves restrictions through unary table operations" $ do
    result <- run "maker = { 1 => { 5 => true } }" "if maker(x)"
    conditional result `H.shouldMatchList` [("{ 5 => 5 }",[(0,"1")])]
  H.it "preserves restrictions through eager table composition" $ do
    result <- run "maker = { 1 => { 5 => true } }" "maker(x) then { true => 9 }"
    conditional result `H.shouldMatchList` [("{ 5 => 9 }",[(0,"1")])]
  H.it "distinguishes conditional empty relation values from failed lookup" $ do
    result <- run "f = { 1 => {} }" "f(x)"
    conditional result `H.shouldMatchList` [("{}",[(0,"1")])]
    E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
  H.it "freshens output-only binders once and retains their sharing" $ do
    result <- run "f = { [?a, ?a] => [?a, ?b, ?b] }" "f([x, 5])"
    conditional result `H.shouldMatchList` [("[5, ?v2 (unrestricted), ?v2 (unrestricted)]",[(0,"5")])]
  H.it "retains newly inferred structure for an unknown input" $ do
    result <- run "head = { [?a] => ?a }" "head(x)"
    conditional result `H.shouldMatchList` [("?v2 (unrestricted)",[(0,"[?v2 (unrestricted)]")])]
  H.it "retains context even when later work remains unsupported" $ do
    result <- run "" "[eq([x, 5]), y(0)]"
    E.outcomeExistence result `H.shouldBe` E.ExistenceUndetermined
    case E.inspectOutcome result of
      E.IncompleteResults [] residuals -> case E.residualContext (E.inspectResidual (NonEmpty.head residuals)) of
        E.RefinedVariables _ bindings _ _ _ -> [(n,E.renderValue value) | (n,value) <- bindings] `H.shouldBe` [(0,"5")]
        other -> H.expectationFailure (show other)
      other -> H.expectationFailure (show other)
  H.it "does not mutate the lexical environment when refining an inspection" $ do
    program <- checked (Parser.parseProgram "immutable" source)
    env <- checked (E.evaluateProgram program)
    query <- checked (Parser.parseExpression "query" "eq([x, 5])")
    _ <- checked (E.evaluateExpressionOutcome env query)
    fmap (map E.renderValue) (E.lookupName env ["x"]) `H.shouldBe` Right ["?v0 (unrestricted)"]
  H.it "diagnostic stripping preserves constrained representations" $ do
    result <- run "" "[eq([x, 5]), y(0)]"
    E.equalOutcomeRepresentations result (E.stripOutcomeDiagnostics result) `H.shouldBe` True
  H.it "bindings retain constraints on a constant output and refine the caller" $ do
    program <- checked (Parser.parseProgram "strict" (source ++ "main = eq([x, 5])"))
    env <- checked (E.evaluateProgram program)
    fmap (map E.renderValue) (E.lookupName env ["x"]) `H.shouldBe` Right ["5"]

  H.it "resolved fresh operands execute once while their result gains a context" $ do
    program <- checked (Parser.parseProgram "effects" source)
    env <- checked (E.evaluateProgram program)
    query <- checked (Parser.parseExpression "query" "[eq([x, 5]), new]")
    let first = UUID.fromWords 0 0 0 1
        second = UUID.fromWords 0 0 0 2
        (evaluated,rest) = State.runState (E.evaluateExpressionOutcomeWith Fresh.fromList env query) [first,second]
    rest `H.shouldBe` [second]
    (result,_) <- checked evaluated
    conditional result `H.shouldMatchList`
      [("[{ ?x => ?x }, tag \"00000000-0000-0000-0000-000000000001\"]",[(0,"5")])]
  H.describe "finite reference checks for correlated lookup products" $
    mapM_ (\(firstMask,secondMask) -> H.it (show (firstMask,secondMask)) $ do
      let present :: Int -> Int -> Bool
          present mask key = (mask `div` (2 ^ (key - 1))) `mod` 2 == 1
          declaration :: String -> Int -> Int -> String
          declaration name scale mask = case [show key ++ " => " ++ show (key * scale) | key <- [1,2], present mask key] of
            [] -> "empty " ++ name ++ " "
            rows -> name ++ " = { " ++ join rows ++ " } "
          join :: [String] -> String
          join [] = ""
          join [row] = row
          join (row:rows) = row ++ "; " ++ join rows
          extra = declaration "f" 10 firstMask ++ declaration "g" 100 secondMask
          expected = [("[" ++ show (key * 10) ++ ", " ++ show (key * 100) ++ ", " ++ show key ++ "]",[(0,show key)])
            | key <- [1,2], present firstMask key, present secondMask key]
      result <- run extra "[f(x), g(x), x]"
      conditional result `H.shouldMatchList` expected
      E.outcomeExistence result `H.shouldBe` if null expected then E.CertainlyEmpty else E.CertainlyNonempty)
      [(firstMask,secondMask) | firstMask <- [0..3 :: Int], secondMask <- [0..3 :: Int]]

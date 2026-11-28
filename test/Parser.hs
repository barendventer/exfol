{-# LANGUAGE GADTs #-}
module Main (main) where

import qualified Data.Either as Either
import qualified Data.List as List
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Test.Hspec as Hspec
import qualified System.Directory as Directory

parse :: String -> Either String Syntax.Expression
parse source = case Parser.parseExpression "test.exfol" source of
  Left problem -> Left (Parser.renderError problem)
  Right result -> Right (Syntax.contents result)

main :: IO ()
main = Hspec.hspec $ Hspec.describe "Parser" $ do
  shape "parses positive membership as a constraint" "(free where free in kinds [relation])" $ \expression -> case expression of
    Syntax.Restricted Nothing _ [Syntax.Located _ (Syntax.Member _ _)] -> True
    _ -> False
  shape "distinguishes membership from the enclosing let delimiter" "let input=free where input in kinds [relation] in input" $ \expression -> case expression of
    Syntax.Let "input" (Syntax.Located _ (Syntax.Restricted (Just "input") _ [Syntax.Located _ (Syntax.Member _ _)])) _ -> True
    _ -> False
  shape "membership accepts a composed domain expression" "(free where free in first then second else third)" $ \expression -> case expression of
    Syntax.Restricted Nothing _ [Syntax.Located _ (Syntax.Member _ (Syntax.Located _ (Syntax.Binary Syntax.Else _ _)))] -> True
    _ -> False
  shape "parenthesized expression constraints have no result binder" "(7 where 7 != 0)" $ \expression -> case expression of
    Syntax.Restricted Nothing _ [_] -> True
    _ -> False
  shape "local initializer constraints use the local result name" "let x = 7 where x != 0 in x" $ \expression -> case expression of
    Syntax.Let "x" initializer _ -> case Syntax.contents initializer of
      Syntax.Restricted (Just "x") _ [_] -> True
      _ -> False
    _ -> False
  shape "enclosing association references are explicit atoms" "^(?x)" $ \expression -> case expression of
    Syntax.Enclosing inner -> Syntax.contents inner == Syntax.Parameter "x"
    _ -> False
  shape "let body includes composition" "let x = f in x then g" $ \expression -> case expression of
    Syntax.Let "x" _ body -> case Syntax.contents body of
      Syntax.Binary Syntax.Then _ _ -> True
      _ -> False
    _ -> False
  shape "then binds more tightly than else" "f else g then h" $ \expression -> case expression of
    Syntax.Binary Syntax.Else _ right -> case Syntax.contents right of
      Syntax.Binary Syntax.Then _ _ -> True
      _ -> False
    _ -> False
  shape "else is left associative" "f else g else h" $ \expression -> case expression of
    Syntax.Binary Syntax.Else left _ -> case Syntax.contents left of
      Syntax.Binary Syntax.Else _ _ -> True
      _ -> False
    _ -> False
  shape "then is left associative" "f then g then h" $ \expression -> case expression of
    Syntax.Binary Syntax.Then left _ -> case Syntax.contents left of
      Syntax.Binary Syntax.Then _ _ -> True
      _ -> False
    _ -> False
  shape "application binds more tightly than prefix" "unless f(x)" $ \expression -> case expression of
    Syntax.Unary Syntax.Unless inner -> case Syntax.contents inner of
      Syntax.Apply _ _ -> True
      _ -> False
    _ -> False
  shape "nested relations retain references for scope resolution" "{ ?x => { ?y => [?x, ?y] } }" $ \expression ->
    case expression of Syntax.Relation [_] -> True; _ -> False
  Hspec.it "decodes string escapes" $
    parse "\"a\\n\\\"\\\\\"" `Hspec.shouldBe` Right (Syntax.Text "a\n\"\\")
  shape "attaches constraints to the whole association" "{?x=>?y where ?y=[?x,?x], ?x!=0}" $ \expression -> case expression of
    Syntax.Relation [Syntax.Located _ (Syntax.ConstrainedAssociation _ _ [_,_])] -> True
    _ -> False
  Hspec.it "parses attached declaration constraints after a full initializer" $
    case Parser.parseProgram "constraints" "x=f then g else h where x != 0" of
      Right (Syntax.Program [Syntax.Located _ (Syntax.Define "x" (Syntax.Located _ (Syntax.Restricted (Just "x") _ [_])))]) -> pure ()
      other -> Hspec.expectationFailure (show other)
  Hspec.it "parses an existing nominal reference without interpreting it as new" $
    parse "tag \"00000000-0000-0000-0000-000000000001\"" `Hspec.shouldBe`
      Right (Syntax.TagLiteral "00000000-0000-0000-0000-000000000001")
  Hspec.it "decodes Unicode escapes including control characters" $
    parse "\"\\u{0}\\u{3bb}\"" `Hspec.shouldBe` Right (Syntax.Text "\0λ")
  Hspec.it "retains tag as an ordinary binding and call name" $
    parse "tag(1)" `Hspec.shouldSatisfy` Either.isRight
  Hspec.describe "invalid constraint syntax" $
    mapM_ (\source -> Hspec.it source $ Parser.parseProgram "bad" source `Hspec.shouldSatisfy` Either.isLeft)
      ["x=free where x in", "x=free where in kinds [relation]", "x=free where x in kinds [relation],", "x=free where", "x=free where x==1", "x=free where x!=", "f={?x=>?x where ?x!=0,}", "x=\"\\u{110000}\"", "x=\"\\u{10000000000000000}\""]
  Hspec.it "parses free as an anonymous variable expression" $
    parse "free" `Hspec.shouldBe` Right Syntax.Free
  Hspec.it "reserves free as a binding name" $
    Parser.parseProgram "reserved.exfol" "free = 5" `Hspec.shouldSatisfy` Either.isLeft
  Hspec.it "retains free prefixes in identifiers" $
    parse "freeValue" `Hspec.shouldBe` Right (Syntax.Name ["freeValue"])
  Hspec.it "retains reserved-word prefixes in identifiers" $
    parse "otherwise.thenValue.thisValue" `Hspec.shouldBe` Right (Syntax.Name ["otherwise", "thenValue", "thisValue"])
  Hspec.describe "invalid expressions" $
    mapM_ (\source -> Hspec.it ("rejects " ++ show source) $
      parse source `Hspec.shouldSatisfy` Either.isLeft)
      [ "this", "?this", "?free", "?then", "? x", "١٢", ":some", "f @ x", "\"\\q\""
      , "{ 1 => 2 3 => 4 }", "[1 2]", "f(1, 2)", "12abc"
      , "f then", "unless", "[1,", "{ ?x =>", "f("
      ]
  Hspec.it "reserves this in declarations without defining self-reference" $
    Parser.parseProgram "reserved.exfol" "this = 5" `Hspec.shouldSatisfy` Either.isLeft
  Hspec.it "allows absurd as an ordinary identifier" $
    Parser.parseProgram "identifier" "absurd = 1" `Hspec.shouldSatisfy` Either.isRight
  Hspec.it "rejects the removed absent-result declaration syntax" $
    Parser.parseProgram "declaration" "absurd missing = f(3)" `Hspec.shouldSatisfy` Either.isLeft
  Hspec.it "parses equality assertions with full relation expressions" $
    case Parser.parseProgram "assertion" "assert f then g else h == converse r;" of
      Right (Syntax.Program [Syntax.Located _ (Syntax.AssertEqual left right)]) -> do
        Syntax.contents left `Hspec.shouldSatisfy` (\x -> case x of Syntax.Binary Syntax.Else _ _ -> True; _ -> False)
        Syntax.contents right `Hspec.shouldSatisfy` (\x -> case x of Syntax.Unary Syntax.Converse _ -> True; _ -> False)
      other -> Hspec.expectationFailure (show other)
  Hspec.it "parses adjacent declarations after assertion operands" $
    case Parser.parseProgram "assertion" "x = 1 assert x == 1 assert x == x y = 2" of
      Right (Syntax.Program [_, Syntax.Located _ (Syntax.AssertEqual _ _), Syntax.Located _ (Syntax.AssertEqual _ _), _]) -> pure ()
      other -> Hspec.expectationFailure (show other)
  Hspec.it "parses output-emptiness assertions inside modules with full expressions" $
    case Parser.parseProgram "assertion" "M { assert empty (f then g)(1); x = 2 }" of
      Right (Syntax.Program [Syntax.Located _ (Syntax.Module "M" [Syntax.Located _ (Syntax.AssertEmpty body), _])]) ->
        Syntax.contents body `Hspec.shouldSatisfy` (\x -> case x of Syntax.Apply _ _ -> True; _ -> False)
      other -> Hspec.expectationFailure (show other)
  Hspec.it "does not treat empty-prefixed names as assertion modifiers" $
    Parser.parseProgram "assertion" "assert emptyValue == emptyValue" `Hspec.shouldSatisfy` Either.isRight
  Hspec.describe "invalid assertions" $
    mapM_ (\source -> Hspec.it ("rejects " ++ source) $
      Parser.parseProgram "assertion" source `Hspec.shouldSatisfy` Either.isLeft)
      ["assert", "assert 1", "assert 1 = 1", "assert == 1", "assert 1 ==", "assert 1 == 1 == 1", "assert = 1", "?assert = 1", "assert empty", "assert empty == 1", "assert empty 1 == 1", "assert empty = 1"]
  Hspec.it "does not reserve names merely starting with assert" $
    parse "assertValue" `Hspec.shouldBe` Right (Syntax.Name ["assertValue"])
  Hspec.it "retains filename and line in diagnostics" $
    case Parser.parseProgram "broken.exfol" "ok = true\nbad = [1 2]" of
      Left problem -> do
        Parser.renderError problem `Hspec.shouldSatisfy` List.isInfixOf "broken.exfol"
        Parser.renderError problem `Hspec.shouldSatisfy` List.isInfixOf "line 2"
      Right program -> Hspec.expectationFailure ("Unexpected success: " ++ show program)
  Hspec.it "parses empty declarations and modules" $
    case Parser.parseProgram "test" "empty no\nempty bad = {}\nM { tag = new; empty none }" of
      Right (Syntax.Program [_, _, Syntax.Located _ (Syntax.Module "M" [_, _])]) -> pure ()
      other -> Hspec.expectationFailure ("Unexpected parse: " ++ show other)
  Hspec.it "leaves semantic empty assertions to evaluation" $
    Parser.parseProgram "test" "empty nonempty = { 1 => 2 }" `Hspec.shouldSatisfy` Either.isRight
  Hspec.it "starts the parameter span at its question mark" $
    case Parser.parseExpression "span.exfol" "\n  ?x" of
      Right term -> Syntax.start (Syntax.location term) `Hspec.shouldBe` Syntax.Position 2 3
      Left problem -> Hspec.expectationFailure (Parser.renderError problem)
  Hspec.describe "example files" $ do
    paths <- Hspec.runIO (Directory.listDirectory "examples")
    mapM_ (fixture . ("examples/" ++)) (List.sort (filter (List.isSuffixOf ".exfol") paths))
  Hspec.describe "higher-order acceptance files" $
    mapM_ fixture
      [ "test/higher-order/all-value-positions.exfol"
      , "test/higher-order/relation-results.exfol"
      , "test/higher-order/singleton-associations.exfol"
      , "test/higher-order/extensional-relation-key.exfol"
      , "test/higher-order/identity-key-alpha.exfol"
      , "test/higher-order/symbolic-relation-key.exfol"
      , "test/higher-order/symbolic-key-alpha.exfol"
      , "test/higher-order/symbolic-relation-result.exfol"
      , "test/higher-order/symbolic-relation-both-sides.exfol"
      , "test/higher-order/identity-preserves-symbolic.exfol"
      , "test/higher-order/apply.exfol"
      , "test/higher-order/apply-multivalued.exfol"
      , "test/higher-order/apply-empty-result.exfol"
      , "test/higher-order/constant-capture.exfol"
      , "test/higher-order/independent-captures.exfol"
      , "test/higher-order/lexical-capture.exfol"
      , "test/higher-order/compose.exfol"
      , "test/higher-order/compose-multivalued.exfol"
      , "test/higher-order/map-outputs.exfol"
      , "test/higher-order/map-outputs-deduplication.exfol"
      , "test/higher-order/pointwise-agreement.exfol"
      ]
  where
    fixture path = Hspec.it ("parses " ++ path) $ do
      source <- readFile path
      case Parser.parseProgram path source of
        Left problem -> Hspec.expectationFailure (Parser.renderError problem)
        Right _ -> pure ()

-- Report the actual AST (or parse error) when a structural expectation fails.
shape :: String -> String -> (Syntax.Expression -> Bool) -> Hspec.Spec
shape description source predicate = Hspec.it description $
  parse source `Hspec.shouldSatisfy` either (const False) predicate

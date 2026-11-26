{-# LANGUAGE GADTs #-}
module Main (main) where

import qualified Data.Either as Either
import qualified Data.List as List
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Test.Hspec as Hspec

parse :: String -> Either String Syntax.Expression
parse source = case Parser.parseExpression "test.exfol" source of
  Left problem -> Left (Parser.renderError problem)
  Right result -> Right (Syntax.contents result)

main :: IO ()
main = Hspec.hspec $ Hspec.describe "Parser" $ do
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
  Hspec.it "retains reserved-word prefixes in identifiers" $
    parse "otherwise.thenValue" `Hspec.shouldBe` Right (Syntax.Name ["otherwise", "thenValue"])
  Hspec.describe "invalid expressions" $
    mapM_ (\source -> Hspec.it ("rejects " ++ show source) $
      parse source `Hspec.shouldSatisfy` Either.isLeft)
      [ "?then", "? x", "١٢", ":some", "f @ x", "\"\\q\""
      , "{ 1 => 2 3 => 4 }", "[1 2]", "f(1, 2)", "12abc"
      , "f then", "unless", "[1,", "{ ?x =>", "f("
      ]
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
  Hspec.describe "example files" $
    mapM_ fixture ["examples/booleans.exfol", "examples/relations.exfol", "examples/symbolic.exfol", "examples/evaluation.exfol", "examples/fresh.exfol"]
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

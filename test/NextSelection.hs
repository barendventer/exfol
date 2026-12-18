module Main (main) where

import qualified Data.Either as Either
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as Syntax
import Test.Hspec

main :: IO ()
main = hspec $ do
  describe "parser expression ranges" $ do
    it "retains every left-associated application intermediate" $ do
      let source = "x = f a b;"
      Parser.enclosingExpressionRange "test" source 4 4 `shouldBe` Right (Just (Parser.SourceRange 4 5))
      Parser.enclosingExpressionRange "test" source 4 5 `shouldBe` Right (Just (Parser.SourceRange 4 7))
      Parser.enclosingExpressionRange "test" source 4 7 `shouldBe` Right (Just (Parser.SourceRange 4 9))
      Parser.enclosingExpressionRange "test" source 4 9 `shouldBe` Right Nothing
    it "excludes trailing comments and whitespace while retaining internal comments" $ do
      let source = "x = f # middle\n a # trailing\n;"
      Parser.enclosingExpressionRange "test" source 4 5 `shouldBe` Right (Just (Parser.SourceRange 4 17))
    it "uses character offsets for Unicode strings and tabs" $ do
      let source = "x =\t\"😀λ\";"
      Parser.enclosingExpressionRange "test" source 5 5 `shouldBe` Right (Just (Parser.SourceRange 4 8))
    it "selects parentheses, tuples, guards and associations as syntax nodes" $ do
      let source = "x = (a, b) => c : d;"
      Parser.enclosingExpressionRange "test" source 5 6 `shouldBe` Right (Just (Parser.SourceRange 4 10))
      Parser.enclosingExpressionRange "test" source 4 10 `shouldBe` Right (Just (Parser.SourceRange 4 15))
      Parser.enclosingExpressionRange "test" source 4 15 `shouldBe` Right (Just (Parser.SourceRange 4 19))
      Parser.enclosingExpressionRange "test" "x = ((a));" 6 7 `shouldBe` Right (Just (Parser.SourceRange 5 8))
    it "does not select declaration names or delimiters" $ do
      Parser.enclosingExpressionRange "test" "x = a;" 0 0 `shouldBe` Right Nothing
      Parser.enclosingExpressionRange "test" "x = a;" 5 5 `shouldBe` Right Nothing
    it "reports invalid whole programs even when the cursor's atom parses" $ do
      Parser.enclosingExpressionRange "test" "x = a; broken = (" 4 4 `shouldSatisfy` Either.isLeft
    it "preserves the parser's original AST" $ do
      Parser.parseExpression "test" "f a b" `shouldBe`
        Right (Syntax.Apply (Syntax.Apply (Syntax.Name ["f"]) (Syntax.Name ["a"])) (Syntax.Name ["b"]))
    it "certifies evaluation positions but excludes staged and pattern subtrees" $ do
      Parser.selectedRangeIsEvaluationContext "test" "x = f a;" 6 7 `shouldBe` Right True
      Parser.selectedRangeIsEvaluationContext "test" "x = '(f a);" 6 9 `shouldBe` Right False
      Parser.selectedRangeIsEvaluationContext "test" "x = f a => g b;" 4 7 `shouldBe` Right False
      Parser.selectedRangeIsEvaluationContext "test" "x = f a => g b;" 11 14 `shouldBe` Right True
      Parser.selectedRangeIsEvaluationContext "test" "x = (@hint f a);" 11 14 `shouldBe` Right False
      Parser.selectedRangeIsEvaluationContext "test" "x = f a;" 4 6 `shouldBe` Right False

    it "maps declaration names, cursors and exact declarations to complete RHS nodes" $ do
      let source = "x = f a b;"
      mapM_ (\(start,end) -> Parser.bindingExpressionRange "test" source start end
        `shouldBe` Right (Just (Parser.SourceRange 4 9))) [(0,0),(0,1),(0,10)]
      Parser.bindingExpressionRange "test" source 2 2 `shouldBe` Right Nothing
      Parser.bindingExpressionRange "test" source 4 5 `shouldBe` Right Nothing
    it "uses innermost nested bindings and keeps ordinary ASTs unchanged" $ do
      let source = "x = let { x = f a; } in x;"
      Parser.bindingExpressionRange "test" source 10 11 `shouldBe` Right (Just (Parser.SourceRange 14 17))
      Parser.bindingExpressionRange "test" source 0 1 `shouldBe` Right (Just (Parser.SourceRange 4 25))
      Parser.parseProgram "test" source `shouldBe` Right
        (Syntax.Program [Syntax.Bind "x" (Syntax.Let [Syntax.Bind "x" (Syntax.Apply (Syntax.Name ["f"]) (Syntax.Name ["a"]))] (Syntax.Name ["x"]))])
    it "tracks module bindings and Unicode comments without changing character offsets" $ do
      let source = "# 😀λ\nx = module m { y = 7; };"
      Parser.bindingExpressionRange "test" source 20 21 `shouldBe` Right (Just (Parser.SourceRange 24 25))
    it "does not mistake binding metadata for evaluation certification" $ do
      let source = "x = '(let { y = 7; } in y);"
      Parser.bindingExpressionRange "test" source 12 13 `shouldBe` Right (Just (Parser.SourceRange 16 17))
      Parser.selectedRangeIsEvaluationContext "test" source 16 17 `shouldBe` Right False

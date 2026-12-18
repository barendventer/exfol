module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as Syntax
import Test.Hspec

main :: IO ()
main = hspec $ describe "parser-derived selection contexts" $ do
  it "retains preceding declarations but excludes the selected and later bindings" $ do
    selected "a = 1; b = a; c = 3;" "a;" 1 `shouldBe`
      Right (Just (Parser.SelectionContext (Syntax.Name ["a"])
        [Parser.Declarations [Syntax.Bind "a" (Syntax.Number 1)]]))
  it "preserves nested let shadowing and sequential prefixes" $ do
    selected "x = 1; value = let { x = 2; y = x; } in y;" "x;" 1 `shouldBe`
      Right (Just (Parser.SelectionContext (Syntax.Name ["x"])
        [ Parser.Declarations [Syntax.Bind "x" (Syntax.Number 1)]
        , Parser.Declarations [Syntax.Bind "x" (Syntax.Number 2)] ]))
  it "retains each enclosing association input in lexical order" $ do
    selected "f = ?x => (?y => (x, y));" "(x, y)" 6 `shouldBe`
      Right (Just (Parser.SelectionContext (Syntax.Array [Syntax.Name ["x"], Syntax.Name ["y"]])
        [ Parser.Declarations []
        , Parser.AssociationInput (Syntax.Introduce "x")
        , Parser.AssociationInput (Syntax.Introduce "y") ]))
  it "retains the whole let declaration list for its body" $ do
    selected "v = let { a = 1; b = a; } in b;" "b;" 1 `shouldBe`
      Right (Just (Parser.SelectionContext (Syntax.Name ["b"])
        [ Parser.Declarations []
        , Parser.Declarations [Syntax.Bind "a" (Syntax.Number 1), Syntax.Bind "b" (Syntax.Name ["a"])] ]))
  it "marks module scope and retains the module's preceding declarations" $ do
    selected "m = module M { a = 1; b = a; };" "a;" 1 `shouldBe`
      Right (Just (Parser.SelectionContext (Syntax.Name ["a"])
        [Parser.Declarations [], Parser.ModuleScope "M", Parser.Declarations [Syntax.Bind "a" (Syntax.Number 1)]]))
  it "marks comprehension children rather than losing their joint scope" $ do
    selected "v = collect x from { ?x; };" "x from" 1 `shouldBe`
      Right (Just (Parser.SelectionContext (Syntax.Name ["x"])
        [Parser.Declarations [], Parser.CollectScope]))
  it "does not certify quotation, annotations, or association patterns" $ do
    selected "v = '(x);" "x" 1 `shouldBe` Right Nothing
    selected "v = (@tag(x) y);" "x" 1 `shouldBe` Right Nothing
    selected "v = ?x => x;" "?x" 2 `shouldBe` Right Nothing
  it "rejects a partial expression range" $ do
    selected "v = hello;" "hello" 3 `shouldBe` Right Nothing

-- Select the first occurrence of a marker, optionally omitting its trailing
-- delimiter. The association example includes the enclosing parentheses.
selected :: String -> String -> Int -> Either String (Maybe Parser.SelectionContext)
selected source marker width = case List.findIndex (List.isPrefixOf marker) (List.tails source) of
  Nothing -> Left "test marker absent"
  Just start -> either (Left . show) Right (Parser.selectionContextAt "selection.exfol" source start (start + width))

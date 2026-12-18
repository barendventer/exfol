module Main (main) where

import qualified Exfol.Next.Format as Format
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as Syntax
import Test.Hspec (describe, hspec, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "generated expression layout" $ do
    it "retains compact output for a short association" $
      Format.formatExpression (Syntax.Associate (Syntax.Introduce "x") (name "x"))
        `shouldBe` "(?x => x)"
    it "wraps a long cloud with two-space indentation" $ do
      let output = Format.formatExpression (Syntax.Choice (replicate 12 (Syntax.Text "a long member")))
      output `shouldSatisfy` elem '\n'
      lines output `shouldSatisfy` all ((<= 88) . length)
      lines output !! 1 `shouldBe` "  \"a long member\";"
    it "preserves escaped string tokens even when they exceed the target width" $ do
      let value = Syntax.Text (replicate 95 'x' ++ "\"\\\n\r\t")
      Format.formatExpression value `shouldBe` Syntax.renderExpression value
      roundTrip value
    it "preserves every constructor, nested scopes and annotations" $
      mapM_ roundTrip examples
    it "preserves long nested grouping with stable second formatting" $
      roundTrip (Syntax.Let
        [Syntax.Bind "longBinding" (Syntax.Choice examples)]
        (Syntax.Apply (name "longBinding") (Syntax.Array examples)))

name :: String -> Syntax.Expression
name value = Syntax.Name [value]

roundTrip :: Syntax.Expression -> IO ()
roundTrip value = do
  let output = Format.formatExpression value
      parsed = Parser.parseExpression "<formatted>" output
  fmap (const ()) parsed `shouldBe` Right ()
  parsed `shouldBe` Right value
  fmap Format.formatExpression parsed `shouldBe` Right output

examples :: [Syntax.Expression]
examples =
  [ Syntax.Name ["outer", "inner"], Syntax.Introduce "x", Syntax.Number (-23)
  , Syntax.Text "quoted \" text\\\n", Syntax.New, Syntax.Free
  , Syntax.Choice [], Syntax.Choice [name "a", name "b"]
  , Syntax.Array [], Syntax.Array [name "a"], Syntax.Array [name "a", name "b"]
  , Syntax.Complete [], Syntax.Complete [name "a", name "b"]
  , Syntax.Collect (name "x") [Syntax.Associate (Syntax.Introduce "x") (name "x")]
  , Syntax.Apply (name "f") (name "x")
  , Syntax.Associate (name "a") (Syntax.Associate (name "b") (name "c"))
  , Syntax.Guard (name "a") (Syntax.Guard (name "b") (name "c"))
  , Syntax.Not (name "a"), Syntax.Select (name "a")
  , Syntax.Quote (Syntax.Embed (Syntax.Splice (name "a")))
  , Syntax.Let declarations (name "x"), Syntax.Module "sample" declarations
  , Syntax.Import False (name "sample"), Syntax.Import True (name "sample")
  , Syntax.Annotated [annotation] (name "x")
  ]
  where
    annotation = Syntax.Annotation ["tool", "label"] [Syntax.Text "metadata", name "x"]
    declarations =
      [ Syntax.Bind "x" (Syntax.Number 1)
      , Syntax.Namespace "nested" [Syntax.Bind "y" (Syntax.Array [name "x"])]
      , Syntax.Spread (name "other")
      , Syntax.AnnotatedDeclaration [annotation] (Syntax.Bind "z" (name "x"))
      ]

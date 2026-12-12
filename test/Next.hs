module Main (main) where

import qualified Data.List as List
import qualified System.Exit as Exit
import qualified System.Process as Process
import qualified Exfol.Next.Check as Check
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as Syntax
import qualified System.Directory as Directory
import Test.Hspec (describe, hspec, it, shouldBe, shouldSatisfy, expectationFailure)

main :: IO ()
main = hspec $ do
  describe "family grammar precedence" $ do
    it "associates application left and arrows right" $ do
      parse "f x y" `shouldBe` Right (Syntax.Apply (Syntax.Apply (name "f") (name "x")) (name "y"))
      parse "?a => ?b => a" `shouldBe` Right (Syntax.Associate (Syntax.Introduce "a") (Syntax.Associate (Syntax.Introduce "b") (name "a")))
    it "guards the whole association unless grouped inside its output" $ do
      parse "a => b : c" `shouldBe` Right (Syntax.Guard (Syntax.Associate (name "a") (name "b")) (name "c"))
      parse "a => (b : c)" `shouldBe` Right (Syntax.Associate (name "a") (Syntax.Guard (name "b") (name "c")))
    it "chains constraints left while preserving explicitly nested conditions" $ do
      parse "a : b : c" `shouldBe` Right (Syntax.Guard (Syntax.Guard (name "a") (name "b")) (name "c"))
      parse "a : (b : c)" `shouldBe` Right (Syntax.Guard (name "a") (Syntax.Guard (name "b") (name "c")))
      parse "a => b : c : d" `shouldBe` Right (Syntax.Guard
        (Syntax.Guard (Syntax.Associate (name "a") (name "b")) (name "c")) (name "d"))
    it "round trips both constraint groupings inside quotations" $ do
      mapM_ checkExpression ["'(a : b : c)", "'(a : (b : c))"]
    it "selects tightly, including in application arguments" $ do
      parse "f ...x" `shouldBe` Right (Syntax.Apply (name "f") (Syntax.Select (name "x")))
      parse "...f x" `shouldBe` Right (Syntax.Apply (Syntax.Select (name "f")) (name "x"))
      parse "... x" `shouldSatisfy` isLeft
    it "keeps the De Morgan selection inside complement" $ do
      parse "not ...{not a; not b}" `shouldBe` Right (Syntax.Not (Syntax.Select (Syntax.Choice [Syntax.Not (name "a"), Syntax.Not (name "b")])))
    it "accepts complete products without changing parenthesized arrays" $ do
      parse "[]" `shouldBe` Right (Syntax.Complete [])
      parse "[a]" `shouldBe` Right (Syntax.Complete [name "a"])
      parse "(a,)" `shouldBe` Right (Syntax.Array [name "a"])
      parse "[a,b]:c" `shouldBe` Right (Syntax.Guard (Syntax.Complete [name "a", name "b"]) (name "c"))
    it "parses ordinary and generative imports" $ do
      parse "import fresh Structures.Cell(x)" `shouldBe` Right (Syntax.Import True (Syntax.Apply (Syntax.Name ["Structures", "Cell"]) (name "x")))
    it "retains sequential local declarations and a full expression body" $ do
      parse "let { x = free; y = x; } in y : required" `shouldBe` Right
        (Syntax.Let [Syntax.Bind "x" Syntax.Free, Syntax.Bind "y" (name "x")]
          (Syntax.Guard (name "y") (name "required")))
      parse "f (let {} in x) y" `shouldBe` Right
        (Syntax.Apply (Syntax.Apply (name "f") (Syntax.Let [] (name "x"))) (name "y"))
      parse "let {} in let { x = 3; } in x" `shouldBe` Right
        (Syntax.Let [] (Syntax.Let [Syntax.Bind "x" (Syntax.Number 3)] (name "x")))
    it "round trips local namespace, spread, annotated and module declarations" $ do
      mapM_ checkExpression
        [ "let { namespace N { x = 3; } ...{}; @hint.inspect y = N.x; } in y"
        , "let { M = module M { x = 3; }; } in import M"
        , "'(let { x = $(value); } in x)"
        , "(let {} in x) : required"
        , "let {} in x => y : required"
        ]
    it "requires complete local declaration syntax and reserves its keywords" $ do
      mapM_ (\source -> parse source `shouldSatisfy` isLeft)
        ["let {}", "let {} in", "let { x = 3 } in x", "let x = 3; in x", "let { 3; } in x", "?let", "?in", "N.in"]
      parse "letter" `shouldBe` Right (name "letter")
      parse "inside" `shouldBe` Right (name "inside")
    it "keeps quotation, value embedding and subtree holes distinct" $ do
      parse "'($(x) ~(?tree))" `shouldBe` Right (Syntax.Quote (Syntax.Apply (Syntax.Embed (name "x")) (Syntax.Splice (Syntax.Introduce "tree"))))
    it "requires explicit introduction and reserves keywords as whole words" $ do
      parse "? x" `shouldSatisfy` isLeft
      parse "?this" `shouldSatisfy` isLeft
      parse "this" `shouldSatisfy` isLeft
      parse "freshly" `shouldBe` Right (name "freshly")
      parse "then" `shouldBe` Right (name "then")
    it "validates Unicode scalar escapes" $ do
      parse "\"\\u{1f331}\"" `shouldBe` Right (Syntax.Text "🌱")
      mapM_ (\source -> parse source `shouldSatisfy` isLeft) ["\"\\u{d800}\"", "\"\\u{110000}\"", "\"\\u{0000000}\""]
  describe "scoped collection syntax" $ do
    it "accepts vacuous bodies and retains the required expressions" $ do
      parse "collect 3 from {}" `shouldBe` Right (Syntax.Collect (Syntax.Number 3) [])
      parse "collect x from { ?x : eq x ...{1;3}; x : accepted; }" `shouldBe` Right
        (Syntax.Collect (name "x")
          [ Syntax.Guard (Syntax.Introduce "x")
              (Syntax.Apply (Syntax.Apply (name "eq") (name "x"))
                (Syntax.Select (Syntax.Choice [Syntax.Number 1, Syntax.Number 3])))
          , Syntax.Guard (name "x") (name "accepted")
          ])
    it "keeps existing precedence around an arbitrary head and collection atom" $ do
      parse "collect f x => y : c from {}" `shouldBe` Right
        (Syntax.Collect (Syntax.Guard (Syntax.Associate
          (Syntax.Apply (name "f") (name "x")) (name "y")) (name "c")) [])
      parse "f collect x from {} y" `shouldBe` Right
        (Syntax.Apply (Syntax.Apply (name "f") (Syntax.Collect (name "x") [])) (name "y"))
      parse "collect collect x from {} from {}" `shouldBe` Right
        (Syntax.Collect (Syntax.Collect (name "x") []) [])
    it "requires every clause's semicolon and the complete delimiter syntax" $ do
      mapM_ (\source -> parse source `shouldSatisfy` isLeft)
        [ "collect x from { ?x }", "collect x from { ?x; {}; {} }"
        , "collect x {}", "collect from {}", "collect x from { ; }"
        ]
    it "reserves only the new whole-word keywords" $ do
      mapM_ (\source -> parse source `shouldSatisfy` isLeft)
        ["collect", "from", "?collect", "?from", "N.from"]
      mapM_ (\word -> parse word `shouldBe` Right (name word))
        ["for", "where", "collection", "fromage"]
    it "round trips nested scopes, staged syntax and annotations canonically" $ do
      mapM_ checkExpression
        [ "collect (x => x) from { ?x : eq x ...{3;5}; }"
        , "collect (collect y from { ?y; }) from { ?x; }"
        , "collect '(?formal => $(x)) from { ?x; }"
        , "collect module M { field = 3; } from { {}; }"
        , "collect x from { (@hint.inspect ?x : {}); # clause comment\n {}; }"
        ]
  describe "rewritten examples and stable syntax reconstruction" $ do
    it "parses every next-iteration example and preserves its full tree" $ do
      files <- filter (List.isSuffixOf ".exfol") <$> Directory.listDirectory "examples/next"
      files `shouldSatisfy` (not . null)
      mapM_ checkExample files
    it "round trips boundary forms individually" $ do
      mapM_ checkExpression ["{}", "...{}", "()", "(x)", "(x,)", "[x,]", "{x;x;}", "-15", "import (module M {})", "not (import M)", "?f => (f(?x) => x)"]
  describe "annotations" $ do
    it "preserves stacked declaration and grouped expression annotations" $ do
      let source = "@hint.memoize @check.equal({5}) x = (@debug.trace {});"
      case Parser.parseProgram "annotations" source of
        Left problem -> expectationFailure (show problem)
        Right tree -> do
          tree `shouldBe` Syntax.Program [Syntax.AnnotatedDeclaration
            [Syntax.Annotation ["hint", "memoize"] [], Syntax.Annotation ["check", "equal"] [Syntax.Choice [Syntax.Number 5]]]
            (Syntax.Bind "x" (Syntax.Annotated [Syntax.Annotation ["debug", "trace"] []] (Syntax.Choice [])))]
          Parser.parseProgram "annotations" (Syntax.renderProgram tree) `shouldBe` Right tree
    it "supports annotations on namespace and spread declarations" $ do
      let source = "@hint.inspect namespace N { @check.empty ...{}; }"
      case Parser.parseProgram "annotation-targets" source of
        Left problem -> expectationFailure (show problem)
        Right tree -> Parser.parseProgram "annotation-targets" (Syntax.renderProgram tree) `shouldBe` Right tree
    it "requires a target and rejects malformed arguments" $ do
      mapM_ (\source -> Parser.parseProgram "bad" source `shouldSatisfy` isLeft)
        ["@check.empty", "@check.equal(,) x = {};", "@check.equal({5},) x = 5;"]
    it "compares output sets without observing order or duplicate generation" $ do
      let observe value = if value == name "actual" then Check.Completed [Syntax.Number 5, Syntax.Number 5] else Check.Completed [value]
          members (Syntax.Choice values) = Just values
          members _ = Nothing
      Check.check observe members (name "actual") (Syntax.Annotation ["check", "equal"] [Syntax.Choice [Syntax.Number 5]]) `shouldBe` Check.Passed
    it "distinguishes absent results from one returned empty choice" $ do
      let observe value = if value == name "absent" then Check.Completed [] else Check.Completed [value]
          members (Syntax.Choice values) = Just values
          members _ = Nothing
          empty = Syntax.Annotation ["check", "empty"] []
      Check.check observe members (name "absent") empty `shouldBe` Check.Passed
      Check.check observe members (Syntax.Choice []) empty `shouldBe` Check.Disproved "expected no outputs"
      Check.check observe members (Syntax.Choice []) (Syntax.Annotation ["check", "equal"] [Syntax.Choice [Syntax.Choice []]]) `shouldBe` Check.Passed
    it "never reports unknown, unavailable or incomplete checks as passed" $ do
      let noMembers :: Syntax.Expression -> Maybe [Syntax.Expression]
          noMembers _ = Nothing
          stopped _ = Check.Suspended []
          unavailable _ = Check.NotEvaluated "no evaluator"
          empty = Syntax.Annotation ["check", "empty"] []
      Check.check stopped noMembers (name "x") empty `shouldBe` Check.Unresolved "output existence is unresolved"
      Check.check unavailable noMembers (name "x") empty `shouldBe` Check.Unexecuted "no evaluator"
      Check.check stopped noMembers (name "x") (Syntax.Annotation ["check", "residual"] []) `shouldBe` Check.Passed
      Check.check stopped noMembers (name "x") (Syntax.Annotation ["check", "typo"] []) `shouldBe` Check.Unexecuted "unrecognized annotation"
  describe "family CLI process boundary" $ do
    it "prints reusable source for a rewritten example" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["parse", "examples/next/higher-order.exfol"] ""
      status `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      source <- readFile "examples/next/higher-order.exfol"
      Parser.parseProgram "cli" output `shouldBe` Parser.parseProgram "cli" source
    it "rejects dangling annotations at the process boundary" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["parse", "test/next-annotation-invalid.exfol"] ""
      status `shouldSatisfy` (/= Exit.ExitSuccess)
      output `shouldBe` ""
      errors `shouldSatisfy` List.isInfixOf "test/next-annotation-invalid.exfol"
    it "rejects invalid source with a located diagnostic and nonzero status" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["parse", "test/next-invalid.exfol"] ""
      status `shouldSatisfy` (/= Exit.ExitSuccess)
      output `shouldBe` ""
      errors `shouldSatisfy` List.isInfixOf "test/next-invalid.exfol"
  describe "bounded constructor reconstruction checks" $ do
    let atoms = [Syntax.Name ["x"], Syntax.Introduce "x", Syntax.Number (-3), Syntax.Text "\"\\\n🌱", Syntax.New, Syntax.Free, Syntax.Choice [], Syntax.Array [], Syntax.Complete [], Syntax.Module "M" [], Syntax.Let [] (Syntax.Name ["x"])]
        unary = [Syntax.Let [Syntax.Bind "local" (Syntax.Number 3)], Syntax.Not, Syntax.Select, Syntax.Quote, Syntax.Embed, Syntax.Splice, Syntax.Import False, Syntax.Import True, Syntax.Choice . (:[]), Syntax.Array . (:[]), Syntax.Complete . (:[]), Syntax.Annotated [Syntax.Annotation ["debug", "trace"] []]]
        binary = [Syntax.Apply, Syntax.Associate, Syntax.Guard, \headExpression condition -> Syntax.Collect headExpression [condition]]
        trees = atoms ++ [constructor value | constructor <- unary, value <- atoms] ++ [constructor left right | constructor <- binary, left <- atoms, right <- atoms]
    mapM_ (\tree -> it (show tree) $ do
      let source = Syntax.renderExpression tree
      Parser.parseExpression "constructed" source `shouldBe` Right tree
      fmap Syntax.renderExpression (Parser.parseExpression "constructed" source) `shouldBe` Right source) trees
  where
    name :: String -> Syntax.Expression
    name value = Syntax.Name [value]
    parse :: String -> Either String Syntax.Expression
    parse = either (Left . show) Right . Parser.parseExpression "test"
    isLeft :: Either a b -> Bool
    isLeft (Left _) = True
    isLeft _ = False
    checkExpression :: String -> IO ()
    checkExpression source = case parse source of
      Left problem -> expectationFailure problem
      Right tree -> do
        let printed = Syntax.renderExpression tree
        parse printed `shouldBe` Right tree
        fmap Syntax.renderExpression (parse printed) `shouldBe` Right printed
    checkExample :: FilePath -> IO ()
    checkExample file = do
      let path = "examples/next/" ++ file
      source <- readFile path
      case Parser.parseProgram path source of
        Left problem -> expectationFailure (show problem)
        Right tree -> do
          let printed = Syntax.renderProgram tree
          Parser.parseProgram path printed `shouldBe` Right tree
          fmap Syntax.renderProgram (Parser.parseProgram path printed) `shouldBe` Right printed

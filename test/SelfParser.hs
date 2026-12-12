module Main (main) where

import qualified Control.Exception as Exception
import qualified Exfol.Next.Core as Core
import qualified System.IO as IO
import qualified Data.List as List
import qualified Exfol.Next.Parser as Bootstrap
import qualified Exfol.Next.Syntax as S
import qualified System.Directory as Directory
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (describe, hspec, it, shouldBe, shouldSatisfy, expectationFailure)

main :: IO ()
main = hspec $ do
  describe "array desugaring and general relation matching" $ do
    it "lowers tuple construction to ordinary indexed associations" $
      shouldBe (Core.lower (S.Array [S.Number 7]))
        (Core.Choice [Core.Associate (Core.Number 0) (Core.Number 7)])
    it "uses generated shared references for complete fields" $
      shouldBe (Core.lower (S.Complete [S.Name ["field"]]))
        (Core.Share 0 (Core.Name ["field"])
          (Core.Guard (Core.Choice [Core.Associate (Core.Number 0) (Core.Local 0)])
            (Core.Not (Core.Select (Core.Choice [Core.Not (Core.Local 0)])))))
    mapM_ (\(source, expected) -> it ("evaluates desugared syntax: " ++ source) $ do
      actual <- outputs source
      shouldBe actual (either (Left . show) Right (Bootstrap.parseExpression "expected" expected))
      case actual of
        Left message -> expectationFailure message
        Right reconstructed -> do
          again <- outputs ("...(" ++ S.renderExpression reconstructed ++ ")")
          shouldBe again actual
          case again of
            Left message -> expectationFailure message
            Right second -> do
              stable <- outputs ("...(" ++ S.renderExpression second ++ ")")
              shouldBe stable again)
      [("(?field => [field])(7)", "{{0=>7}}"),
       ("(?field => ([field], [field]))(7)", "{{0=>{0=>7};1=>{0=>7}}}"),
       ("()", "{{}}"), ("[]", "{{}}"),
       ("(1, ...{})", "{{0 => 1}}"),
       ("[1, ...{}]", "{}"),
       ("[1, {}]", "{{0 => 1; 1 => {}}}"),
       ("[1, ...{2;3}]", "{{0 => 1; 1 => 2; 1 => 3}}"),
       ("[1,2]: ...{}", "{}"),
       ("([1,...{}], 9)", "{{1 => 9}}"),
       ("((?a,?b) => a)({1=>8;0=>7})", "{7}"),
       ("({0=>?a;1=>?b} => a)((7,8))", "{7}"),
       ("([?a,?b] => b)({1=>8;0=>7})", "{8}"),
       ("([?a,a] => a)((7,7))", "{7}"),
       ("([?a,a] => a)((7,8))", "{}"),
       ("((?a,...{}) => a)({0=>7})", "{7}"),
       ("([?a,...{}] => a)({0=>7})", "{}"),
       ("({?k=>?v;?l=>?w} => k)({3=>5;4=>6})", "{3;4}"),
       ("({0=>?a;0=>?b} => a)({0=>3;0=>4})", "{3;4}"),
       ("((?a,) => a)({0=>7;1=>8})", "{}")]
    it "refuses an unresolved row count rather than proving a mismatch" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "test/next-evaluation/dependent-pattern.exfol"] ""
      shouldBe (status, output) (Exit.ExitFailure 1, "")
      shouldBe errors "strict value-only API cannot execute pending work\n"
    mapM_ (\(sugar, expansion) -> it ("agrees with explicit expansion: " ++ sugar) $ do
      actual <- outputs sugar
      expected <- outputs expansion
      shouldBe actual expected)
      [("(1, ...{2;3}, ...{})", "{0=>1;1=>...{2;3};2=>...{}}"),
       ("[1, ...{2;3}]", "({0=>1;1=>...{2;3}}): not ...{not 1;not ...{2;3}}"),
       ("[1, ...{}]", "({0=>1;1=>...{}}): not ...{not 1;not ...{}}")]
  describe "Exfol-written expression parser (native process boundary)" $ do
    mapM_ (\(source, expected) -> it ("builds the expected AST: " ++ source) $ do
      (status, output, errors) <- parse "expression" source
      shouldBe status Exit.ExitSuccess
      shouldBe errors ""
      shouldBe (Bootstrap.parseExpression "result-data" output) (Right expected))
      [("f x y", node [text "apply", node [text "apply", name "f", name "x"], name "y"]),
       ("f...x", node [text "apply", name "f", node [text "precipitate", name "x"]]),
       ("f x : c", node [text "guard", node [text "apply", name "f", name "x"], name "c"]),
       ("collect x from {}", node [text "collect", name "x", list []]),
       ("collect x from { ?x; {}; }", node [text "collect", name "x",
         list [node [text "parameter", text "x"], node [text "cloud", list []]]]),
       ("collect collect x from {} from {}", node [text "collect",
         node [text "collect", name "x", list []], list []]),
       ("collect f x => y : c from {}", node [text "collect",
         node [text "guard", node [text "associate", node [text "apply", name "f", name "x"], name "y"], name "c"], list []]),
       ("collect let {} in x from {}", node [text "collect",
         node [text "let", list [], name "x"], list []]),
       ("let {} in fromage", node [text "let", list [], name "fromage"]),
       ("for where", node [text "apply", name "for", name "where"]),
       ("collection", name "collection"),
       ("freshly", name "freshly"),
       ("inside", name "inside"),
       ("namespaceSuffix", name "namespaceSuffix"),
       ("alpha", name "alpha"),
       ("let {} in x", node [text "let", list [], name "x"]),
       ("let { x = 3; } in x : required", node [text "let",
         list [node [text "annotated", list [], node [text "binding", text "x", node [text "number", text "3"]]]],
         node [text "guard", name "x", name "required"]]),
       ("let {} in f x", node [text "let", list [], node [text "apply", name "f", name "x"]]),
       ("let {} in x => y : required", node [text "let", list [], node [text "guard", node [text "associate", name "x", name "y"], name "required"]]),
       ("let {} in let {} in x", node [text "let", list [], node [text "let", list [], name "x"]]),
       ("f (let {} in x) y", node [text "apply", node [text "apply", name "f", node [text "let", list [], name "x"]], name "y"]),
       ("(let {} in x) : required", node [text "guard", node [text "let", list [], name "x"], name "required"]),
       ("letter inside", node [text "apply", name "letter", name "inside"]),
       ("?x => x", node [text "associate", node [text "parameter", text "x"], name "x"]),
       ("a => b => c", node [text "associate", name "a", node [text "associate", name "b", name "c"]]),
       ("a => b : c", node [text "guard", node [text "associate", name "a", name "b"], name "c"]),
       ("a : b : c", node [text "guard", node [text "guard", name "a", name "b"], name "c"]),
       ("a : (b : c)", node [text "guard", name "a", node [text "guard", name "b", name "c"]]),
       ("not f x", node [text "not", node [text "apply", name "f", name "x"]]),
       ("{}", node [text "cloud", list []]),
       ("()", node [text "array", list []]),
       ("[]", node [text "complete", list []]),
       ("(x,)", node [text "array", list [name "x"]]),
       ("{x; y;}", node [text "cloud", list [name "x", name "y"]]),
       ("[x, y]", node [text "complete", list [name "x", name "y"]]),
       ("...{}", node [text "precipitate", node [text "cloud", list []]]),
       ("-12", node [text "number", text "-12"]),
       ("\"a\\n\"", node [text "string", text "a\\n"]),
       ("\"\\u{1F331}\"", node [text "string", text "\\u{1f331}"]),
       ("  # comment\nfoo # trailing", name "foo")]
    mapM_ (\source -> it ("accepts core syntax: " ++ source) $ do
      (status, _, errors) <- parse "expression" source
      shouldBe (status, errors) (Exit.ExitSuccess, ""))
      ["module M { x = free; }", "import fresh Tools.Factory(Word)", "'(?x => x)",
       "'($(x) ~(?tree))", "(@debug.trace() (f x))", "f(...{3;6})",
       "let { namespace N { x = 3; } ...{}; @hint.inspect y = N.x; } in y",
       "let { M = module M {}; } in import M", "'(let {} in x)",
       "\"\\u{10ffff}\"", "\"\\u{000000}\"", "\"\\u{d7ff}\"", "\"\\u{e000}\""]
    mapM_ (\source -> it ("rejects malformed syntax: " ++ source) $ do
      (status, output, errors) <- parse "expression" source
      shouldBe status (Exit.ExitFailure 1)
      shouldBe output ""
      shouldBe errors "I/O computation produced no request or result\n")
      ["let {}", "let {} in", "let { x = 3 } in x", "let x = 3; in x", "let { 3; } in x",
       "?let", "?in", "N.in", "let { in = 3; } in x",
       "collect x from { ?x }", "collect x from { ?x; {}; {} }",
       "collect x from { ; }", "collect x {}", "collect from {}",
       "?from", "?collect", "N.from", "collect", "from",
       "?new", "?free", "?fresh", "?not", "?module", "?namespace", "?import", "?this",
       "? x", "... x", "(x", "{x,y}", "a =>", "this", "\"\\q\"", "\"\\u{}\"",
       "\"\\u{d800}\"", "\"\\u{00DFFF}\"", "\"\\u{110000}\"", "\"\\u{0000000}\"", "\"\n\""]
  describe "general evaluator machinery (no grammar-specific host operations)" $ do
    mapM_ (\(fixture, expected) -> it fixture $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", "test/next-evaluation/" ++ fixture ++ ".exfol"] ""
      shouldBe (status, errors) (Exit.ExitSuccess, "")
      shouldBe (Bootstrap.parseExpression "data" output) (Right expected))
      [("induction", list [S.Number 1, S.Number 2]),
       ("alternatives", S.Choice [S.Number 1, S.Number 2]),
       ("array-order", text "first")]
    it "matches ground relation keys independently of association order" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", "test/next-evaluation/relation-key-order.exfol"] ""
      shouldBe (status, output, errors) (Exit.ExitSuccess, "matched", "")
    it "bounds a nonproductive symbolic recursive call without reporting failure" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", "test/next-evaluation/stopped.exfol"] ""
      shouldBe (status, output) (Exit.ExitFailure 1, "")
      shouldBe errors "evaluation reduction budget exhausted; unresolved work was not executed\n"
  describe "Exfol-written program parser" $ do
    it "parses an empty program as a successful empty value" $ do
      (status, output, errors) <- parse "program" "# only a comment"
      shouldBe (status, output, errors) (Exit.ExitSuccess, "{}", "")
    it "parses every new frontend example" $ do
      files <- filter (List.isSuffixOf ".exfol") <$> Directory.listDirectory "examples/next"
      mapM_ (\file -> do
        source <- readFile ("examples/next/" ++ file)
        (status, output, errors) <- parse "program" source
        shouldBe (status, errors) (Exit.ExitSuccess, "")
        shouldSatisfy output (not . null)) files
    it "parses its own source with no host grammar implementation on the input path" $ do
      source <- readFile parserPath
      (status, output, errors) <- parse "program" source
      shouldBe (status, errors) (Exit.ExitSuccess, "")
      case Bootstrap.parseExpression "result-data" output of
        Left problem -> expectationFailure (show problem)
        Right tree -> shouldBe (Bootstrap.parseExpression "second-result" (S.renderExpression tree)) (Right tree)
    mapM_ (\source -> it ("rejects invalid declarations: " ++ source) $ do
      (status, output, errors) <- parse "program" source
      shouldBe (status, output) (Exit.ExitFailure 1, "")
      shouldBe errors "I/O computation produced no request or result\n")
      ["let = 3;", "in = 3;", "x = 3", "@check.empty", "namespace N { x = ; }", "@check.equal({3},) x = 3;"]

parserPath :: FilePath
parserPath = "examples/next/parser/expression.exfol"

parse :: String -> String -> IO (Exit.ExitCode, String, String)
parse mode source = Process.readProcessWithExitCode "exfol-next" ["run", parserPath] (mode ++ "\n" ++ source)

text :: String -> S.Expression
text = S.Text

name :: String -> S.Expression
name value = node [text "name", text value]

-- The host constructs expected data, not grammar decisions. The bootstrap
-- parser reads only the output representation; it never parses the runtime
-- input on behalf of the Exfol program.
node :: [S.Expression] -> S.Expression
node fields = S.Choice [S.Associate (S.Number index) value | (index,value) <- zip [0..] fields]

list :: [S.Expression] -> S.Expression
list = foldr (\headValue tailValue -> node [headValue, tailValue]) (S.Choice [])

-- Execute the complete pipeline; collect all outcomes so absence is observable
-- separately from a successful empty cloud. Expected syntax is only test data.
outputs :: String -> IO (Either String S.Expression)
outputs expression = do
  temporary <- Directory.getTemporaryDirectory
  Exception.bracket (IO.openTempFile temporary "exfol-desugaring.exfol")
    (\(path, _) -> Directory.removeFile path) $ \(path, handle) -> do
      IO.hPutStr handle ("subject = " ++ expression ++ "; main = IO.write(Data.source({subject}))(IO.done);")
      IO.hClose handle
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", path] ""
      shouldBe (status, errors) (Exit.ExitSuccess, "")
      pure (either (Left . show) Right (Bootstrap.parseExpression "result-data" output))

module Main (main) where

import qualified Exfol.Next.CodeActions as Actions
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Parser as Parser
import qualified Data.List as List
import qualified Data.Maybe as Maybe
import qualified Data.Functor.Identity as Identity
import qualified Data.UUID.Types as UUID
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ describe "source-location core reduction" $ do
  it "formats large replacements while preserving their observable value" $ do
    let cloud = "{" ++ List.intercalate ";" (map show [1..40 :: Int]) ++ "}"
        source = "value = (?x => x) " ++ cloud ++ ";"
        outputs = edits source "value"
    length outputs `shouldBe` 1
    mapM_ (\output -> do
      output `shouldSatisfy` elem '\n'
      Probe.probe "formatted-action" "" output `shouldBe` Probe.probe "original-action" "" cloud) outputs
  it "reduces a simple binder and literal association through the shared evaluator" $ do
    replacements "(?x => x)(7)" `shouldBe` ["(7)"]
    replacements "(1 => 2)(1)" `shouldBe` ["(2)"]
  it "loads preceding source declarations without referencing the target itself" $ do
    let source = "id = ?x => x; answer = id 7;"
    edits source "answer" `shouldBe` ["(7)"]
    edits "x = 7; y = x;" "y" `shouldBe` ["(7)"]
  it "preserves nested lexical bindings and shadowing" $ do
    edits "outer = 7; x = let { inner = outer; } in inner;" "inner" `shouldBe` ["(7)"]
    edits "outer = 7; x = let { outer = 9; inner = outer; } in inner;" "inner" `shouldBe` ["(9)"]
    edits "x = module m { id = ?x => x; inner = id 7; };" "inner" `shouldBe` ["(7)"]
  it "reduces under enclosing simple binders without freshening their parameters" $ do
    let source = "outer = ?x => (?y => y)(x);"
    edits source "(?y => y)(x)" `shouldBe` ["(x)"]
    let shadowed = "outer = ?x => (?x => (?y => y)(x));"
    edits shadowed "(?y => y)(x)" `shouldBe` ["(x)"]
  it "references the existing free variable and retains later correlations" $ do
    let source = "x = free; y = (?z => z)(x); same = (x => 7)(y);"
        outputs = edits source "y"
    outputs `shouldBe` ["(x)"]
    mapM_ (\output -> Probe.probe "changed" (replaceOnce "(?z => z)(x)" output source) "same"
      `shouldBe` Probe.probe "original" source "same") outputs
  it "uses a delayed reader to preserve a captured identity behind lexical shadowing" $ do
    let source = "x = free; f = ?z => x; holder = let { x = 7; result = f 1; } in result;"
        outputs = edits source "result"
    outputs `shouldBe` ["((f {}))"]
    mapM_ (\output -> do
      let changed = replaceOnce "f 1" output source
          refinement = "selected = (?v => v => {}) x 3;"
          refutation = "refuted = (?v => v => {}) x 5;"
      mapM_ (\program -> do
        Probe.probeSnapshot "selected" (program ++ refinement) "holder"
          `shouldBe` Probe.Success [Probe.Reusable "3"]
        Probe.probe "refuted" (program ++ refinement ++ refutation) "holder"
          `shouldBe` Probe.NoOutputs) [source, changed]) outputs
  it "retains all alternative correlations in one reconstructed expression" $ do
    let source = "x = free; y = ...{x; (?z => z)(x)};"
    mapM_ (\output -> Probe.probe "changed" (replaceOnce "...{x; (?z => z)(x)}" output source) "(x => 7)(y)"
      `shouldBe` Probe.probe "original" source "(x => 7)(y)") (edits source "y")
    edits source "y" `shouldSatisfy` (not . null)
  it "preserves introductions shared with surrounding fields" $ do
    let source = "main = let {} in (((?y => y) ?x), x);"
        query = "((?y => y) ?x)"
        report = Actions.codeActionsAt Probe.defaultOptions "test" source query
          (offsetOf query source) (offsetOf query source + length query)
    editValues report `shouldBe` []
    map Actions.status (Actions.actions report) `shouldBe` ["stopped"]
    edits "main = let {} in (?x, ((?y => y) x));" "((?y => y) x)" `shouldBe` ["(x)"]
  it "does not reconstruct a symbol through a multivalued alias" $ do
    let source = "symbol = new; tag = symbol; tag = 0; main = symbol;"
        query = "symbol"
        start = last [index | (index,suffix) <- zip [0..] (List.tails source), query `List.isPrefixOf` suffix]
        report = Identity.runIdentity (Actions.codeActionsAtWith (pure (Right UUID.nil)) Probe.defaultOptions
          "test" source query start (start + length query))
    editValues report `shouldBe` []
    map Actions.status (Actions.actions report) `shouldBe` ["unchanged"]
  it "never uses a known leaf of a pending binding as an extraction alias" $ do
    let source = "symbol = new; tag = ...{symbol; free 0}; main = symbol;"
        query = "symbol"
        start = last [index | (index,suffix) <- zip [0..] (List.tails source), query `List.isPrefixOf` suffix]
        report = Identity.runIdentity (Actions.codeActionsAtWith (pure (Right UUID.nil)) Probe.defaultOptions
          "test" source query start (start + length query))
    editValues report `shouldBe` []
    map Actions.status (Actions.actions report) `shouldBe` ["unchanged"]
    let logicalSource = "x = free; tag = ...{x; free 0}; main = x;"
        logicalStart = length logicalSource - 2
        logicalReport = Actions.codeActionsAt Probe.defaultOptions "test" logicalSource "x" logicalStart (logicalStart + 1)
    editValues logicalReport `shouldBe` []
    map Actions.status (Actions.actions logicalReport) `shouldBe` ["unchanged"]
  it "distinguishes a failed argument from an unused argument" $
    replacements "(?x => 5)(...{})" `shouldBe` ["(...({}))"]
  it "keeps quotations opaque and reports valid core no-ops explicitly" $ do
    mapM_ (\query -> do
      let report = at Probe.defaultOptions query
      editValues report `shouldBe` []
      map Actions.status (Actions.actions report) `shouldBe` ["unchanged"])
      ["7", "free", "new", "'((?x => x)(7))"]
    Actions.reason (at Probe.defaultOptions "7") `shouldBe` Just "No further core reduction."
  it "does not execute a specialist interpreter during core reduction" $ do
    let report = at Probe.defaultOptions "Text.characters \"ab\""
    editValues report `shouldBe` []
    map Actions.status (Actions.actions report) `shouldBe` ["stopped"]
    Actions.reason report `shouldSatisfy` maybe False (List.isInfixOf "opaque")
  it "reports a budget stop without claiming normality or replacing a partial preview" $ do
    let report = at (Probe.defaultOptions { Probe.reductionLimit = 0 }) "(?x => x)(7)"
    editValues report `shouldBe` []
    map Actions.status (Actions.actions report) `shouldBe` ["stopped"]
    Actions.reason report `shouldSatisfy` maybe False (List.isInfixOf "budget")
  it "retains core outcomes for syntax positions and rejects stale selections" $ do
    let query = "(1 => 2)(1)"
        check source start end = Actions.actions
          (Actions.codeActionsAt Probe.defaultOptions "test" source query start end)
    map Actions.status (check ("result = '(" ++ query ++ ");") 11 (11 + length query)) `shouldBe` ["stopped"]
    map Actions.status (check ("result = (" ++ query ++ " => 3);") 10 (10 + length query)) `shouldBe` ["stopped"]
    check ("result = " ++ query ++ ";") 10 (10 + length query) `shouldBe` []
  it "validates source syntax before returning a result" $
    Actions.actions (Actions.codeActionsAt Probe.defaultOptions "test" "x = ; y = 7;" "7" 10 11) `shouldBe` []
  it "targets full binding expressions from names, cursors and declarations" $ do
    let source = "result = (?x => x)(7);"
        rhs = Parser.SourceRange 9 21
        check query start end = Actions.actions (Actions.codeActionsAt Probe.defaultOptions "test" source query start end)
    mapM_ (\(query,start,end) -> check query start end `shouldBe` [Actions.Action (Just "(7)") "complete" (Just rhs)])
      [("result",0,6),("",3,3),(source,0,length source)]
  it "reapplying replacements preserves complete observable result shape" $
    mapM_ (\query -> mapM_ (\output ->
      Probe.probe "replacement" "" output `shouldBe` Probe.probe "original" "" query)
      (replacements query))
      ["(?x => x)(7)", "...{3; 5}", "1 => 2", "{1 => 2}", "...{}", "(?x => 5)(...{})"]
  it "offers binding-name and cursor actions with Unicode process offsets" $ do
    source <- readFile fixture
    let start = offsetOf "value =" source
        rhsStart = offsetOf "(?x => x)(7)" source
    mapM_ (\(query,end) -> do
      (exitCode, output, errors) <- cli ["code-actions", "--selection-start", show start, "--selection-end", show end, fixture, query]
      exitCode `shouldBe` Exit.ExitSuccess
      errors `shouldBe` ""
      output `shouldSatisfy` List.isInfixOf "\"replacement\":\"(7)\""
      output `shouldSatisfy` List.isInfixOf ("\"targetStart\":" ++ show rhsStart)
      output `shouldSatisfy` List.isInfixOf ("\"targetEnd\":" ++ show (rhsStart + length "(?x => x)(7)")))
      [("value", start + 5), ("", start)]
  it "returns non-edit core rows as nullable JSON replacements" $ do
    let output = Actions.renderJSON (at Probe.defaultOptions "7")
    output `shouldSatisfy` List.isInfixOf "\"status\":\"unchanged\""
    output `shouldSatisfy` List.isInfixOf "\"replacement\":null"
  it "retains authoritative process expression ranges and invalid-source diagnostics" $ do
    source <- readFile fixture
    let start = offsetOf "(?x => x)(7)" source
    (exitCode, output, errors) <- cli ["expression-range", fixture, show start, show start]
    exitCode `shouldBe` Exit.ExitSuccess
    errors `shouldBe` ""
    output `shouldSatisfy` List.isInfixOf "\"protocol\":\"exfol.expression-range\",\"version\":1"
    output `shouldSatisfy` List.isInfixOf ("\"start\":" ++ show start)
    (_, invalid, _) <- cli ["expression-range", "test/next-code-actions/invalid.exfol", "0", "0"]
    invalid `shouldSatisfy` List.isInfixOf "invalid.exfol"

fixture :: FilePath
fixture = "test/next-code-actions/selection.exfol"

cli :: [String] -> IO (Exit.ExitCode, String, String)
cli arguments = Process.readProcessWithExitCode "exfol-next" arguments ""

offsetOf :: String -> String -> Int
offsetOf needle source = case [index | (index,suffix) <- zip [0..] (List.tails source), needle `List.isPrefixOf` suffix] of
  index:_ -> index
  [] -> error ("missing fixture expression: " ++ needle)

replaceOnce :: String -> String -> String -> String
replaceOnce original changed source = let start = offsetOf original source
  in take start source ++ changed ++ drop (start + length original) source

editValues :: Actions.Report -> [String]
editValues = Maybe.mapMaybe Actions.replacement . Actions.actions

selected :: String -> String -> Actions.Report
selected source needle = let start = offsetOf needle source
  in Actions.codeActionsAt Probe.defaultOptions "test" source needle start (start + length needle)

edits :: String -> String -> [String]
edits source needle = editValues (selected source needle)

replacements :: String -> [String]
replacements = editValues . at Probe.defaultOptions

at :: Probe.Options -> String -> Actions.Report
at options query = Actions.codeActionsAt options "test" ("result = " ++ query ++ ";") query 9 (9 + length query)

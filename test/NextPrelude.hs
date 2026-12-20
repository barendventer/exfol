{-# LANGUAGE GADTs #-}

-- | Required library acceptance tests. The import cases exercise the actual
-- module boundary. Direct cases unwrap parsed library declarations only, so a
-- missing loader cannot hide independent higher-order solver/reconstruction gaps.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Data.List as List
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as S
import qualified System.Directory as Directory
import qualified System.Exit as Exit
import qualified System.IO as IO
import qualified System.Process as Process
import Test.Hspec (Spec, hspec, describe, it, shouldBe)

main :: IO ()
main = hspec $ do
  describe "explicit Prelude imports" $
    mapM_ (check False) cases
  describe "actual Exfol Prelude definitions in isolated scope" $
    mapM_ (check True) cases
  finiteReferenceCases
  symbolicPreimageBoundaries
  islandFiniteDomainCases
  churchListCases
  converseLiteralCases
  computedLiteralCases
  comprehensionGroupingCases
  literalConstructionCases
  describe "scope-preserving construction normalization" $ do
    it "beta-reduces an immediate association call in an enclosing input" $ do
      let query = "(((?q1 => ((q1 ?q2) => q2)) ?q0) => q0)"
          report = Probe.probe "beta-under-input" "" query
      saved <- case report of
        Probe.Success [Probe.Reusable source] -> pure source
        other -> fail ("expected a reusable relation, got " ++ show other)
      parsed <- either (fail . show) pure (Parser.parseExpression "beta-reconstruction" saved)
      -- The targeted redex must be reduced during construction, preserving the
      -- outer parameter captured by the nested association. Literal equality
      -- must not execute the application to make this check pass.
      case parsed of
        S.Associate (S.Apply (S.Associate (S.Introduce _) _) _) _ ->
          fail ("immediate association application remains unreduced: " ++ saved)
        _ -> pure ()
      Probe.probe "beta-reconstructed" "" saved `shouldBe` report
    it "refutes a computed input whose unused argument has no results" $ do
      let source = "f=(?outer, ((?ignored=>9) (...{})))=>outer;"
      Probe.probe "beta-input-absence" source "f (7,9)" `shouldBe` Probe.NoOutputs

-- These contractions have one inert argument value and no hidden effects or
-- local binders in the replacement. Compare the constructed relation with an
-- independently written normal form, then exercise matching and reconstruction.
literalConstructionCases :: Spec
literalConstructionCases = describe "literal-only construction beta reduction" $ do
  mapM_ (\(label, argument, body, normal) -> it label $ do
    let query = "((?outer, ((?x => " ++ body ++ ") (" ++ argument ++ "))) => outer)"
        expected = "((?outer, " ++ normal ++ ") => outer)"
        get expression = case Probe.probe "literal-beta-source" "" expression of
          Probe.Success [Probe.Reusable source] -> pure source
          other -> fail ("expected reusable relation for " ++ expression ++ "; got " ++ show other)
    saved <- get query
    reference <- get expected
    saved `shouldBe` reference
    again <- get saved
    again `shouldBe` saved
    Probe.probe "literal-beta-application" ("f=" ++ query ++ ";")
      ("f (7, " ++ normal ++ ")") `shouldBe` Probe.Success [Probe.Reusable "7"]
    Probe.probe "literal-beta-restored" ("f=" ++ saved ++ ";")
      ("f (7, " ++ normal ++ ")") `shouldBe` Probe.Success [Probe.Reusable "7"])
    [ ("reduces a literal identity application in the input", "5", "x", "5")
    , ("duplicates one ground number without retaining the application", "5", "(x,x)", "(5,5)")
    , ("keeps a singleton association distinct from a cloud of associations", "3=>5", "(x,x)", "((3=>5),(3=>5))")
    , ("retains text inside literal row keys and outputs", "\"tag\"", "{x=>x}", "{\"tag\"=>\"tag\"}")
    , ("duplicates a cloud as a value rather than precipitating its members", "{3;5}", "(x,x)", "({3;5},{3;5})")
    , ("retains the successful empty cloud argument", "{}", "(x,x)", "({},{})")
    , ("discharges an unused argument known to be an existing empty cloud", "{}", "9", "9")
    ]
  it "does not discard a failing unused argument" $ do
    let source = "f=?outer=>((?ignored=>9) (...{}));"
    Probe.probe "literal-beta-absence" source "f 7" `shouldBe` Probe.NoOutputs
  it "keeps an outer binder distinct from the same-spelled inner parameter" $ do
    let query = "((?x, ((?x => (x,x)) 5)) => x)"
        expected = "((?outer, (5,5)) => outer)"
    Probe.probe "literal-beta-shadow" "" query
      `shouldBe` Probe.probe "literal-beta-shadow-reference" "" expected
    Probe.probe "literal-beta-shadow-application" ("f=" ++ query ++ ";")
      "f (7,(5,5))" `shouldBe` Probe.Success [Probe.Reusable "7"]

-- Required library use beyond the currently solved inline nested collection.
-- Keep this a real acceptance assertion while computed-key matching is incomplete.
comprehensionGroupingCases :: Spec
comprehensionGroupingCases = describe "comprehension library grouping" $
  it "groups all members using a computed key in an ordinary reusable relation" $ do
    source <- readFile "test/next-prelude/comprehension-grouping.exfol"
    let expected = Probe.probe "expected-groups" ""
          "{\"engineering\" => {\"Alice\";\"Bob\"}; \"sales\" => {\"Carol\"}}"
    Probe.probe "grouping" source
      "groupBy departmentOf {\"Alice\";\"Bob\";\"Carol\"}" `shouldBe` expected

-- Computed finite tables must be compared at the same representation boundary
-- as explicit tables, including values captured by returned associations.
computedLiteralCases :: Spec
computedLiteralCases = describe "computed relation literal comparison" $ do
  let source = "converse=?f=>f(?x)=>x;eq=?x=>x=>x;"
      cases' =
        [("finite converse", "converse({5=>3;6=>4})", "{3=>5;4=>6}"),
         ("singleton converse", "converse({5=>3})", "{3=>5}"),
         ("captured scalar", "(?v=>converse({5=>v}))(3)", "{3=>5}"),
         ("captured callable", "(?v=>converse({5=>v}))(?a=>a)", "{(?b=>b)=>5}"),
         ("captured outer parameter", "(?v=>?a=>v)(3)", "?b=>3")]
  mapM_ (\(label,computed,explicit) -> it label $ do
    let get query = case Probe.probe label source query of
          Probe.Success [Probe.Reusable saved] -> pure saved
          other -> fail ("expected reusable result for " ++ query ++ ": " ++ show other)
    expected <- get explicit
    saved <- get computed
    get ("eq (" ++ computed ++ ") (" ++ explicit ++ ")") `shouldReturnSource` expected
    get ("eq (" ++ computed ++ ") (" ++ saved ++ ")") `shouldReturnSource` expected
    Probe.probe label (source ++ "computed=" ++ computed ++ ";")
      ("eq computed (" ++ explicit ++ ")") `shouldBe` Probe.Success [Probe.Reusable expected]
    get saved `shouldReturnSource` saved) cases'
  mapM_ (\(label,argument,allowed,excluded) -> it label $ do
    let query = "(?v=>{0=>(?ignored=>v);1=>(?ignored=>v)})(" ++ argument ++ ")"
        get program expression = case Probe.probe "computed-shared-capture" program expression of
          Probe.Success [Probe.Reusable saved] -> pure saved
          Probe.Constrained [Probe.Reusable saved] -> pure saved
          other -> fail ("expected reusable shared capture, got " ++ show other)
    saved <- get "" query
    again <- get "" saved
    again `shouldBe` saved
    let restored = "r=" ++ saved ++ ";x=r(0)(0);same=?a=>a=>a;required=same x " ++ allowed ++ ";"
    Probe.probeSnapshot "computed-shared-capture" restored "r(1)(0)"
      `shouldBe` Probe.Success [Probe.Reusable allowed]
    Probe.probe "computed-shared-capture" restored ("same (r(1)(0)) " ++ excluded)
      `shouldBe` Probe.NoOutputs
    Probe.probe "computed-capture-exclusion" ("r=" ++ saved ++ ";same=?a=>a=>a;")
      ("same (r(1)(0)) " ++ excluded) `shouldBe`
        (if argument == "?shared" then Probe.Success [Probe.Reusable excluded] else Probe.NoOutputs))
    [("preserves a shared hidden capture across reconstruction and later calls", "?shared", "3", "5"),
     ("preserves restrictions on a shared hidden capture", "?shared:not ({3=>{}})(shared)", "5", "3")]
  it "materializes completed alternatives alongside stopped work" $ do
    let query = "eq ((?ignored=>...{converse({5=>3;6=>4});free(1)})(0)) {3=>5;4=>6}"
        partial expression = case Probe.probe "computed-mixed" source expression of
          Probe.Partial outputs (Probe.Reusable saved) _ -> do
            outputs `shouldBe` [Probe.Reusable "{(3 => 5); (4 => 6)}"]
            pure saved
          other -> fail ("expected matched table and stopped sibling, got " ++ show other)
    saved <- partial query
    again <- partial saved
    again `shouldBe` saved
  it "does not equate a computed table with different contents" $
    Probe.probe "computed-mismatch" source
      "eq (converse({5=>3;6=>4})) {3=>5;4=>7}" `shouldBe` Probe.NoOutputs
  where
    shouldReturnSource action expected = action >>= (`shouldBe` expected)

-- Closed callable values compare as represented data. Their local formals do
-- not make the surrounding literal comparison an unresolved inverse problem.
converseLiteralCases :: Spec
converseLiteralCases = describe "converse self-application and literal matching" $ do
  let source = "converse=?f=>f(?x)=>x;"
      equality left right = "(?x=>x=>x) (" ++ left ++ ") (" ++ right ++ ")"
      reusable query = case Probe.probe "converse-literal" source query of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("expected a constructed relation for " ++ query ++ ", got " ++ show other)
  it "constructs both values but rejects their different literal representations" $ do
    _ <- reusable "converse"
    _ <- reusable "converse converse"
    Probe.probe "converse-literal-mismatch" source
      (equality "converse converse" "converse") `shouldBe` Probe.NoOutputs
  it "accepts alpha-renamed versions of the same converse definition" $ do
    expected <- reusable "converse"
    Probe.probe "converse-alpha" source
      (equality "converse" "(?relation=>relation(?argument)=>argument)")
      `shouldBe` Probe.Success [Probe.Reusable expected]
  it "preserves the literal distinction after independent source reconstruction" $ do
    first <- reusable "converse"
    second <- reusable "converse converse"
    let restored = "first=" ++ first ++ ";second=" ++ second ++ ";"
    Probe.probe "converse-restored-mismatch" restored
      (equality "second" "first") `shouldBe` Probe.NoOutputs
  it "matches the independently reconstructed self-application against itself" $ do
    second <- reusable "converse converse"
    let restored = "second=" ++ second ++ ";"
    Probe.probe "converse-restored-self" restored (equality "second" "second")
      `shouldBe` Probe.Success [Probe.Reusable second]

-- These are ordinary higher-order associations, not a host list primitive.
-- Exact scalar results require the whole Church representation to disappear.
churchListCases :: Spec
churchListCases = describe "Church-encoded list reduction" $ do
  let fixture = "test/next-prelude/church-lists.exfol"
  mapM_ (\(query, expected) -> it ("fully reduces " ++ query) $ do
    source <- readFile fixture
    Probe.probe "church-list" source query `shouldBe`
      Probe.Success [Probe.Reusable expected])
    [("all trueFalseTrue", "\"false\""),
     ("all allTrue", "\"true\""),
     ("all empty", "\"true\""),
     ("all (cons \"false\" empty)", "\"false\""),
     ("all (cons \"true\" empty)", "\"true\"")]
  it "executes the source fixture and prints only the reduced scalar" $ do
    program <- parseFile fixture
    output <- execute program
    output `shouldBe` "\"false\""
  it "reconstructs the higher-order list and preserves its fold" $ do
    source <- readFile fixture
    saved <- case Probe.probe "church-list-inspection" source "trueFalseTrue" of
      Probe.Success [Probe.Reusable expression] -> pure expression
      other -> fail ("expected reusable Church list, got " ++ show other)
    let restored = "restored=" ++ saved ++ ";"
    Probe.probe "church-list-restored" (source ++ restored) "all restored"
      `shouldBe` Probe.Success [Probe.Reusable "\"false\""]
    Probe.probe "church-list-canonical" restored "restored"
      `shouldBe` Probe.Success [Probe.Reusable saved]

-- The eight subsets include the empty cloud. Expected outputs are reference
-- data, never a host implementation of membership or domain discovery.
islandFiniteDomainCases :: Spec
islandFiniteDomainCases = describe "island finite-domain inference and materialization" $ do
  let examples =
        [("{}", "{}"),
         ("{\"wolf\"}", "{\"wolf\"}"),
         ("{\"goat\"}", "{\"goat\"}"),
         ("{\"cabbage\"}", "{\"cabbage\"}"),
         ("{\"wolf\";\"goat\"}", "{\"wolf\"}"),
         ("{\"wolf\";\"cabbage\"}", "{\"wolf\";\"cabbage\"}"),
         ("{\"goat\";\"cabbage\"}", "{\"goat\"}"),
         ("{\"wolf\";\"goat\";\"cabbage\"}", "{\"wolf\"}")]
      fixture = "test/next-prelude/island-outcomes.exfol"
      outsideInputs = ["{\"fox\"}", "{\"wolf\";\"fox\"}", "{{}}"]
      expectValue source target input expected = do
        case Probe.probe "island-outcomes" source (target ++ "(" ++ input ++ ")") of
          Probe.Success [Probe.Reusable actual] -> do
            actualTree <- either (fail . show) pure (Parser.parseExpression "actual-island" actual)
            expectedTree <- either (fail . show) pure (Parser.parseExpression "expected-island" expected)
            canonical actualTree `shouldBe` canonical expectedTree
          other -> fail ("expected one cloud value for " ++ input ++ ", got " ++ show other)
  mapM_ (\(input, expected) -> it ("computes outcomes for " ++ input) $ do
    source <- readFile fixture
    expectValue source "outcomes" input expected) examples
  mapM_ (\input -> it ("rejects an outside-domain cloud " ++ input) $ do
    source <- readFile fixture
    Probe.probe "island-outside-domain" source ("outcomes(" ++ input ++ ")")
      `shouldBe` Probe.NoOutputs)
    outsideInputs
  it "infers the exhaustive domain and materializes all eight associations" $ do
    source <- readFile fixture
    program <- either (fail . show) pure (Parser.parseProgram fixture source)
    let expected = "{" ++ List.intercalate ";"
          ["(" ++ input ++ "=>" ++ output ++ ")" | (input, output) <- examples] ++ "}"
    expectedTree <- either (fail . show) pure (Parser.parseExpression "expected-island-table" expected)
    -- Process-boundary integration: the Exfol fixture itself constructs and
    -- prints the inspected relation. No test-side specialization is performed.
    output <- execute (appendProgram program (S.Program [S.Bind "main"
      (S.Apply (S.Apply (S.Name ["IO", "write"])
        (S.Apply (S.Name ["Data", "source"]) (S.Name ["outcomes"]))) (S.Name ["IO", "done"]))]))
    actual <- either (fail . show) pure (Parser.parseExpression "actual-island-table" output)
    canonical actual `shouldBe` canonical expectedTree
  it "preserves every input and exclusion after inspection and stable reconstruction" $ do
    source <- readFile fixture
    saved <- case Probe.probe "island-inspection" source "outcomes" of
      Probe.Success [Probe.Reusable expression] -> pure expression
      other -> fail ("expected reusable outcomes relation, got " ++ show other)
    let restored = "restored=" ++ saved ++ ";"
    mapM_ (\(input, expected) -> expectValue restored "restored" input expected) examples
    mapM_ (\input -> Probe.probe "island-restored-exclusion" restored ("restored(" ++ input ++ ")")
      `shouldBe` Probe.NoOutputs) outsideInputs
    Probe.probe "island-second-reconstruction" restored "restored"
      `shouldBe` Probe.Success [Probe.Reusable saved]

cases :: [(String, String)]
cases =
  [("identity", "{7}"),
   ("then-order", "{9}"),
   ("then-multivalue", "{30;40}"),
   ("then-dead-path", "{}"),
   ("else-left-domain", "{3;4}"),
   ("else-fallback", "{9}"),
   ("else-neither", "{}"),
   ("else-empty-value", "{{}}"),
   ("converse-multivalue", "{1;2}"),
   ("converse-empty", "{}"),
   ("converse-involution", "{9}"),
   ("then-reconstruction", "{9}"),
   ("else-reconstruction", "{3;4}"),
   ("converse-reconstruction", "{3}"),
   ("then-materialization", "{{1=>9; 1=>10}}"),
   ("then-empty-materialization", "{{}}"),
   ("else-materialization", "{{1=>3; 1=>4; 2=>9}}"),
   ("else-empty-output-materialization", "{{1=>{}; 2=>9}}"),
   ("converse-materialization", "{{3=>1; 3=>2; 4=>2}}"),
   ("then-relation-key-materialization", "{{{1=>2}=>{5=>6}}}"),
   ("atomic-application-alternative", "{9}"),
   ("then-identity-narrowing", "{{3=>9}}"),
   ("then-symbolic-identity", "{7}"),
   ("cloud-output-unrestricted", "{{}}"),
   ("then-cloud-output", "{{3=>{}}}"),
   ("else-atomic-left", "{9}"),
   ("converse-atomic", "{{}}"),
   ("then-structural-preimage", "{{3=>9}}"),
   ("then-crossed-preimage", "{{}}"),
   ("then-multiple-preimages", "{{3=>9;4=>10}}"),
   ("then-captured-preimage", "{{3=>9}}"),
   ("then-relation-preimage", "{{{1=>2}=>9}}"),
   ("then-cloud-preimage", "{{3=>9}}") ]

check :: Bool -> (String, String) -> Spec
check direct (fixture, expected) = it fixture $ do
  library <- parseFile "library/next/relations.exfol"
  program <- parseFile ("test/next-prelude/" ++ fixture ++ ".exfol")
  let source = if direct then directProgram library program else appendProgram library program
  output <- execute source
  actual <- either (fail . show) pure (Parser.parseExpression "actual-output" output)
  desired <- either (fail . show) pure (Parser.parseExpression "expected-output" expected)
  stable <- execute (S.Program [S.Bind "main" (S.Apply (S.Apply (S.Name ["IO","write"])
    (S.Apply (S.Name ["Data","source"]) actual)) (S.Name ["IO","done"]))])
  stable `shouldBe` output
  let reconstructedQuery = case fixture of
        "then-reconstruction" -> S.Choice [S.Apply (S.Select actual) (S.Number 3)]
        "else-reconstruction" -> S.Choice [S.Apply (S.Select actual) (S.Number 1), S.Apply (S.Select actual) (S.Number 2)]
        "converse-reconstruction" -> S.Choice [S.Apply (S.Select actual) (S.Number 9)]
        _ -> actual
  -- Function reconstruction is observed by lookup, never by requiring that a
  -- valid symbolic closure have exactly an eager finite table representation.
  again <- execute (S.Program [S.Bind "main" (S.Apply (S.Apply (S.Name ["IO","write"])
    (S.Apply (S.Name ["Data","source"]) reconstructedQuery)) (S.Name ["IO","done"]))])
  fmap canonical (Parser.parseExpression "reconstructed-output" again) `shouldBe` Right (canonical desired)
  if List.isSuffixOf "-reconstruction" fixture then pure () else canonical actual `shouldBe` canonical desired

parseFile :: FilePath -> IO S.Program
parseFile path = do
  source <- readFile path
  either (fail . show) pure (Parser.parseProgram path source)

appendProgram :: S.Program -> S.Program -> S.Program
appendProgram (S.Program library) (S.Program application) = S.Program (library ++ application)

-- This is test source linking, not an import implementation: the import cases
-- above retain modules verbatim. Every algorithm comes from the same parsed file.
directProgram :: S.Program -> S.Program -> S.Program
directProgram (S.Program [S.Namespace "Standard" [S.Bind "Prelude" (S.Module _ definitions)]])
  (S.Program [S.Bind "Case" (S.Module _ declarations), S.Bind "main" _]) =
    S.Program (definitions ++ [S.Bind name (unqualify value) | S.Bind name value <- declarations, name /= "P"] ++
      [S.Bind "main" (S.Apply (S.Apply (S.Name ["IO","write"])
        (S.Apply (S.Name ["Data","source"]) (S.Choice [S.Name ["subject"]]))) (S.Name ["IO","done"]))])
directProgram _ _ = error "unexpected library or fixture shape; acceptance fixture linker must be reviewed"

unqualify :: S.Expression -> S.Expression
unqualify expression = case expression of
  S.Name ["P", member] -> S.Name [member]
  S.Choice members -> S.Choice (map unqualify members)
  S.Array members -> S.Array (map unqualify members)
  S.Complete members -> S.Complete (map unqualify members)
  S.Apply function argument -> S.Apply (unqualify function) (unqualify argument)
  S.Associate input output -> S.Associate (unqualify input) (unqualify output)
  S.Guard value condition -> S.Guard (unqualify value) (unqualify condition)
  S.Not value -> S.Not (unqualify value)
  S.Select value -> S.Select (unqualify value)
  _ -> expression

canonical :: S.Expression -> String
canonical expression = case expression of
  S.Choice members -> "{" ++ List.intercalate ";" (List.nub (List.sort (map canonical members))) ++ "}"
  S.Associate input output -> "(" ++ canonical input ++ "=>" ++ canonical output ++ ")"
  _ -> S.renderExpression expression

execute :: S.Program -> IO String
execute program = do
  temporary <- Directory.getTemporaryDirectory
  Exception.bracket (IO.openTempFile temporary "exfol-prelude.exfol")
    (\(path, _) -> Directory.removeFile path) $ \(path, handle) -> do
      IO.hPutStr handle (S.renderProgram program)
      IO.hClose handle
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next" ["run", path] ""
      (status, errors) `shouldBe` (Exit.ExitSuccess, "")
      pure output

-- Exhaustive finite references test construction, not only subsequent lookup.
-- Expected rows are set operations over test data; the evaluated algorithms are
-- the actual imported Exfol library definitions.
finiteReferenceCases :: Spec
finiteReferenceCases = describe "finite Prelude materialization against reference tables" $ do
  let tables = List.subsequences [(0,0), (0,1), (1,0), (1,1)]
  mapM_ (\(left, right) -> do
    it ("then " ++ show left ++ " / " ++ show right) $
      compareTable "then" left right (List.nub [(a,c) | (a,b) <- left, (b',c) <- right, b == b'])
    it ("else " ++ show left ++ " / " ++ show right) $
      compareTable "else" left right (List.nub (left ++ [(a,b) | (a,b) <- right, a `notElem` map fst left])))
    [(left, right) | left <- tables, right <- tables]
  mapM_ (\table -> it ("converse " ++ show table) $
    compareTable "converse" table [] [(b,a) | (a,b) <- table]) tables
  where
    compareTable operation left right expected = do
      library <- readFile "library/next/relations.exfol"
      let table rows = S.Choice [S.Associate (S.Number a) (S.Number b) | (a,b) <- rows]
          argument = if operation == "converse" then table left else S.Array [table left, table right]
          source = library ++ "\nCase = module C { P = import Standard.Prelude; result = P." ++ operation ++
            "(" ++ S.renderExpression argument ++ "); };"
      case Probe.probe "finite-reference" source "Case.result" of
        Probe.Success [Probe.Reusable result] -> do
          actual <- either (fail . show) pure (Parser.parseExpression "finite-result" result)
          canonical actual `shouldBe` canonical (table expected)
          case Probe.probe "finite-roundtrip" ("restored = " ++ result ++ ";") "restored" of
            Probe.Success [Probe.Reusable again] -> again `shouldBe` result
            other -> fail ("round-trip failed: " ++ show other)
        other -> fail ("materialization failed: " ++ show other)

-- These inverse images are infinite. Finite-domain discovery must decline the
-- entire bound instead of retaining a convenient finite witness or dropping an
-- unsupported alternative. Test behavior before and after source reconstruction.
symbolicPreimageBoundaries :: Spec
symbolicPreimageBoundaries = describe "symbolic preimages preserve unbounded remainders" $
  mapM_ (\(title, upstream, downstream, queries) -> it title $ do
    library <- readFile "library/next/relations.exfol"
    let source = library ++ "Case=module C{P=import Standard.Prelude;f=" ++ upstream ++
          ";subject=P.then(f," ++ downstream ++ ");};"
        observe program target argument = Probe.probe "unbounded-preimage" program
          (target ++ "(" ++ argument ++ ")")
    mapM_ (\argument -> observe source "Case.subject" argument `shouldBe`
      Probe.Success [Probe.Reusable "9"]) queries
    first <- case Probe.probe "unbounded-preimage" source "Case.subject" of
      Probe.Success [Probe.Reusable expression] -> pure expression
      other -> fail ("expected reusable unrestricted relation, got " ++ show other)
    let restored = "f=" ++ first ++ ";"
    mapM_ (\argument -> observe restored "f" argument `shouldBe`
      Probe.Success [Probe.Reusable "9"]) queries
    Probe.probe "unbounded-preimage-restored" restored "f" `shouldBe`
      Probe.Success [Probe.Reusable first])
    [("failed nested cloud members do not erase valid preimages", "?x=>{x;(5:...{})}", "{{3}=>9}", ["3"]),
     ("failed tuple fields do not erase valid sparse preimages", "?x=>(x,(5:...{}))", "{{0=>3}=>9}", ["3"]),
     ("projection retains its unrestricted second input", "(?x,?y)=>x", "{3=>9}", ["(3,0)", "(3,999)"]),
     ("constant output does not choose one input", "?x=>3", "{3=>9}", ["0", "999"]),
     ("a finite inverse branch does not truncate an infinite sibling",
       "{(?x=>x); (?x=>3)}", "{3=>9}", ["3", "999"])]

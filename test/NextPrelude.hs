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
  describe "scope-preserving construction normalization" $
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

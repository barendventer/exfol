module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.Probe as Probe
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "pure expression probes" $ do
    it "formats large reusable outputs and preserves their second round trip" $ do
      let input = "{" ++ concat [show n ++ " => " ++ show (n + 1) ++ ";" | n <- [1..20 :: Int]] ++ "}"
      output <- reusable (Probe.probe "format" "" input)
      output `shouldSatisfy` elem '\n'
      restored <- reusable (Probe.probe "format-again" "" output)
      restored `shouldBe` output
    it "evaluates sequential bindings without main" $
      Probe.probe "test" "x = 3; y = x;" "y" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "distinguishes a returned empty cloud from absence" $ do
      Probe.probe "test" "" "{}" `shouldBe` Probe.Success [Probe.Reusable "{}"]
      Probe.probe "test" "" "...{}" `shouldBe` Probe.NoOutputs
    it "retains alternatives as separate outputs" $
      Probe.probe "test" "" "...{3;5;3}" `shouldBe` Probe.Success [Probe.Reusable "3", Probe.Reusable "5"]
    it "refuses unknown work rather than reporting absence" $
      Probe.probe "test" "" "unknown" `shouldSatisfy` refused
    it "reconstructs identity with stable reusable source" $ do
      source <- reusable (Probe.probe "test" "" "?x => x")
      Probe.probe "reconstructed" ("identity = " ++ source ++ ";") "identity(7)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      again <- reusable (Probe.probe "reconstructed" ("identity = " ++ source ++ ";") "identity")
      again `shouldBe` source
    it "returns effect request data without executing a handler" $
      Probe.probe "test" "" "IO.readLine" `shouldSatisfy` unavailable
    it "reports source and expression parse errors independently" $ do
      Probe.probe "test" "x = ;" "{}" `shouldSatisfy` sourceError
      Probe.probe "test" "" "(" `shouldSatisfy` queryError
    it "keeps exhausted recursion distinct from proved absence" $
      Probe.probe "test" "machine = {\"loop\" => ?x => Rec.call(\"loop\")(x)};"
        "Rec.runWith(0)(machine)(\"loop\")(3)" `shouldSatisfy` refused
    it "encodes controls with JSON escapes" $
      Probe.renderJSON (Probe.Refused "a\n\t\"\\") `shouldBe`
        "{\"protocol\":\"exfol.probe\",\"version\":1,\"annotations\":\"unexecuted\",\"status\":\"refused\",\"message\":\"a\\u000a\\u0009\\\"\\\\\"}"
    it "probes a closed association against ordinary source context" $
      Probe.probe "association" "wrap = ?x => { x }; value = wrap {};" "5 => 3"
        `shouldBe` Probe.Success [Probe.Reusable "(5 => 3)"]
    it "explains an executed parameter introduction in source rather than blaming I/O" $ do
      let result = Probe.probe "introduction" "wrap = ?x => { ?x }; value = wrap {};" "5 => 3"
      result `shouldSatisfy` refused
      Probe.renderJSON result `shouldSatisfy` List.isInfixOf "parameter introduction ?x"
      Probe.renderJSON result `shouldSatisfy` (not . List.isInfixOf "I/O prototype")
    it "reconstructs recursive-machine builders with builtin references" $ do
      let definitions = "machine={\"step\"=>?x=>Rec.return x};runner=?x=>{Rec.run machine \"step\" x};"
      source <- reusable (Probe.probe "recursive-builder" definitions "runner")
      Probe.probe "recursive-builder-restored" (definitions ++ "restored=" ++ source ++ ";") "restored 7"
        `shouldBe` Probe.Success [Probe.Reusable "{7}"]
      again <- reusable (Probe.probe "recursive-builder-canonical" (definitions ++ "restored=" ++ source ++ ";") "restored")
      again `shouldBe` source
    it "preserves qualified local names resembling builtins in reconstructed inputs" $ do
      let definitions = "f=(?Rec,Rec.run)=>7;"
      source <- reusable (Probe.probe "local-builtin-name" definitions "f")
      let restored = definitions ++ "restored=" ++ source ++ ";"
      Probe.probe "local-builtin-original" restored "f({\"run\"=>3},3)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "local-builtin-restored" restored "restored({\"run\"=>3},3)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "does not print a builtin reference redirected by the extraction scope" $
      Probe.probe "shadowed-builtin" "f=?x=>Rec.return x;Rec={\"return\"=>?x=>...{}};" "f"
        `shouldSatisfy` unavailable
  describe "canonical literal core relation equality" $ do
    mapM_ (\(title, definitions, expected) -> it title $ do
      let source = definitions ++ "registry={f=>7};same=(?witness,witness)=>7;"
      Probe.probe "literal-key" source "registry(g)" `shouldBe` expected
      Probe.probe "literal-equation" source "same(f,g)" `shouldBe` expected
      mapM_ (\(target, other) -> do
        reconstructed <- reusable (Probe.probe "literal-reconstruction" source target)
        let restored = source ++ "restored=" ++ reconstructed ++ ";"
        Probe.probe "literal-restored-key" restored ("({restored=>7})(" ++ other ++ ")") `shouldBe` expected
        again <- reusable (Probe.probe "literal-restored" restored "restored")
        again `shouldBe` reconstructed) [("f","g"),("g","f")]) literalCases
    it "retains callable captures from differently refined worlds" $ do
      let source = "c=free;required=({3=>{};4=>{}})(c);f=?x=>c;"
      mapM_ (\value -> Probe.probeSnapshot "literal-captured-worlds" source
        ("f(0):({" ++ value ++ "=>{}})(c)")
        `shouldBe` Probe.Success [Probe.Reusable value]) ["3", "4"]
    it "keeps an independent captured branch after an importer refutes its sibling" $
      Probe.probeSnapshot "literal-independent-refinement"
        "T=module Template{c=free;d=free;left=({3=>{}})(c);right=({3=>{}})(d);f={?x=>c;?y=>d};};App=module Application{A=import T;conflict=({4=>{}})(A.c);};"
        "App.A.f(0)" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "does not prove an unresolved captured member absent" $
      Probe.probe "literal-pending-key"
        "k=free;M={k=>3};f=?x=>M.foo;g=?y=>...{};" "({f=>7})(g)"
        `shouldSatisfy` refused
  describe "probe process protocol" $ do
    it "prints only versioned JSON and succeeds for an empty value" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/scope.exfol", "emptyValue"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldBe` Probe.renderReportJSON (Probe.Report (Probe.Success [Probe.Reusable "{}"]) [missingBindingDiagnostic] False Nothing Probe.defaultOptions Nothing) ++ "\n"
      err `shouldBe` ""
    it "uses nonzero exit for an invalid query, preserving JSON stdout" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/scope.exfol", "unknown"] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldSatisfy` List.isInfixOf "\"status\":\"input_error\""
      err `shouldBe` ""
    it "returns parse errors as JSON with a nonzero exit" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/scope.exfol", "("] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldSatisfy` List.isInfixOf "\"status\":\"parse_error\""
      err `shouldBe` ""
    it "returns file-read errors through the same protocol" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next" ["probe", "test/next-probe/absent.exfol", "{}"] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldSatisfy` List.isInfixOf "\"status\":\"input_error\""
      err `shouldBe` ""
    it "allocates module tags while retaining the whole source context" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-probe/nominal-context.exfol", "({Tags.first => 7})(alias)"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldBe` Probe.renderReportJSON (Probe.Report (Probe.Success [Probe.Reusable "7"]) [] False Nothing Probe.defaultOptions Nothing) ++ "\n"
      err `shouldBe` ""
    it "keeps distinct fresh module tags unequal during a probe" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-probe/nominal-context.exfol", "({Tags.first => 7})(Tags.second)"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldBe` Probe.renderReportJSON (Probe.Report Probe.NoOutputs [] False Nothing Probe.defaultOptions Nothing) ++ "\n"
      err `shouldBe` ""
    it "executes local declarations through the actual CLI" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-probe/local-declarations.exfol", "answer"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldBe` Probe.renderReportJSON (Probe.Report
        (Probe.Success [Probe.Reusable "3"]) [] False Nothing Probe.defaultOptions Nothing) ++ "\n"
      err `shouldBe` ""
    it "supplies fresh identity capability to query expressions too" $ do
      (code, out, err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "test/next-probe/scope.exfol", "(?tag => 7)(new)"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldBe` Probe.renderReportJSON (Probe.Report (Probe.Success [Probe.Reusable "7"]) [missingBindingDiagnostic] False Nothing Probe.defaultOptions Nothing) ++ "\n"
      err `shouldBe` ""
    it "makes branch refutation tracing an explicit CLI option" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "--trace-refutations", "--limit", "10000", "test/next-probe/scope.exfol", "({1=>7})(2)"] ""
      code `shouldBe` Exit.ExitSuccess
      err `shouldBe` ""
      out `shouldSatisfy` List.isInfixOf "proved_mismatch"
    it "rejects malformed trace/limit options through the probe protocol" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe", "--trace-refutations", "--limit", "invalid", "test/next-probe/scope.exfol", "{}"] ""
      code `shouldBe` Exit.ExitFailure 1
      err `shouldBe` ""
      out `shouldSatisfy` List.isInfixOf "reduction limit must be an integer"
  describe "query introductions inside association data" $ do
    it "shares data-row parameters with surrounding constraints" $
      Probe.probe "data-row-intro" "" "({1=>?value})(1):({3=>{}})(value)"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "keeps duplicate introductions invalid" $
      Probe.reportFailure (Probe.probeReport Probe.defaultOptions
        "data-row-duplicate" "" "{1=>?value;2=>?value}")
        `shouldBe` Just Probe.InvalidInput
  describe "comprehension CLI integration" $ do
    it "collects a complete finite image from an Exfol fixture" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","examples/next/comprehensions.exfol","intersection"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldSatisfy` List.isInfixOf "\"status\":\"success\""
      out `shouldSatisfy` List.isInfixOf "\"source\":\"{1; 3}\""
      err `shouldBe` ""
    it "exposes universal collection as reusable stopped work" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","examples/next/comprehensions.exfol","collect x from { ?x; }"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldSatisfy` List.isInfixOf "\"status\":\"stopped\""
      out `shouldSatisfy` List.isInfixOf "\"reconstruction\":\"available\""
      out `shouldSatisfy` List.isInfixOf "collect"
      err `shouldBe` ""
    it "rejects malformed collection clauses through the process boundary" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","examples/next/comprehensions.exfol","collect 3 from { {} }"] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldSatisfy` List.isInfixOf "\"status\":\"parse_error\""
      err `shouldBe` ""
  describe "structured observation" $ do
    it "does not change saved meaning when diagnostics are disabled" $ do
      let enabled = Probe.probeReport Probe.defaultOptions "diag" "f=free;" "f(3)"
          disabled = Probe.probeReport (Probe.defaultOptions { Probe.diagnosticLimit = 0 }) "diag" "f=free;" "f(3)"
      Probe.reportResult disabled `shouldBe` Probe.reportResult enabled
      length (Probe.reportDiagnostics enabled) `shouldSatisfy` (> 0)
      Probe.reportDiagnostics disabled `shouldSatisfy` null
    it "reports cooperative budget exhaustion without proving absence" $ do
      let report = Probe.probeReport (Probe.defaultOptions { Probe.reductionLimit = 0 }) "budget" "" "{}"
      Probe.reportResult report `shouldSatisfy` stopped
      Probe.renderReportJSON report `shouldSatisfy` List.isInfixOf "budget"
    it "rejects negative command-line limits through JSON" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","--limit","-1","test/next-probe/scope.exfol","emptyValue"] ""
      code `shouldBe` Exit.ExitFailure 1
      out `shouldSatisfy` List.isInfixOf "\"status\":\"input_error\""
      err `shouldBe` ""
    it "accepts a reduction limit through the process boundary" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","--limit","0","test/next-probe/scope.exfol","emptyValue"] ""
      code `shouldBe` Exit.ExitSuccess
      out `shouldSatisfy` List.isInfixOf "budget"
      err `shouldBe` ""
  describe "query-local logical variables" $ do
    it "returns the selected query variable without retaining an irrelevant argument" $ do
      source <- readFile "examples/next/ported/partial-evaluation.exfol"
      Probe.probe "partial" source "cond(false, ?x, ?y)"
        `shouldBe` Probe.Constrained [Probe.Reusable "((?free0 => free0) free)"]
      Probe.probe "partial" source "cond(false, ?x, 5)"
        `shouldBe` Probe.Success [Probe.Reusable "5"]
    it "shares ordinary references to an introduced query variable" $
      Probe.probe "query" "same=(?a,a)=>a;" "(?x,x):same((x,3))"
        `shouldBe` Probe.Success [Probe.Reusable "{(0 => 3); (1 => 3)}"]
    it "resolves query introductions over the whole submitted expression" $ do
      before <- reusable (Probe.probe "query" "" "(x,?x)")
      after <- reusable (Probe.probe "query" "" "(?x,x)")
      before `shouldBe` after
    it "refutes incompatible constraints on the same query variable" $
      Probe.probe "query" "same=(?a,a)=>a;" "?x:same((x,3)):same((x,5))"
        `shouldBe` Probe.NoOutputs
    it "keeps distinct introductions independent through reconstruction" $ do
      representation <- reusable (Probe.probe "query" "" "(?x,?y)")
      let source = "restored=" ++ representation ++ ";"
      Probe.probe "restored" source "({(3,5)=>7})(restored)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      again <- reusable (Probe.probe "restored" source "restored")
      again `shouldBe` representation
    it "preserves a query variable shared across returned alternatives" $ do
      representation <- reusable (Probe.probe "query" "" "...{(?x,1);(x,2)}")
      let source = "outputs=" ++ representation ++ "; first=(?a,1)=>a; second=(?b,2)=>b; same=(?v,v)=>v; selected=first(outputs); required=same((selected,3));"
      Probe.probeSnapshot "restored" source "second(outputs)"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "keeps association introductions local to their association" $ do
      Probe.probe "query" "" "((?inner=>inner)(3),?outer):({5=>{}})(outer)"
        `shouldBe` Probe.Success [Probe.Reusable "{(0 => 3); (1 => 5)}"]
      Probe.probe "query" "" "(?inner=>inner)(3)" `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "retains a query variable captured by a returned relation" $ do
      representation <- reusable (Probe.probe "query" "" "(?x, (?ignored=>x))")
      let source = "pair=" ++ representation ++ "; first=(?a,?f)=>a; second=(?a,?f)=>f; same=(?v,v)=>v; selected=first(pair); required=same((selected,3));"
      Probe.probeSnapshot "restored" source "second(pair)(0)"
        `shouldBe` Probe.Success [Probe.Reusable "3"]
    it "preserves query sharing in an explicitly indexed relation" $ do
      representation <- reusable (Probe.probe "query" "" "(?x,{0=>x;1=>x})")
      let source = "pair=" ++ representation ++ ";"
      Probe.probe "restored" source "({(3,{0=>3;1=>3})=>7})(pair)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "restored" source "({(3,{0=>3;1=>5})=>7})(pair)"
        `shouldBe` Probe.NoOutputs
    it "does not introduce executable names from annotation arguments" $
      Probe.probe "query" "x=7;" "(@debug.trace(?x) x)"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "keeps whole-association guard scope unchanged by annotations" $ do
      -- The guard-local introduction belongs to the returned rule, which is
      -- only tested for existence here. It must not become a query parameter.
      Probe.probe "query" "x=7;" "(7 : ((?a=>a) : ?x))"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "query" "x=7;" "(7 : ((@hint() (?a=>a)) : ?x))"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
    it "rejects duplicate query introductions and lexical name collisions" $ do
      Probe.probe "query" "" "(?x,?x)" `shouldSatisfy` refused
      Probe.probe "query" "x=7;" "?x" `shouldSatisfy` refused
    it "does not mutate source variables or retain query names between probes" $ do
      let source = "known=free; same=(?a,a)=>a;"
      Probe.probeSnapshot "query" source "?x:same((known,3)):same((x,5))"
        `shouldBe` Probe.Success [Probe.Reusable "5"]
      Probe.probeSnapshot "query" source "known:same((known,7))"
        `shouldBe` Probe.Success [Probe.Reusable "7"]
      Probe.probe "query" source "x" `shouldSatisfy` refused
    it "retains query-local scope in a stopped application" $ do
      representation <- case Probe.probe "query" "" "?f(3)" of
        Probe.Stopped (Probe.Reusable value) _ -> pure value
        other -> fail ("expected reusable query-local stopped application; got " ++ show other)
      case Probe.probe "restored" "" representation of
        Probe.Stopped (Probe.Reusable again) _ -> again `shouldBe` representation
        other -> fail ("expected equivalent stopped source; got " ++ show other)
    it "supports query introductions through the actual CLI" $ do
      (code,out,err) <- Process.readProcessWithExitCode "exfol-next"
        ["probe","examples/next/ported/partial-evaluation.exfol","cond(false, ?x, ?y)"] ""
      code `shouldBe` Exit.ExitSuccess
      err `shouldBe` ""
      out `shouldBe` Probe.renderReportJSON (Probe.Report (Probe.Constrained [Probe.Reusable "((?free0 => free0) free)"]) [] False Nothing Probe.defaultOptions Nothing) ++ "\n"
  where
    stopped (Probe.Stopped _ _) = True
    stopped _ = False
    refused (Probe.Refused _) = True
    refused _ = False
    unavailable (Probe.Success [Probe.Unavailable _]) = True
    unavailable _ = False
    sourceError (Probe.ParseError "source" _) = True
    sourceError _ = False
    queryError (Probe.ParseError "query" _) = True
    queryError _ = False

reusable :: Probe.Result -> IO String
reusable (Probe.Success [Probe.Reusable source]) = pure source
reusable (Probe.Constrained [Probe.Reusable source]) = pure source
reusable result = fail ("required reusable identity source; got " ++ show result)

-- Equality is structural: these fixtures never execute the compared rule bodies.
-- Every case also tests key reconstruction in the original extraction scope.
literalCases :: [(String, String, Probe.Result)]
literalCases =
  [ yes "renames association-local parameters" "f=?x=>x;g=?y=>y;"
  , yes "ignores association order and duplicate alpha-renamed rules"
      "f={?x=>x;1=>2};g={1=>2;?y=>y;?z=>z};"
  , yes "matches unordered input rows without changing tuple positions"
      "f=(?x,?y)=>(x,y);g=({1=>?b;0=>?a})=>(a,b);"
  , yes "preserves canonical index ordering beyond nine ordered binders" manyParameters
  , yes "preserves complete-product sharing across reconstruction"
      "f=?x=>[x,x];g=?y=>[y,y];"
  , yes "matches unordered variable clouds using the whole association"
      "f={?x;?y}=>(x,y);g={?b;?a}=>(a,b);"
  , yes "keeps association-local scopes independent"
      "f={?x=>(x,1);?x=>(x,2)};g={?b=>(b,2);?a=>(a,1)};"
  , yes "compares equal captures rather than their lexical names"
      "a=3;f=?x=>(x,a);b=3;g=?y=>(y,b);"
  , yes "preserves multivalued captured alternatives through reconstruction"
      "choices=...{1;2};f=?x=>choices;g=?y=>...{1;2};"
  , yes "ignores unrelated captured environment bindings"
      "f=?x=>x;unrelated=99;g=?x=>x;"
  , yes "compares a closed capture with its inline value"
      "a=3;f=?x=>(x,a);g=?y=>(y,3);"
  , yes "compares a captured closed callable with the equivalent nested callable"
      "identity=?x=>x;f=?outer=>identity;g=?outer=>(?inner=>inner);"
  , yes "rebases all scopes of a captured curried callable"
      "chooseFirst=?a=>(?b=>a);f=?unused=>chooseFirst;g=?ignored=>(?x=>(?y=>x));"
  , no "preserves sharing when rebasing a captured curried callable"
      "chooseFirst=?a=>(?b=>a);f=?unused=>chooseFirst;g=?ignored=>(?x=>(?y=>y));"
  , yes "renames nested binders while preserving enclosing captures"
      "f=?x=>(?y=>(x,y));g=?a=>(?b=>(a,b));"
  , yes "compares a called closure with an inline captured value"
      "make=?x=>(?y=>x);f=make(3);g=?z=>3;"
  , no "keeps binders in association input patterns in the outer scope"
      "f=((?x=>x),(?y=>y))=>(x,y);g=((?a=>a),(?b=>b))=>(b,a);"
  , yes "distinguishes nested shadowing from an enclosing reference"
      "f=?x=>(?x=>x);g=?a=>(?b=>b);"
  , yes "renames parameters used by returned module declarations"
      "f=?x=>module M{value=x;};g=?y=>module M{value=y;};"
  , yes "ignores diagnostic names of returned module bodies"
      "f=?x=>module Left{value=x;};g=?y=>module Right{value=y;};"
  , yes "keeps module-local bindings distinct from enclosing parameters"
      "f=?x=>module M{x=3;value=x;};g=?y=>module M{x=3;value=x;};"
  , yes "preserves namespace references in returned modules"
      "f=?x=>module M{namespace N{value=x;}out=N.value;};g=?y=>module M{namespace N{value=y;}out=N.value;};"
  , no "preserves module sequential shadowing"
      "f=?x=>module M{x=3;value=x;};g=?y=>module M{x=3;value=y;};"
  , no "distinguishes shared from independent input parameters"
      "f=(?x,x)=>x;g=(?a,?b)=>a;"
  , no "preserves tuple output positions"
      "f=(?x,?y)=>(x,y);g=(?a,?b)=>(b,a);"
  , no "preserves different captured values"
      "a=3;f=?x=>(x,a);b=4;g=?y=>(y,b);"
  , no "preserves an enclosing capture versus an inner parameter"
      "f=?x=>(?y=>x);g=?a=>(?b=>b);"
  , no "does not remove behaviorally redundant associations"
      "f=?x=>x;g={?y=>y;3=>3};"
  , no "does not evaluate symbolic applications to compare them"
      "h=?z=>z;f=?x=>h(x);g=?y=>y;"
  , no "distinguishes different association sets"
      "f={?x=>x;1=>2};g={?y=>y;1=>3};"
  ]
  where
    manyParameters =
      let indices = [0..11 :: Int]
          tuple prefix = "(" ++ List.intercalate "," [prefix ++ show index | index <- indices] ++ ")"
          reversedRows = "{" ++ List.intercalate ";"
            [show index ++ "=>?b" ++ show index | index <- reverse indices] ++ "}"
      in "f=" ++ tuple "?a" ++ "=>" ++ tuple "a" ++ ";g=" ++ reversedRows ++ "=>" ++ tuple "b" ++ ";"
    yes title source = (title, source, Probe.Success [Probe.Reusable "7"])
    no title source = (title, source, Probe.NoOutputs)

-- The process fixture deliberately includes one refuted top-level binding.
missingBindingDiagnostic :: Probe.InspectionDiagnostic
missingBindingDiagnostic = Probe.InspectionDiagnostic Probe.ProvedMismatch "binding_refuted"
  "binding missing has no surviving alternatives" ["binding", "missing"] [] []

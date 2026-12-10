-- | Active acceptance tests for reusable inspection. Missing source encodings
-- fail normally, never pending or expected Unsupported results. The original
-- source is evaluated once so nominal identity can be checked against that value.
-- Reconstructed source crosses the real CLI boundary as well as the library.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Data.List.NonEmpty as NonEmpty
import qualified Exfol.Evaluator as E
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Exfol.Next.Probe as NextProbe
import qualified System.Directory as Directory
import qualified System.Environment as Environment
import qualified System.Exit as Exit
import qualified System.IO as IO
import qualified System.Process as Process
import qualified System.Timeout as Timeout
import qualified Test.Hspec as H

-- Probes exercise behavior rather than requiring the original representation
-- to survive normalization. Exact canonical equality is required only between
-- the first and second reconstructions. No general extensional equality oracle
-- or interpretation of symbolic recursion is assumed.
data Example = Example String Bool [String]

examples :: [Example]
examples =
  [ Example "fold-result" False ["main"]
  , Example "list-visitor" False ["main({?x=>?x})"]
  , Example "fanout-builder" False ["main([{0=>1;0=>2},{0=>3}])(0)","main([{0=>{}},{0=>3}])(0)","main([{0=>1},{}])(0)"]
  , Example "product-builder" False ["main([{0=>1},{2=>3}])([0,2])","main([{0=>1},{2=>3}])([2,0])"]
  , Example "fanout-value" False ["main(1)","main(2)"]
  , Example "ordered-call-guards" False ["main(0)","main({?x=>?x})"]
  , Example "injective-overlay" False ["main(1)","main(2)","main(3)","(converse main)(7)"]
  , Example "ordered-multivalued" False ["main(0)","(converse main)(2)"]
  , Example "property-domains" False ["main(functions)","main(injections)","main(unless functions)","(converse main)(1)"]
  , Example "functional-overlay" False ["main(1)","main(4)","(converse main)(2)"]
  , Example "property-capture" False ["main({0=>1})(5)","main({0=>1;0=>2})(5)"]
  , Example "higher-order-registry" False ["main({[?f,?g]=>?f then ?g})","(converse main)(2)","(converse main)(3)","main({0=>1})"]
  , Example "keys-after-transforms" False ["main(kinds [relation])","main(kinds [relation,integer])","main({[?a,?b]=>?a then ?b})","main(kinds [boolean])","(converse main)(3)"]
  , Example "transport-kind-and-builder" False ["main"]
  , Example "ground" False ["main"]
  , Example "finite" False ["main(1)", "main(2)", "main(3)"]
  , Example "composed" False ["main(1)", "main(2)", "main(4)"]
  , Example "identity" False ["main(0)", "main([])", "main({})", "main({1=>2})"]
  , Example "output-only" False ["main(7)", "main(8)"]
  , Example "empty" True ["main(0)", "main({})"]
  , Example "cofinite" False ["main(0)", "main(2)", "main(3)", "main([])", "main({})"]
  , Example "guarded" False ["main([1,1])", "main([1,2])", "main(5)"]
  , Example "guarded-converse" False
      [ "(main then {[1,2]=>true})(\"different\")"
      , "(main then {[1,1]=>true})(\"different\")"
      , "main({})"
      ]
  , Example "nominal" False ["main"]
  , Example "constraints" False ["main(0)","main(1)","main(2)","main([])"]
  , Example "constraint-only" False ["main(0)","main(1)"]
  , Example "output-constraint" False ["main(7)","main(8)"]
  , Example "text-escapes" False ["main"]
  , Example "nested-symbolic" False ["main(0)","main(1)"]
  , Example "symbolic-keys" False ["main({?x=>[?x,?x]})","main({?x=>[?x,?x];1=>[1,1]})","main({?x=>1})"]
  , Example "guarded-keys" False ["main({?x=>?x where ?x!=0})","main({?x=>?x})"]
  , Example "transported-relations" False ["main"]
  , Example "capture-builder" False ["main(5)(0)","main([1,2])(0)","main({?x=>[?x,?x]})(0)"]
  , Example "deep-captures" False ["main(1)(2)(3)","main(3)(2)(1)"]
  , Example "captured-guard" False ["main(0)(0)","main(0)(1)","main(2)(1)"]
  , Example "captured-nominal" False ["main(0)","main(1)"]
  , Example "composition-builder" False ["main([{0=>1},{1=>2}])(0)","main([{0=>1},{2=>3}])"]
  , Example "curried-composition" False ["main({0=>1})({1=>2})(0)","main([])"]
  , Example "deep-combination" False ["main({0=>1})({1=>2})({0=>3;5=>9})(0)","main({0=>1})({1=>2})({0=>3;5=>9})(5)"]
  , Example "overlay-builder" False ["main([{1=>false},{1=>true;2=>true}])(1)","main([{}, {?x=>?x}])(2)"]
  , Example "apply-builder" False ["main([{0=>1},0])","main([{0=>{}},0])","main([[],0])"]
  , Example "map-builder" False ["main([{0=>1;0=>2},{1=>true;2=>false}])(0)","main([{0=>1},{}])(0)"]
  , Example "direct-membership" False ["main(1)","main(1)(1)","main(1)(3)","main({?x=>?x where ?x in {1=>{};2=>true}})","main(3)","main({0=>1})","main({0=>1;2=>3})"]
  , Example "kind-domains" False ["main(0)","main({})","main([])","(unless main)(0)","(converse main)({})"]
  , Example "kind-capture-builder" False ["main({0=>1})(5)","main(0)","main([])","main({})(9)"]
  , Example "capture-input" False ["main(5)(5)","main(5)(9)"]
  ]

main :: IO ()
main = H.hspec $ do
  H.describe "Next canonical callable keys survive reconstruction" $
    mapM_ (\(label, source) -> H.it label $ do
      first <- nextReusable (NextProbe.probe "next-round-trip" source "f")
      let restored = source ++ "restored=" ++ first ++ ";"
      H.shouldBe (NextProbe.probe "next-restored-key" restored "({f=>7})(restored)")
        (NextProbe.Success [NextProbe.Reusable "7"])
      second <- nextReusable (NextProbe.probe "next-stable-source" restored "restored")
      H.shouldBe second first)
      [("captured callable scope", "identity=?x=>x;f=?outer=>identity;"),
       ("complete-product sharing", "f=?x=>[x,x];"),
       ("unordered alpha duplicates", "f={?x=>x;?y=>y;3=>4};"),
       ("guard-local parameter", "eq=(?a,a)=>{};f=(?x:eq(?y,x))=>y;"),
       ("nested guarded callable scope", "eq=(?a,a)=>{};f=?outer=>((?item=>item):eq(item,outer));"),
       ("module body lexical scope", "f=?x=>module M{namespace N{value=x;}out=N.value;};")]
  H.describe "Reusable inspection round-trip invariant" $ mapM_ roundTrip examples
  H.describe "Reusable joint solution spaces through CLI source" $
    mapM_ solutionRoundTrip ["symbolic-self","symbolic-application","property-free","property-captured-free","kind-free","kind-alternatives","kind-captures","restricted-free","joint-free","alternatives-free","unrestricted-free","shared-captures","restricted-captures","correlated-captures","nested-shared-captures","relation-synthesis"]
  H.describe "Reusable stopped computations" $ mapM_ residualRoundTrip
    [ ("reducer-unresolved-vocabulary", "a=free", "reduce([a,1,2,{}])")
    , ("ordered-call-exclusion", "r=function {?x=>?x(?x);0=>9}", "r(0)")
    , ("property-refined-undecided", "r=free where r in functions f={?x=>?x(?x)}", "(r where r=f)")
    , ("property-undecided", "f={?x=>?x(?x)}", "(f where f in functions)")
    , ("property-converse", "r=free", "((converse r) where (converse r) in injections)")
    , ("lookup", "x=free", "x(1)")
    , ("tuple-sharing", "x=free", "[x(1),x]")
    , ("unknown-combination", "f={[?a,?b]=>?a then ?b} x=free", "f([x,{1=>2}])")
    , ("output-combination", "f={0=>?a then ?b}", "f(0)")
    , ("guarded-combination", "f={?x=>?a then ?b where ?x!=0}", "f(1)")
    , ("self-application", "f={?x=>?x(?x)}", "f(f)")
    , ("growing-self-application", "g={[?f,?x]=>?f([?f,[?x]])}", "g([g,0])")
    , ("kind-constrained-call", "x=free r=kinds [relation](x)", "r(1)")
    , ("computed-enclosing-capture", "builder={[?f,?x]=>{?ignored=>^(?f(?x))}}", "builder([{0=>1},0])")
    , ("direct-membership-domain", "x=free domain=free", "(x where x in domain)")
    , ("membership-captured-domain", "x=free domain={x=>true}", "(7 where 1 in domain)")
    , ("two-variables", "x=free y=free", "[x(y),x,y]")
    , ("unary", "x=free", "converse x")
    , ("binary", "x=free", "x then {1=>2}")
    , ("restricted", "x=free where x!=0", "x(1)")
    , ("captured", "x=free f={0=>x}", "f then {1=>true}")
    , ("empty-output-clause", "x=free", "({} where outside(x,1))")
    , ("pending-clause", "x=free", "(7 where 7=x(1))")
    , ("outside", "x=free p={[?a,?a]=>true}", "(unless p)(x)")
    ]
  H.it "a reconstructed suspension can become failure or successfully return an empty value" $ do
    env <- evaluateSource Fresh.unavailable "x=free"
    query <- checked (Parser.parseExpression "query" "x(1)")
    original <- checked (E.evaluateExpressionOutcome env query)
    source <- checked (E.renderSourceOutcome original)
    emptyEnv <- evaluateSource Fresh.unavailable ""
    parsed <- checked (Parser.parseExpression "source" source)
    reconstructed <- checked (E.evaluateExpressionOutcome emptyEnv parsed)
    case E.inspectOutcome reconstructed of
      E.IncompleteResults _ work -> do
        missing <- checked (Parser.parseExpression "missing" "{2=>false}")
        returnedEmpty <- checked (Parser.parseExpression "returned" "{1=>{}}")
        failed <- checked (E.resumeResidual (NonEmpty.head work) [(0,missing)])
        succeeded <- checked (E.resumeResidual (NonEmpty.head work) [(0,returnedEmpty)])
        E.outcomeExistence failed `H.shouldBe` E.CertainlyEmpty
        E.outcomeExistence succeeded `H.shouldBe` E.CertainlyNonempty
        E.renderOutcome succeeded `H.shouldContain` "{}"
      _ -> H.expectationFailure (E.renderOutcome reconstructed)
  H.it "preserves resolved effects when reconstructing and resuming stopped work" $ do
    env <- evaluateSource Fresh.unavailable "x=free"
    node <- checked (Parser.parseExpression "effect" "x(new)")
    (original,_) <- E.evaluateExpressionOutcomeWith Fresh.randomUUID env node >>= checked
    source <- checked (E.renderSourceOutcome original)
    restoredNode <- checked (Parser.parseExpression "restored" source)
    restored <- checked (E.evaluateExpressionOutcome env restoredNode)
    let getResidual result = case E.inspectOutcome result of
          E.IncompleteResults _ rs -> pure (NonEmpty.head rs)
          _ -> fail (E.renderOutcome result)
    originalWork <- getResidual original
    restoredWork <- getResidual restored
    identity <- checked (Parser.parseExpression "assignment" "{?x=>?x}")
    originalResult <- checked (E.resumeResidual originalWork [(0,identity)])
    -- Reconstruction starts with the environment's next free ID, rather than
    -- aliasing an existing session ID. Find its reconstructed root explicitly.
    let ids = case E.residualContext (E.inspectResidual restoredWork) of
          E.UnrestrictedVariables ns -> ns
          E.RefinedVariables ns _ _ _ _ -> ns
    case ids of
      [identifier] -> do
        restoredResult <- checked (E.resumeResidual restoredWork [(identifier,identity)])
        originalSource <- checked (E.renderSourceOutcome originalResult)
        restoredSource <- checked (E.renderSourceOutcome restoredResult)
        expected <- normalizeSolution originalSource
        normalizeSolution restoredSource `H.shouldReturn` expected
      _ -> H.expectationFailure (show ids)
  H.it "exports every successful and stopped alternative without claiming completion" $ do
    env <- evaluateSource Fresh.unavailable "choices={0=>1;0=>?x} accept={[?a,?a]=>true}"
    expression <- checked (Parser.parseExpression "mixed" "(unless accept)(choices(0))")
    -- The ordinary residual example has an unconditional arm alongside a guard.
    result <- checked (E.evaluateExpressionOutcome env expression)
    sources <- checked (E.renderSourceBranches result)
    length sources `H.shouldBe` 2
    case E.inspectOutcome result of
      E.IncompleteResults known pending -> do
        length known `H.shouldBe` 1
        length pending `H.shouldBe` 1
      _ -> H.expectationFailure (E.renderOutcome result)
    emptyEnv <- evaluateSource Fresh.unavailable ""
    mapM_ (\source -> do
      node <- checked (Parser.parseExpression "alternative" source)
      first <- checked (E.evaluateExpressionOutcome emptyEnv node)
      rendered <- checked (E.renderSourceOutcome first)
      next <- checked (Parser.parseExpression "again" rendered)
      second <- checked (E.evaluateExpressionOutcome emptyEnv next)
      E.renderSourceOutcome second `H.shouldBe` Right rendered) sources

residualRoundTrip :: (String,String,String) -> H.Spec
residualRoundTrip (name,program,query) = H.it name $ do
  env <- evaluateSource Fresh.unavailable program
  node <- checked (Parser.parseExpression "query" query)
  original <- checked (E.evaluateExpressionOutcome env node)
  E.outcomeExistence original `H.shouldBe` E.ExistenceUndetermined
  source <- checked (E.renderSourceOutcome original)
  withSourceFile $ \path -> do
    writeFile path ""
    (status,once,errors) <- cli ["source",path,source]
    (status,errors) `H.shouldBe` (Exit.ExitSuccess,"")
    (status2,twice,errors2) <- cli ["source",path,once]
    (status2,errors2) `H.shouldBe` (Exit.ExitSuccess,"")
    twice `H.shouldBe` once
    emptyEnv <- evaluateSource Fresh.unavailable ""
    expression <- checked (Parser.parseExpression "restored" once)
    restored <- checked (E.evaluateExpressionOutcome emptyEnv expression)
    E.outcomeExistence restored `H.shouldBe` E.ExistenceUndetermined
    case E.inspectOutcome restored of
      E.IncompleteResults known _ -> known `H.shouldSatisfy` null
      _ -> H.expectationFailure (E.renderOutcome restored)

solutionRoundTrip :: String -> H.Spec
solutionRoundTrip name = H.it name $ do
  let originalPath = "test/round-trip/" ++ name ++ ".exfol"
  (status,source,errors) <- cli ["source",originalPath,"main"]
  (status,errors) `H.shouldBe` (Exit.ExitSuccess,"")
  withSourceFile $ \path -> do
    writeFile path ("main = " ++ source)
    cli ["check",path] `H.shouldReturn` (Exit.ExitSuccess,"","")
    (code,once,err) <- cli ["source",path,"main"]
    (code,err) `H.shouldBe` (Exit.ExitSuccess,"")
    -- Reconstruct once before demanding canonical serialization stability.
    writeFile path ("main = " ++ once)
    cli ["source",path,"main"] `H.shouldReturn` (Exit.ExitSuccess,once,"")
    -- Concrete required uses distinguish the retained restrictions/correlations.
    let ordinaryInputs = if name `elem` ["kind-free","kind-alternatives"] then ["{0=>1}","5","true","[]"]
          else if name == "joint-free" then ["[1,1]","[1,2]","[0,1]"]
          else if name == "alternatives-free" then ["[1,10]","[2,20]","[1,20]"] else ["0","1","2"]
        probes = if name == "relation-synthesis"
          then ["main(\"A\")", "main(\"B\")", "main(\"C\")", "main(\"D\")", "main(\"E\")"]
          else if name `elem` ["shared-captures","restricted-captures","correlated-captures","nested-shared-captures","kind-captures"]
          then ["{[1,1]=>true}([main(0),main(1)])", "{[1,2]=>true}([main(0),main(1)])", "{0=>true}(main(0))"]
          else ["{ " ++ input ++ " => true }(main)" | input <- ordinaryInputs]
    mapM_ (\query -> do
      (expectedCode,expected,expectedErrors) <- cli ["source",originalPath,query]
      (actualCode,actual,actualErrors) <- cli ["source",path,query]
      (actualCode,actualErrors) `H.shouldBe` (expectedCode,expectedErrors)
      normalized <- normalizeSolution expected
      normalizeSolution actual `H.shouldReturn` normalized) probes

-- Hidden existential equations may disappear during reconstruction. Compare
-- the reconstructed solution spaces, not diagnostic contexts from other sessions.
normalizeSolution :: String -> IO String
normalizeSolution source = do
  emptyEnvironment <- evaluateSource Fresh.unavailable ""
  expression <- checked (Parser.parseExpression "source" source)
  outcome <- checked (E.evaluateExpressionOutcome emptyEnvironment expression)
  checked (E.renderSourceOutcome outcome)

roundTrip :: Example -> H.Spec
roundTrip (Example name allowsEmpty probes) = H.it name $ do
  originalSource <- readFile ("test/round-trip/" ++ name ++ ".exfol")
  originalEnvironment <- evaluateSource Fresh.randomUUID originalSource
  original <- selected originalEnvironment
  withSourceFile $ \path -> do
    let writeValue value = writeFile path
          ((if allowsEmpty then "empty main = " else "main = ") ++ E.renderValue value ++ "\n")
        reconstruct = do
          cli ["check",path] `H.shouldReturn` (Exit.ExitSuccess,"","")
          source <- readFile path
          -- A read must restore existing identities, not execute another new.
          evaluateSource Fresh.unavailable source
        checkBehavior environment = mapM_ (\probe -> do
          expression <- checked (Parser.parseExpression (path ++ ":query") probe)
          expected <- checked (E.evaluateExpressionOutcome originalEnvironment expression)
          let output = E.renderOutcome expected ++ "\n"
          cli ["inspect",path,probe] `H.shouldReturn` (Exit.ExitSuccess,output,"")
          actual <- checked (E.evaluateExpressionOutcome environment expression)
          E.outcomeExistence actual `H.shouldBe` E.outcomeExistence expected) probes
    writeValue original
    firstEnvironment <- reconstruct
    first <- selected firstEnvironment
    checkBehavior firstEnvironment
    -- For this closed tuple, representation equality checks exact tag identities,
    -- distinctness, order, and sharing against the one original allocation.
    if name == "nominal" then E.equalRepresentations original first `H.shouldBe` True
      else pure ()
    writeValue first
    secondEnvironment <- reconstruct
    second <- selected secondEnvironment
    checkBehavior secondEnvironment
    E.equalRepresentations first second `H.shouldBe` True
    E.renderValue first `H.shouldBe` E.renderValue second

-- The tests intentionally use the existing value-rendering boundary. If reusable
-- rendering becomes a separate public API, wire it here without weakening the
-- reconstruction, behavioral, identity, or fixed-point requirements.
evaluateSource :: Fresh.Source IO -> String -> IO E.Environment
evaluateSource source text = do
  ast <- checked (Parser.parseProgram "round-trip.exfol" text)
  E.evaluateProgramWith source ast >>= checked

selected :: E.Environment -> IO E.Value
selected environment = do
  results <- checked (E.lookupName environment ["main"])
  case results of
    [value] -> pure value
    other -> H.expectationFailure ("Expected one value to serialize, got " ++ show other)
      >> fail "Round-trip fixture has no single main value"

checked :: Show e => Either e a -> IO a
checked (Right value) = pure value
checked (Left problem) = H.expectationFailure (show problem) >> fail (show problem)

withSourceFile :: (FilePath -> IO a) -> IO a
withSourceFile action = Exception.bracket acquire Directory.removeFile action
  where
    acquire = do
      directory <- Directory.getTemporaryDirectory
      (path,handle) <- IO.openTempFile directory "exfol-round-trip.exfol"
      IO.hClose handle
      pure path

cli :: [String] -> IO (Exit.ExitCode,String,String)
cli arguments = do
  executable <- maybe "exfol" id <$> Environment.lookupEnv "EXFOL_TEST_EXECUTABLE"
  result <- Timeout.timeout 10000000 (Process.readProcessWithExitCode executable arguments "")
  case result of
    Just streams -> pure streams
    Nothing -> H.expectationFailure ("CLI timed out: " ++ show arguments)
      >> fail "Exfol round-trip CLI exceeded timeout"

-- Active Next acceptance cases use its shared semantic probe, not source AST
-- equality. Nominal references retain the original extraction scope.
nextReusable :: NextProbe.Result -> IO String
nextReusable result = case result of
  NextProbe.Success [NextProbe.Reusable source] -> pure source
  NextProbe.Constrained [NextProbe.Reusable source] -> pure source
  other -> fail ("expected reusable Next value: " ++ show other)

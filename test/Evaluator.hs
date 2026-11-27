{-# LANGUAGE GADTs #-}
module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.UUID as UUID
import qualified Exfol.Core as Core
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Evaluator as Evaluator
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as Hspec

run :: String -> String -> Either String [String]
run source name = case Parser.parseProgram "evaluation.exfol" source of
  Left problem -> Left (Parser.renderError problem)
  Right program -> case Evaluator.evaluateProgram program >>= \env -> Evaluator.lookupName env [name] of
    Left problem -> Left (Evaluator.renderError problem)
    Right values -> Right (map Evaluator.renderValue values)

rejects :: String -> String -> Hspec.Expectation
rejects source message = run source "main" `Hspec.shouldSatisfy` matches
  where
    matches (Left problem) = message `List.isInfixOf` problem
    matches _ = False

main :: IO ()
main = Hspec.hspec $ Hspec.describe "Evaluator" $ do
  Hspec.it "boolean lookup" $ run "not = { true => false; false => true } main = not(true)" "main" `Hspec.shouldBe` Right ["false"]
  Hspec.it "does not implicitly pipe a primitive through then" $
    rejects "duplicate = { ?x => [?x, ?x] } main = 5 then duplicate" "Expected a relation"
  Hspec.it "does not implicitly lift the right operand of then" $
    rejects "main = { 1 => 2 } then 5" "Expected a relation"
  Hspec.it "failed named lookup is a static error" $
    rejects "upper = { \"a\" => \"A\" } main = upper(5)" "no result"
  Hspec.it "ordinary empty definitions are rejected" $ rejects "main = {}" "explicit empty"
  Hspec.it "empty assertion is checked" $ rejects "empty main = { 1 => 2 }" "requires an empty relation"
  Hspec.it "failed lookup is not a returned empty relation" $
    rejects "f = { 1 => 2 } empty main = f(3)" "failed lookup"
  Hspec.it "empty declarations succeed" $ run "empty main" "main" `Hspec.shouldBe` Right ["{}"]
  Hspec.it "empty relation values can be returned" $
    run "r = { 1 => {} } empty main = r(1)" "main" `Hspec.shouldBe` Right ["{}"]
  Hspec.it "composition deduplicates converging paths" $
    run "f = { 1 => 2; 1 => 3 } g = { 2 => 4; 3 => 4 } main = (f then g)(1)" "main" `Hspec.shouldBe` Right ["4"]
  Hspec.it "overlay shadows all right outputs at an occupied input" $
    run "f = { 1 => 2 } g = { 1 => 3; 4 => 5 } main = (f else g)(1)" "main" `Hspec.shouldBe` Right ["2"]
  Hspec.it "lookup alternatives distribute through tuples" $
    run "f = { 1 => 2; 1 => 3 } main = [f(1), true]" "main" `Hspec.shouldBe` Right ["[2, true]", "[3, true]"]
  Hspec.it "identity preserves a relation value" $
    run "yes = { ?x => ?x } main = yes({ 1 => 2 })" "main" `Hspec.shouldBe` Right ["{ 1 => 2 }"]
  Hspec.it "domain guards ignore literal truth of returned outputs" $
    run "f = { 1 => false } main = (if f)(1)" "main" `Hspec.shouldBe` Right ["1"]
  Hspec.it "unless is identity outside a finite domain" $
    run "f = { 1 => false } main = (unless f)(2)" "main" `Hspec.shouldBe` Right ["2"]
  Hspec.it "finite restriction of unless materializes exactly" $
    run "p = { 1 => 2 } u = { 1 => 1; 2 => 2 } main = u then (unless p)" "main" `Hspec.shouldBe` Right ["{ 2 => 2 }"]
  Hspec.it "identity overlay on the right preserves left transformations" $
    run "yes = { ?x => ?x } f = { 1 => 2 } main = (f else yes)(1)" "main" `Hspec.shouldBe` Right ["2"]
  Hspec.it "converse of identity with a finite override preserves both predecessors" $
    run "yes = { ?x => ?x } f = { 1 => 2 } main = (converse (f else yes))(2)" "main" `Hspec.shouldBe` Right ["1", "2"]
  Hspec.it "double converse normalizes extensionally" $
    run "yes = { ?x => ?x } f = { 1 => 2 } main = converse (converse (f else yes))" "main"
      `Hspec.shouldBe` run "yes = { ?x => ?x } f = { 1 => 2 } main = f else yes" "main"
  Hspec.it "empty composed relation must be asserted" $
    run "empty main = { 1 => 2 } then { 3 => 4 }" "main" `Hspec.shouldBe` Right ["{}"]
  Hspec.it "names resolve lexically in modules" $
    run "x = 1 M { x = 2 y = x } main = M.y" "main" `Hspec.shouldBe` Right ["2"]
  Hspec.it "unbound and recursive definitions terminate with errors" $
    rejects "main = main" "Unbound name"
  Hspec.it "a universal symbolic domain complement requires an empty declaration" $
    rejects "f = { ?x => 1 } main = unless f" "Empty relation definition"
  Hspec.it "pure evaluation requires an explicit source for new" $ rejects "tag = new" "No UUID source supplied"
  Hspec.it "substitutes a repeated parameter in output tuples" $
    run "duplicate = { ?x => [?x, ?x] } main = duplicate(5)" "main" `Hspec.shouldBe` Right ["[5, 5]"]
  Hspec.it "requires repeated input occurrences to agree" $
    rejects "same = { [?x, ?x] => true } main = same([1, 2])" "no result"
  Hspec.it "matches tuple shapes and preserves correlations" $
    run "swap = { [?x, ?y] => [?y, ?x] } main = swap([1, 2])" "main" `Hspec.shouldBe` Right ["[2, 1]"]
  Hspec.it "keeps output-only variables shared within a result" $
    run "f = { 1 => [?x, ?x] } main = f(1)" "main" `Hspec.shouldBe` Right ["[?v0 (unrestricted), ?v0 (unrestricted)]"]
  Hspec.it "freshens output-only variables between calls" $
    run "f = { 1 => ?x } main = [f(1), f(1)]" "main" `Hspec.shouldBe` Right ["[?v0 (unrestricted), ?v1 (unrestricted)]"]
  Hspec.it "reverses a constant into an output-only parameter" $
    run "f = { ?x => 1 } main = (converse f)(1)" "main" `Hspec.shouldBe` Right ["?v0 (unrestricted)"]
  Hspec.it "composes symbolic rules with fresh association-local variables" $
    run "f = { ?x => [?x, ?x] } g = { [?x, ?y] => ?y } main = (f then g)(3)" "main" `Hspec.shouldBe` Right ["3"]
  Hspec.it "composition propagates finite refinements backward" $
    run "f = { ?x => [?x, ?x] } g = { [1, ?y] => ?y } main = f then g" "main" `Hspec.shouldBe` Right ["{ 1 => 1 }"]
  Hspec.it "occurs check eliminates impossible infinite tuple constraints" $
    run "f = { ?x => [?x, [?x]] } g = { [?y, ?y] => true } empty main = f then g" "main" `Hspec.shouldBe` Right ["{}"]
  Hspec.it "same spellings in separate associations do not share variables" $
    run "f = { 1 => ?x; 2 => ?x } main = [f(1), f(2)]" "main" `Hspec.shouldBe` Right ["[?v0 (unrestricted), ?v1 (unrestricted)]"]
  Hspec.it "resolves ground captures lexically" $
    run "tag = 4 M { tag = 5 f = { ?x => [tag, ?x] } } main = M.f(2)" "main" `Hspec.shouldBe` Right ["[5, 2]"]
  Hspec.it "rejects an unproved empty assertion on a symbolic relation" $
    rejects "empty main = { ?x => 1 }" "requires an empty relation"
  Hspec.it "retains the assignment inferred by a required symbolic call" $
    run "f = { 1 => ?x } g = { 2 => true } main = g(f(1))" "main" `Hspec.shouldBe` Right ["true"]
  Hspec.it "constructs symbolic overlay and removes a fully shadowed fallback" $
    run "main = { ?x => 1 } else { 2 => 3 }" "main" `Hspec.shouldBe` Right ["{ ?p0 => 1 }"]
  Hspec.it "threads output-variable identity through expression environments" $ do
    let session = do
          program <- either (Left . Parser.renderError) Right (Parser.parseProgram "session" "f = { 1 => ?x } initial = f(1)")
          environment <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateProgram program)
          expression <- either (Left . Parser.renderError) Right (Parser.parseExpression "session" "f(1)")
          let first = State.evalState (Evaluator.evaluateExpressionWith Fresh.fromList environment expression) []
          (values, updated) <- either (Left . Evaluator.renderError) Right first
          let second = State.evalState (Evaluator.evaluateExpressionWith Fresh.fromList updated expression) []
          (more, _) <- either (Left . Evaluator.renderError) Right second
          pure (map Evaluator.renderValue values, map Evaluator.renderValue more)
    session `Hspec.shouldBe` Right (["?v1 (unrestricted)"], ["?v2 (unrestricted)"])
  Hspec.it "inspects symbolic association binders structurally" $ do
    let result = do
          program <- Parser.parseProgram "view" "f = { ?x => [?x, ?y] }"
          pure (Evaluator.evaluateProgram program >>= \environment -> Evaluator.lookupName environment ["f"])
    case result of
      Right (Right [value]) -> Evaluator.inspectValue value `Hspec.shouldBe`
        Evaluator.SymbolicRules [(Evaluator.ParameterTerm 0,
          Evaluator.TupleTerms [Evaluator.ParameterTerm 0, Evaluator.ParameterTerm 1])]
      _ -> Hspec.expectationFailure (show result)
  Hspec.it "positive guards retain a symbolic domain without testing outputs" $
    run "f = { [?x, ?x] => ?y } main = (if f)([2, 2])" "main" `Hspec.shouldBe` Right ["[2, 2]"]
  Hspec.it "alpha-renaming gives the same normalized rule display" $
    run "main = { [?left, ?right] => [?right, ?left] }" "main"
      `Hspec.shouldBe` run "main = { [?a, ?b] => [?b, ?a] }" "main"
  Hspec.it "combines identity, ground rows, and symbolic rows without losing outputs" $
    run "f = { ?x => ?x; 1 => 2; ?y => 3 } main = f(1)" "main" `Hspec.shouldBe` Right ["1", "2", "3"]
  freshCases
  Hspec.it "empty modules reserve their lexical name" $
    rejects "M {} M {} main = true" "Duplicate declaration"
  Hspec.it "source errors retain their location" $
    rejects "main = missing" "evaluation.exfol:1:"
  referenceCases
  patternReferenceCases
  Hspec.it "named exit example" $ do
    source <- readFile "examples/evaluation.exfol"
    run source "main" `Hspec.shouldBe` Right ["\"c\""]

-- Each input pair/probe is a separate named example so a failure identifies
-- its operands instead of reporting only that a large conjunction was false.
referenceCases :: Hspec.Spec
referenceCases = Hspec.describe "finite/cofinite reference semantics" $ do
  let finite = List.subsequences [(0,0), (0,1), (1,0), (1,1)] :: [[(Int,Int)]]
      literal rows = "{ " ++ List.intercalate "; " [show x ++ " => " ++ show y | (x,y) <- rows] ++ " }"
      sources = map literal finite ++ ["{ ?x => ?x }", "unless { 0 => 1 }", "{ 0 => 1 } else { ?x => ?x }"]
      probes = [0,1,2] :: [Int]
      evaluate source = do
        program <- either (Left . Parser.renderError) Right (Parser.parseProgram "reference" "holder = true")
        env <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateProgram program)
        expression <- either (Left . Parser.renderError) Right (Parser.parseExpression "reference" source)
        either (Left . Evaluator.renderError) Right (Evaluator.evaluateExpression env expression)
      rendered source = fmap (map Evaluator.renderValue) (evaluate source)
      at source x = rendered ("(" ++ source ++ ")(" ++ show x ++ ")")
      pair f g x = do
        let operation word = at ("(" ++ f ++ ") " ++ word ++ " (" ++ g ++ ")") x
            overlay = do
              xs <- at f x
              if null xs then at g x else Right xs
            composition = do
              xs <- at f x
              ys <- traverse (\y -> rendered ("(" ++ g ++ ")(" ++ y ++ ")")) xs
              Right (List.nub (List.sort (concat ys)))
        Hspec.it ("overlay: " ++ show (f,g,x)) $ do
          actual <- success (operation "else")
          expected <- success overlay
          actual `Hspec.shouldBe` expected
        Hspec.it ("composition: " ++ show (f,g,x)) $ do
          actual <- success (operation "then")
          expected <- success composition
          actual `Hspec.shouldBe` expected
  mapM_ (\(f,g,x) -> pair f g x) [(f,g,x) | f <- sources, g <- sources, x <- probes]
  Hspec.describe "converse against swapped-edge oracle" $
    mapM_ (\rows -> Hspec.it (literal rows) $ do
      actual <- success (evaluate ("converse " ++ literal rows))
      expected <- success (evaluate (literal [(y,x) | (x,y) <- rows]))
      actual `Hspec.shouldBe` expected) finite

-- Compare eager unification with sequential concrete lookup. These patterns
-- deliberately reuse parameter spellings across independently scoped rules.
patternReferenceCases :: Hspec.Spec
patternReferenceCases = Hspec.describe "symbolic composition against concrete lookup" $ do
  let rules = ["{ ?x => [?x, ?x] }", "{ [?x, ?y] => [?y, ?x] }",
               "{ [?x, ?x] => ?x }", "{ ?x => 1 }", "{ 1 => 2; 2 => 3 }", "{ ?x => ?x }"]
      probes = ["1", "2", "[1, 1]", "[1, 2]", "[]", "[[1], [1]]"]
      eval expression = do
        program <- either (Left . Parser.renderError) Right (Parser.parseProgram "patterns" "holder = true")
        environment <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateProgram program)
        syntax <- either (Left . Parser.renderError) Right (Parser.parseExpression "patterns" expression)
        values <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateExpression environment syntax)
        pure (map Evaluator.renderValue values)
  mapM_ (\(f, g, x) -> Hspec.it (show (f, g, x)) $ do
    actual <- success (eval ("(" ++ f ++ " then " ++ g ++ ")(" ++ x ++ ")"))
    intermediates <- success (eval ("(" ++ f ++ ")(" ++ x ++ ")"))
    results <- traverse (\y -> success (eval ("(" ++ g ++ ")(" ++ y ++ ")"))) intermediates
    actual `Hspec.shouldBe` List.nub (List.sort (concat results)))
    [(f, g, x) | f <- rules, g <- rules, x <- probes]

-- A failed reference computation must fail the test, even if both sides fail.
success :: Either String a -> IO a
success result = case result of
  Right value -> pure value
  Left problem -> Hspec.expectationFailure problem >> fail "reference evaluation failed"

-- Injection makes allocation order and failure paths deterministic without IO.
freshCases :: Hspec.Spec
freshCases = Hspec.describe "fresh nominal tags" $ do
  let first = UUID.fromWords 0 0 0 1
      second = UUID.fromWords 0 0 0 2
      third = UUID.fromWords 0 0 0 3
      runFresh allocator supply source = State.runState (do
        case Parser.parseProgram "fresh.exfol" source of
          Left problem -> pure (Left (Parser.renderError problem))
          Right program -> do
            result <- Evaluator.evaluateProgramWith allocator program
            pure $ case result >>= \env -> Evaluator.lookupName env ["main"] of
              Left problem -> Left (Evaluator.renderError problem)
              Right values -> Right (map Evaluator.inspectValue values)) supply
  Hspec.it "allocates distinct identities across modules and preserves aliases" $ do
    let program = "A { tag = new } B { tag = new } alias = A.tag main = A.tag"
        (result, rest) = runFresh Fresh.fromList [first, second, third] program
    result `Hspec.shouldBe` Right [Evaluator.TagValue (Core.TagId first)]
    rest `Hspec.shouldBe` [third]
  Hspec.it "uses fresh tags as distinct table keys" $ do
    let program = "A { tag = new } B { tag = new } alias = A.tag f = { A.tag => 1; B.tag => 2 } main = f(alias)"
    fst (runFresh Fresh.fromList [first, second] program)
      `Hspec.shouldBe` Right [Evaluator.IntegerValue 1]
  Hspec.it "does not equate tags with their UUID text" $ do
    let program = "tag = new main = tag"
    let result = fst (runFresh Fresh.fromList [first] program)
    result `Hspec.shouldBe` Right [Evaluator.TagValue (Core.TagId first)]
    result `Hspec.shouldNotBe` Right [Evaluator.TextValue (UUID.toString first)]
  Hspec.it "fails on exhausted supplies with a source location" $ do
    let (result, rest) = runFresh Fresh.fromList [] "main = new"
    result `Hspec.shouldSatisfy` either
      (\message -> "fresh.exfol:1:8:" `List.isInfixOf` message && "UUID supply exhausted" `List.isInfixOf` message)
      (const False)
    rest `Hspec.shouldBe` []
  Hspec.it "rejects repeated UUIDs rather than silently merging fresh tags" $ do
    let (result, rest) = runFresh Fresh.fromList [first, first, second] "a = new main = new"
    result `Hspec.shouldSatisfy` either (List.isInfixOf "previously allocated identity") (const False)
    rest `Hspec.shouldBe` [second]
  Hspec.it "rotates a deterministic supply without reissuing an identity" $ do
    let (result, rest) = runFresh Fresh.rotating [first, second] "a = new main = new"
    result `Hspec.shouldBe` Right [Evaluator.TagValue (Core.TagId second)]
    rest `Hspec.shouldBe` [first, second]
    fst (runFresh Fresh.rotating [first] "a = new main = new")
      `Hspec.shouldSatisfy` either (List.isInfixOf "previously allocated identity") (const False)
  Hspec.it "reports injected allocator failures without falling back to entropy" $
    fst (runFresh (pure (Left "injected failure")) [] "main = new")
      `Hspec.shouldSatisfy` either (List.isInfixOf "injected failure") (const False)
  Hspec.it "does not allocate for aliases or lookups" $ do
    let program = "tag = new alias = tag f = { tag => tag } main = f(alias)"
    runFresh Fresh.fromList [first, second] program
      `Hspec.shouldBe` (Right [Evaluator.TagValue (Core.TagId first)], [second])
  Hspec.it "retains allocation history when evaluating further expressions" $ do
    let action = do
          program <- pure (Parser.parseProgram "fresh" "tag = new")
          case program of
            Left problem -> pure (Left (Parser.renderError problem))
            Right parsed -> do
              initial <- Evaluator.evaluateProgramWith Fresh.rotating parsed
              case (initial, Parser.parseExpression "expression" "new") of
                (Right env, Right expression) -> do
                  next <- Evaluator.evaluateExpressionWith Fresh.rotating env expression
                  case next of
                    Right (_, updated) -> do
                      repeated <- Evaluator.evaluateExpressionWith Fresh.rotating updated expression
                      pure (either (Left . Evaluator.renderError) (const (Right ())) repeated)
                    Left problem -> pure (Left (Evaluator.renderError problem))
                _ -> pure (Left "setup failed")
    State.evalState action [first, second]
      `Hspec.shouldSatisfy` either (List.isInfixOf "previously allocated identity") (const False)

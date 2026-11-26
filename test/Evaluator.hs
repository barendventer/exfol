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
  Hspec.it "unsupported constraints do not silently become lookup failure" $
    rejects "main = { ?x => 1 }" "Unsupported"
  Hspec.it "pure evaluation requires an explicit source for new" $ rejects "tag = new" "No UUID source supplied"
  freshCases
  Hspec.it "empty modules reserve their lexical name" $
    rejects "M {} M {} main = true" "Duplicate declaration"
  Hspec.it "source errors retain their location" $
    rejects "main = missing" "evaluation.exfol:1:"
  referenceCases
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

module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.UUID as UUID
import qualified Exfol.Evaluator as E
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as H

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

-- Tests use only the public API, so module extraction cannot satisfy them by
-- exposing constructors or testing an implementation against itself.
program :: String -> IO E.Environment
program source = checked (Parser.parseProgram "refactor" source) >>= checked . E.evaluateProgram

values :: E.Environment -> String -> IO [String]
values env name = map E.renderValue <$> checked (E.lookupName env [name])

inspect :: E.Environment -> String -> IO E.EvaluationOutcome
inspect env source = checked (Parser.parseExpression "query" source) >>= checked . E.evaluateExpressionOutcome env

base :: String
base = "seed = {0 => ?v} x = seed(0) alias = x choices = {1 => 10; 2 => 20} selected = choices(x) "

withTags :: String -> [UUID.UUID] -> IO (Either E.EvaluationError E.Environment, [UUID.UUID])
withTags source tags = do
  ast <- checked (Parser.parseProgram "effects" source)
  pure (State.runState (E.evaluateProgramWith Fresh.fromList ast) tags)

main :: IO ()
main = H.hspec $ H.describe "Evaluator extraction contract" $ do
  H.it "does not replay assertion effects during final refinement checks" $ do
    let tag = UUID.fromWords 0 0 0 1
        spare = UUID.fromWords 0 0 0 2
    (result,rest) <- withTags (base ++ "discard = {?v => true} assert discard(new) == true two = {2 => true} ok = two(x) main = selected") [tag,spare]
    rest `H.shouldBe` [spare]
    env <- checked result
    values env "main" `H.shouldReturn` ["20"]
  H.it "allocates distinct tuple and relation-row occurrences once across contexts" $ do
    let tags = [UUID.fromWords 0 0 0 n | n <- [1..5]]
    (result,rest) <- withTags (base ++ "payload = [new, {new => new; 0 => new}] main = payload") tags
    rest `H.shouldBe` [last tags]
    env <- checked result
    values env "main" `H.shouldReturn`
      ["[tag \"00000000-0000-0000-0000-000000000001\", { 0 => tag \"00000000-0000-0000-0000-000000000004\"; tag \"00000000-0000-0000-0000-000000000002\" => tag \"00000000-0000-0000-0000-000000000003\" }]"]
  H.it "keeps assertion operands separate in the allocation cache" $ do
    let tags = [UUID.fromWords 0 0 0 n | n <- [1..3]]
    (result,rest) <- withTags "discard = {?v => true} assert discard(new) == discard(new) main = true" tags
    rest `H.shouldBe` [last tags]
    env <- checked result
    values env "main" `H.shouldReturn` ["true"]
  H.it "retains source-binding operand effects once before rejecting stopped work" $ do
    let tags = [UUID.fromWords 0 0 0 n | n <- [1..2]]
    (result,rest) <- withTags (base ++ "y = seed(0) bad = [y(0), new]") tags
    rest `H.shouldBe` [last tags]
    case result of
      Left problem -> E.renderError problem `H.shouldContain` "symbolic target"
      Right _ -> H.expectationFailure "Stopped required definition was accepted"
  H.it "retains strict query short-circuiting before later effects" $ do
    env <- program "f = {0 => ?v} x = f(0)"
    query <- checked (Parser.parseExpression "query" "[x(0), new]")
    let tags = [UUID.fromWords 0 0 0 1]
        (result,rest) = State.runState (E.evaluateExpressionWith Fresh.fromList env query) tags
    rest `H.shouldBe` tags
    case result of
      Left problem -> E.renderError problem `H.shouldContain` "symbolic target"
      Right _ -> H.expectationFailure "Strict query accepted stopped work"
  H.it "preserves namespace lookup and cross-namespace alias correlations" $ do
    env <- program (base ++ "A { saved = alias; one = 1 } B { one = 2; accept = {2 => true}; ok = accept(A.saved) } main = [A.one, B.one, x, selected]")
    values env "main" `H.shouldReturn` ["[1, 2, 2, 20]"]
  H.it "checks saved assertions inside namespaces against final contexts" $ do
    ast <- checked (Parser.parseProgram "refactor" (base ++ "A { both = {0 => 10; 0 => 20}; assert selected == both(0) } two = {2 => true} ok = two(x)"))
    case E.evaluateProgram ast of
      Left problem -> E.renderError problem `H.shouldContain` "after binding refinement"
      Right _ -> H.expectationFailure "Later refinement invalidated an accepted assertion"
  H.it "keeps correlated alternatives through negative and positive requirements" $ do
    env <- program (base ++ "one = {1 => true} outside = (unless one)(alias) main = [x, selected, outside]")
    values env "main" `H.shouldReturn` ["[2, 20, 2]"]
  H.it "preserves returned false and empty values under cofinite composition" $ do
    env <- program "yes = {?v => ?v} override = {1 => false; 2 => {}} r = override else yes back = converse r main = [r(1), r(2), r(3), back(false)]"
    values env "main" `H.shouldReturn` ["[false, {}, 3, false]", "[false, {}, 3, 1]"]
  H.it "keeps relation-valued finite keys and results through reversal" $ do
    env <- program "r = {{1 => 2} => {3 => 4}} main = (converse r)({3 => 4})"
    values env "main" `H.shouldReturn` ["{ 1 => 2 }"]
  H.it "keeps an excluded input distinct from a returned empty relation" $ do
    env <- program "r = {1 => {}} negative = unless r"
    failed <- inspect env "negative(1)"
    E.outcomeExistence failed `H.shouldBe` E.CertainlyEmpty
    returned <- inspect env "r(1)"
    case E.inspectOutcome returned of
      E.CompleteResults outputs -> map E.renderValue (NonEmpty.toList outputs) `H.shouldBe` ["{}"]
      other -> H.expectationFailure (show other)
  H.it "does not strip negative restrictions from a named symbolic value" $ do
    env <- program "seed = {0 => ?v} x = seed(0) one = {1 => true} outside = (unless one)(x)"
    result <- inspect env "[outside, x]"
    case E.inspectOutcome result of
      E.ConstrainedResults [] outputs [] -> do
        let views = map E.inspectConstrained (NonEmpty.toList outputs)
        map (E.renderValue . E.constrainedValue) views `H.shouldBe` ["[?v0 (unrestricted), ?v0 (unrestricted)]"]
        map (length . E.constrainedDisequalities) views `H.shouldBe` [1]
      other -> H.expectationFailure (show other)
    values env "one" `H.shouldReturn` ["{ 1 => true }"]
  H.it "inspection neither mutates the module context nor retries a residual" $ do
    env <- program "seed = {0 => ?v} x = seed(0) one = {1 => true}"
    pending <- inspect env "x(1)"
    _ <- inspect env "one(x)"
    again <- inspect env "x(1)"
    E.equalOutcomeRepresentations pending again `H.shouldBe` True
    values env "x" `H.shouldReturn` ["?v0 (unrestricted)"]
  H.it "threads allocation state through residual snapshots and subsequent calls" $ do
    env <- program "seed = {0 => ?v} x = seed(0)"
    first <- checked (Parser.parseExpression "query" "seed(0)(1)")
    (_,after) <- checked (State.evalState (E.evaluateExpressionOutcomeWith Fresh.fromList env first) [])
    next <- checked (Parser.parseExpression "query" "seed(0)")
    (result,_) <- checked (State.evalState (E.evaluateExpressionOutcomeWith Fresh.fromList after next) [])
    case E.inspectOutcome result of
      E.CompleteResults outputs -> map E.renderValue (NonEmpty.toList outputs) `H.shouldBe` ["?v2 (unrestricted)"]
      other -> H.expectationFailure (show other)

  H.it "resumes resolved operands without replaying their fresh allocation" $ do
    env <- program "f = {0=>?v} x = f(0)"
    query <- checked (Parser.parseExpression "query" "[new, x(1)]")
    let tag = UUID.fromWords 0 0 0 1
        (result,remaining) = State.runState (E.evaluateExpressionOutcomeWith Fresh.fromList env query) [tag]
    remaining `H.shouldBe` []
    (outcome,_) <- checked result
    case E.inspectOutcome outcome of
      E.IncompleteResults _ work -> do
        assignment <- checked (Parser.parseExpression "assignment" "{1=>5}")
        resumed <- checked (E.resumeResidual (NonEmpty.head work) [(0,assignment)])
        case E.inspectOutcome resumed of
          E.ConstrainedResults _ answers [] -> map (E.renderValue . E.constrainedValue . E.inspectConstrained) (NonEmpty.toList answers)
            `H.shouldBe` ["[tag \"00000000-0000-0000-0000-000000000001\", 5]"]
          other -> H.expectationFailure (show other)
      other -> H.expectationFailure (show other)

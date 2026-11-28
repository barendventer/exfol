-- | Executable acceptance examples for closure over relation values. Missing
-- functionality is an ordinary failed expectation, never pending or an expected
-- Unsupported error. This suite checks the supported higher-order slice.
module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.UUID as UUID
import qualified Data.List.NonEmpty as NonEmpty
import qualified Exfol.Evaluator as Evaluator
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as Hspec

main :: IO ()
main = Hspec.hspec $ do
  Hspec.describe "Higher-order association requirements" $ mapM_ example examples
  Hspec.describe "Combined higher-order programs" $ do
    Hspec.it "infers a common agreeing input without claiming relation equality" $ do
      source <- readFile "examples/higher-order.exfol"
      let evaluated = do
            program <- either (Left . Parser.renderError) Right (Parser.parseProgram "higher-order" source)
            env <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateProgram program)
            query <- either (Left . Parser.renderError) Right (Parser.parseExpression "query" "[concordantAt([left,right,unknown]), unknown]")
            result <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateExpressionOutcome env query)
            Right (case Evaluator.inspectOutcome result of
              Evaluator.ConstrainedResults known branches [] -> map Evaluator.renderValue known ++ map (Evaluator.renderValue . Evaluator.constrainedValue . Evaluator.inspectConstrained) (NonEmpty.toList branches)
              Evaluator.CompleteResults values -> map Evaluator.renderValue (NonEmpty.toList values)
              _ -> [Evaluator.renderOutcome result])
      evaluated `Hspec.shouldBe` Right ["[{ ?x => ?x }, 1]"]
  Hspec.describe "Shared fan-out input constraints" $ do
    Hspec.it "preserves correlation between both observations and their free input" $ do
      source <- readFile "examples/relational-wiring.exfol"
      program <- either (fail . Parser.renderError) pure (Parser.parseProgram "wiring" source)
      env <- either (fail . Evaluator.renderError) pure (Evaluator.evaluateProgram program)
      expression <- either (fail . Parser.renderError) pure (Parser.parseExpression "query" "[observe(unknown),unknown]")
      result <- either (fail . Evaluator.renderError) pure (Evaluator.evaluateExpressionOutcome env expression)
      case Evaluator.inspectOutcome result of
        Evaluator.ConstrainedResults [] branches [] ->
          map (Evaluator.renderValue . Evaluator.constrainedValue . Evaluator.inspectConstrained) (NonEmpty.toList branches)
            `Hspec.shouldMatchList` ["[[\"blue\", 10], 1]","[[\"red\", 10], 1]","[[\"green\", 20], 2]"]
        _ -> Hspec.expectationFailure (Evaluator.renderOutcome result)
  Hspec.describe "Pointwise agreement requirements" $ do
    mapM_ pointwise
      [ ("agreeAt([first, second, 1])", ["{ ?x => ?x }"])
      , ("agreeAt([first, second, 2])", [])
      , ("agreeAt([first, second, 3])", [])
      , ("agreeAt([first, first, 2])", ["{ ?x => ?x }"])
      ]

examples :: [(String, String)]
examples =
  [ ("relational-wiring", "fixed-arity fan-out, product and correlated composition")
  , ("keys-after-transforms", "matches kind domains and alpha-renamed builders as literal keys after transformations")
  , ("transport-kind-and-builder", "transports kind domains and operation builders as opaque higher-order data")
  , ("all-value-positions", "all value positions")
  , ("relation-results", "relation results")
  , ("singleton-associations", "singleton associations")
  , ("extensional-relation-key", "extensional relation key")
  , ("identity-key-alpha", "identity key alpha")
  , ("symbolic-relation-key", "symbolic relation key")
  , ("symbolic-key-alpha", "symbolic key alpha")
  , ("symbolic-relation-result", "symbolic relation result")
  , ("symbolic-relation-both-sides", "symbolic relation both sides")
  , ("identity-preserves-symbolic", "identity preserves symbolic")
  , ("apply", "apply")
  , ("apply-multivalued", "apply multivalued")
  , ("apply-empty-result", "apply empty result")
  , ("constant-capture", "constant capture")
  , ("independent-captures", "independent captures")
  , ("lexical-capture", "lexical capture")
  , ("compose", "compose")
  , ("compose-multivalued", "compose multivalued")
  , ("map-outputs", "map outputs")
  , ("map-outputs-deduplication", "map outputs deduplication")
  , ("pointwise-agreement", "pointwise agreement returns yes as a relation value")
  ]

example :: (String, String) -> Hspec.Spec
example (name, description) = Hspec.it description $ do
  let path = "test/higher-order/" ++ name
  source <- readFile (path ++ ".exfol")
  expected <- lines <$> readFile (path ++ ".stdout")
  case Parser.parseProgram (path ++ ".exfol") source of
    Left problem -> Hspec.expectationFailure (Parser.renderError problem)
    Right program -> do
      -- Nominal tags are deterministic here; printed results do not expose UUIDs.
      let supply = [UUID.fromWords 0 0 0 n | n <- [1 .. 8]]
          evaluated = State.evalState
            (Evaluator.evaluateProgramWith Fresh.fromList program) supply
          actual = case evaluated >>= \environment -> Evaluator.lookupName environment ["main"] of
            Left problem -> Left (Evaluator.renderError problem)
            Right values -> Right (map Evaluator.renderValue values)
      actual `Hspec.shouldBe` Right expected

-- Query without a source binding so failed agreement is observed as no outputs,
-- rather than misrepresented as an empty relation value or accepted definition.
pointwise :: (String, [String]) -> Hspec.Spec
pointwise (query, expected) = Hspec.it query $ do
  source <- readFile "test/higher-order/pointwise-agreement.exfol"
  let evaluated = do
        program <- either (Left . Parser.renderError) Right (Parser.parseProgram "pointwise.exfol" source)
        environment <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateProgram program)
        expression <- either (Left . Parser.renderError) Right (Parser.parseExpression "query.exfol" query)
        values <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateExpression environment expression)
        pure (map Evaluator.renderValue values)
  evaluated `Hspec.shouldBe` Right expected

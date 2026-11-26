-- | Executable acceptance examples for closure over relation values. Missing
-- functionality is an ordinary failed expectation, never pending or an expected
-- Unsupported error. Keep this suite separate so its deliberate red status is
-- visible without obscuring regressions in the implemented evaluator fragment.
module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.UUID as UUID
import qualified Exfol.Evaluator as Evaluator
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as Hspec

main :: IO ()
main = Hspec.hspec $ Hspec.describe "Higher-order association requirements" $
  mapM_ example examples

examples :: [(String, String)]
examples =
  [ ("all-value-positions", "all value positions")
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

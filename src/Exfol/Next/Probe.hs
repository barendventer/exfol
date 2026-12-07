{-# LANGUAGE GADTs #-}

-- | Pure, versioned agent-facing inspection. This module never runs an effect
-- handler. Refused work is distinct from a successful query with no outputs.
module Exfol.Next.Probe (Result (..), Output (..), probe, probeWith, renderJSON) where

import qualified Data.Char as Char
import qualified Data.List as List
import qualified Data.Functor.Identity as Identity
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Next.Evaluation as Evaluation
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Syntax as Syntax
import qualified Numeric

-- | A rendered value or saved computation may lack a usable scoped representation.
data Output where
  Reusable :: String -> Output
  Unavailable :: String -> Output
  deriving (Eq, Show)

data Result where
  Success :: [Output] -> Result
  Constrained :: [Output] -> Result
  Stopped :: Output -> String -> Result
  Partial :: [Output] -> Output -> String -> Result
  NoOutputs :: Result
  ParseError :: String -> String -> Result
  InputError :: String -> Result
  Refused :: String -> Result
  deriving (Eq, Show)

-- | Parse source and query independently, then evaluate in source lexical scope.
-- Annotations retain their advisory meaning; this probe does not execute checks.
--
-- >>> probe "example" "x = {};" "x"
-- Success [Reusable "{}"]
-- >>> probe "example" "" "...{}"
-- NoOutputs
-- >>> case probe "example" "f = free;" "f(5)" of Stopped (Reusable _) _ -> True; _ -> False
-- True
probe :: FilePath -> String -> String -> Result
probe path source query = Identity.runIdentity (probeWith Fresh.unavailable path source query)

-- | Inject construction-time nominal allocation without installing external
-- execution handlers. Reusable sources refer to the original extraction scope.
probeWith :: Monad m => Fresh.Source m -> FilePath -> String -> String -> m Result
probeWith allocator path source query = case Parser.parseProgram path source of
  Left problem -> pure (ParseError "source" (show problem))
  Right program -> case Parser.parseExpression (path ++ ":query") query of
    Left problem -> pure (ParseError "query" (show problem))
    Right expression -> do
      result <- Evaluation.inspectValuesWith allocator program expression
      pure $ case result of
        Left problem -> Refused problem
        Right (bindings, Evaluation.StoppedInspection saved) -> Stopped
          (case Evaluation.reconstructLookupIn bindings saved of
            Left problem -> Unavailable problem
            Right sourceExpression -> Reusable (Syntax.renderExpression sourceExpression))
          "application of an unresolved logical variable remains unresolved"
        Right (bindings, Evaluation.MixedInspection values saved) -> Partial
          (if any Evaluation.hasLogicalContext values then [case Evaluation.reconstructValuesIn bindings values of
              Left problem -> Unavailable problem
              Right sourceExpression -> Reusable (Syntax.renderExpression sourceExpression)]
            else map (reconstruct bindings) values)
          (case Evaluation.reconstructLookupIn bindings saved of
            Left problem -> Unavailable problem
            Right sourceExpression -> Reusable (Syntax.renderExpression sourceExpression))
          "some alternatives remain unresolved; the residual retains the whole expression"
        Right (_, Evaluation.CompleteInspection []) -> NoOutputs
        Right (bindings, Evaluation.CompleteInspection values)
          | any Evaluation.hasLogicalContext values -> Constrained [case Evaluation.reconstructValuesIn bindings values of
              Left problem -> Unavailable problem
              Right sourceExpression -> Reusable (Syntax.renderExpression sourceExpression)]
          | otherwise -> Success (map (reconstruct bindings) values)
  where
    reconstruct bindings value = case Evaluation.reconstructValueIn bindings value of
      Left problem -> Unavailable problem
      Right expression -> Reusable (Syntax.renderExpression expression)

-- | Protocol version 1. An unavailable representation is never a residual source
-- claim. Stopped work has a separate residual field and no successful values.
-- Refusals do not expose partially completed alternatives.
renderJSON :: Result -> String
renderJSON result = "{\"protocol\":\"exfol.probe\",\"version\":1,\"annotations\":\"unexecuted\"," ++ body ++ "}"
  where
    body = case result of
      Stopped residual message -> "\"status\":\"stopped\",\"values\":[],\"residual\":" ++ output residual ++ ",\"message\":" ++ string message
      Partial values residual message -> "\"status\":\"partial\",\"values\":[" ++ List.intercalate "," (map output values) ++ "]"
        ++ ",\"residual\":" ++ output residual ++ ",\"message\":" ++ string message
      Constrained outputs -> "\"status\":\"constrained\",\"values\":[" ++ List.intercalate "," (map output outputs) ++ "]"
      Success outputs -> "\"status\":\"success\",\"values\":[" ++ List.intercalate "," (map output outputs) ++ "]"
      NoOutputs -> "\"status\":\"no_outputs\",\"values\":[]"
      ParseError stage message -> "\"status\":\"parse_error\",\"stage\":" ++ string stage ++ ",\"message\":" ++ string message
      InputError message -> "\"status\":\"input_error\",\"message\":" ++ string message
      Refused message -> "\"status\":\"refused\",\"message\":" ++ string message
    output (Reusable source) = "{\"reconstruction\":\"available\",\"source\":" ++ string source ++ "}"
    output (Unavailable message) = "{\"reconstruction\":\"unavailable\",\"message\":" ++ string message ++ "}"

-- JSON escapes differ from Haskell string escapes (notably control characters).
string :: String -> String
string text = "\"" ++ concatMap escape text ++ "\""
  where
    escape '"' = "\\\""
    escape '\\' = "\\\\"
    escape character
      | Char.ord character < 32 = let digits = Numeric.showHex (Char.ord character) ""
        in "\\u" ++ replicate (4 - length digits) '0' ++ digits
      | otherwise = [character]

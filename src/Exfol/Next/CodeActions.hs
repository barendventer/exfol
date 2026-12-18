-- | Pure source-location core reduction through the shared evaluator. Parser
-- frames retain lexical scope; replacement reconstruction references existing
-- logical and nominal identities instead of creating independent variables.
module Exfol.Next.CodeActions (Action (..), Report (..), codeActionsAt, codeActionsAtWith, unavailable, renderJSON) where

import qualified Data.Char as Char
import qualified Data.Functor.Identity as Identity
import qualified Data.List as List
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Next.Evaluation as Evaluation
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Format as Format
import qualified Exfol.Next.Syntax as Syntax
import qualified Numeric

data Action = Action
  { replacement :: Maybe String
  , status :: String
  , targetRange :: Maybe Parser.SourceRange
  } deriving (Eq, Show)

data Report = Report
  { actions :: [Action]
  , reason :: Maybe String
  } deriving (Eq, Show)

unavailable :: String -> Report
unavailable message = Report [] (Just message)

codeActionsAt :: Probe.Options -> FilePath -> String -> String -> Int -> Int -> Report
codeActionsAt options path source query start end = Identity.runIdentity
  (codeActionsAtWith Fresh.unavailable options path source query start end)

-- | The source and offsets identify the exact occurrence, including its lexical
-- binders. No enclosing binding is used as an alias for the result being edited.
-- A non-edit row is an explicit core result, never a proof of normality inferred
-- from an unsupported operation or exhausted budget.
codeActionsAtWith :: Monad m => Fresh.Source m -> Probe.Options -> FilePath -> String -> String -> Int -> Int -> m Report
codeActionsAtWith allocator options path source query start end
  | start < 0 || end < start || end > length source = pure (unavailable "Selection offsets are outside the source buffer.")
  | take (end - start) (drop start source) /= query = pure (unavailable "Selection no longer matches the source buffer.")
  | otherwise = case Parser.bindingExpressionRange path source start end of
      Left problem -> pure (unavailable (show problem))
      Right binding -> do
        let target = maybe (Parser.SourceRange start end) id binding
            left = Parser.rangeStart target
            right = Parser.rangeEnd target
        case Parser.selectionContextAt path source left right of
          Left problem -> pure (unavailable (show problem))
          Right Nothing -> pure $ case Parser.parseProgramRanges path source of
            Right ranges | target `elem` ranges -> Report
              [Action Nothing "stopped" (Just target)]
              (Just "Core reduction at this source position is not implemented yet.")
            _ -> unavailable "Select a complete expression, or use Expand selection to expression."
          Right (Just context) -> do
            let expression = Parser.contextExpression context
                row state output message = Report [Action output state (Just target)] (Just message)
                unchanged = row "unchanged" Nothing "No further core reduction."
                settings = Evaluation.defaultInspectionOptions
                  { Evaluation.reductionLimit = Probe.reductionLimit options
                  , Evaluation.diagnosticLimit = Probe.diagnosticLimit options
                  , Evaluation.diagnosticFrameLimit = Probe.diagnosticFrameLimit options
                  , Evaluation.diagnosticTraversalLimit = Probe.diagnosticTraversalLimit options
                  , Evaluation.traceRefutations = Probe.traceRefutations options }
            case expression of
              Syntax.Number _ -> pure unchanged
              Syntax.Text _ -> pure unchanged
              Syntax.Quote _ -> pure (row "unchanged" Nothing "Quotation is literal data; core reduction leaves it opaque.")
              Syntax.New -> pure unchanged
              Syntax.Free -> pure unchanged
              _ -> do
                reduced <- Evaluation.reduceSelectionWith allocator settings (Parser.contextFrames context) expression
                pure (case reduced of
                  Left problem -> row "stopped" Nothing (Evaluation.failureMessage problem)
                  Right (output, complete)
                    | output == expression && complete -> unchanged
                    | output == expression -> row "stopped" Nothing "Core reduction retains unresolved work in the original expression."
                    | otherwise -> row (if complete then "complete" else "partial")
                        (Just ("(" ++ Format.formatExpression output ++ ")"))
                        (if complete then "Core reduction is complete." else "Core reduction retains the full unresolved computation."))

renderJSON :: Report -> String
renderJSON report = "{\"protocol\":\"exfol.code-actions\",\"version\":1,\"status\":"
  ++ quote overall
  ++ ",\"reason\":" ++ maybe "null" quote (reason report)
  ++ ",\"summary\":" ++ maybe "null" quote (reason report)
  ++ ",\"actions\":[" ++ List.intercalate "," (map renderAction (actions report)) ++ "]}"
  where
    overall = case actions report of
      [] -> "unavailable"
      first:_ | replacement first == Nothing -> status first
      _ -> "available"
    renderAction action = "{\"id\":\"replace-partial-evaluation\",\"category\":"
      ++ quote (case replacement action of Nothing -> "evaluation"; Just _ -> "equivalent-replacement")
      ++ ",\"title\":\"Reduce with core\",\"replacement\":"
      ++ maybe "null" quote (replacement action) ++ ",\"status\":" ++ quote (status action)
      ++ maybe "" (\range -> ",\"targetStart\":" ++ show (Parser.rangeStart range)
        ++ ",\"targetEnd\":" ++ show (Parser.rangeEnd range)) (targetRange action)
      ++ ",\"reason\":" ++ maybe "null" quote (reason report) ++ "}"

quote :: String -> String
quote value = '"' : concatMap escape value ++ "\""
  where
    escape '"' = "\\\""
    escape '\\' = "\\\\"
    escape character | Char.ord character < 32 = "\\u" ++ replicate (4 - length digits) '0' ++ digits
      where digits = Numeric.showHex (Char.ord character) ""
    escape character = [character]

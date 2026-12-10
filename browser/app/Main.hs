{-# LANGUAGE ForeignFunctionInterface #-}

-- | Small WASI command adapter. Source, query, and mode arrive in argv/files;
-- all language behavior comes from the same modules as the native CLI.
module Main (main) where

import qualified Data.Bits as Bits
import qualified Data.Char as Char
import qualified Data.Map.Strict as Map
import qualified Exfol.ModuleArtifact as Artifact
import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.UUID.Types as UUID
import qualified Data.Word as Word
import qualified Exfol.Evaluator as Evaluator
import qualified Exfol.Syntax as Syntax
import qualified Exfol.Parser as Parser
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Next.Probe as NextProbe
import qualified Foreign.C.Types as C
import qualified Foreign.Marshal.Array as Array
import Foreign.Ptr (Ptr)
import qualified Text.Read as Read
import qualified System.Environment as Environment
import qualified System.IO as IO

foreign import ccall unsafe "exfol_random" hostRandom :: Ptr Word.Word8 -> IO C.CInt

-- | One terminating entropy request. Set RFC 4122 UUIDv4 version/variant bits;
-- the evaluator still verifies that no identity has been reused in the session.
fresh :: Fresh.Source IO
fresh = Array.allocaArray 16 $ \buffer -> do
  status <- hostRandom buffer
  if status /= 0 then pure (Left "Browser cryptographic entropy unavailable") else do
    bytes <- Array.peekArray 16 buffer
    let word = foldl (\a b -> Bits.shiftL a 8 Bits..|. fromIntegral b) 0
        chunks [] = []
        chunks xs = let (a, b) = splitAt 4 xs in word a : chunks b
    pure $ case chunks bytes of
      [a,b,c,d] -> Right (UUID.fromWords a ((b Bits..&. 0xffff0fff) Bits..|. 0x4000)
                         ((c Bits..&. 0x3fffffff) Bits..|. 0x80000000) d)
      _ -> Left "Invalid entropy buffer"

main :: IO ()
main = do
  IO.hSetEncoding IO.stdout IO.utf8
  args <- Environment.getArgs
  case args of
    "next-probe-limit":count:query:dependencyArguments -> case Read.readMaybe count of
      Just limit | limit >= 0 && limit <= 2000000000 -> runNextProbe (NextProbe.defaultOptions { NextProbe.reductionLimit = limit }) query dependencyArguments
      _ -> putStrLn (NextProbe.renderReportJSON (NextProbe.Report
        (NextProbe.InputError "invalid reduction limit") [] False (Just NextProbe.InvalidInput) NextProbe.defaultOptions Nothing))
    "next-probe":query:dependencyArguments -> runNextProbe NextProbe.defaultOptions query dependencyArguments
    mode:query:dependencyArguments -> do
      source <- readFile "/program.exfol"
      case Parser.parseProgram "playground.exfol" source of
        Left problem -> emitError (Parser.renderError problem)
        Right program -> do
          dependencies <- loadDependencies dependencyArguments
          evaluated <- case dependencies of
            Left problem -> pure (Left (Evaluator.EvaluationError
              (Syntax.Span "<modules>" (Syntax.Position 1 1) (Syntax.Position 1 1)) problem))
            Right modules -> Evaluator.evaluateProgramWithModules modules fresh program
          case evaluated of
            Left problem -> emitError (Evaluator.renderError problem)
            Right environment -> if mode == "check"
              then putStrLn (object [("kind", string "checked"), ("output", string "Definitions and assertions checked.")])
              else case Parser.parseExpression "query" query of
                Left problem -> emitError (Parser.renderError problem)
                Right expression -> do
                  result <- Evaluator.evaluateExpressionOutcomeWith fresh environment expression
                  case result of
                    Left problem -> emitError (Evaluator.renderError problem)
                    Right (outcome, _) -> emitOutcome outcome
    _ -> emitError "Expected inspect/check mode and a query, or next-probe and a query"

runNextProbe :: NextProbe.Options -> String -> [String] -> IO ()
runNextProbe options query dependencies =
  if null dependencies then do
    source <- readFile "/program.exfol"
    result <- NextProbe.probeReportWith fresh options "playground.exfol" source query
    putStrLn (NextProbe.renderReportJSON result)
  else putStrLn (NextProbe.renderReportJSON (NextProbe.Report (NextProbe.InputError
    "Legacy module artifacts cannot be used by the next-version probe.") [] False (Just NextProbe.InvalidInput) NextProbe.defaultOptions Nothing))

-- Artifacts are passed in the per-request WASI filesystem. Dependency source is
-- never evaluated. The host controls these paths, not Exfol import declarations.
loadDependencies :: [String] -> IO (Either String (Map.Map FilePath Artifact.ModuleArtifact))
loadDependencies = fmap (fmap Map.fromList) . pairs
  where
    pairs [] = pure (Right [])
    pairs (name:path:rest) = do
      text <- readFile path
      remaining <- pairs rest
      pure $ do
        artifact <- Artifact.decodeModule text
        entries <- remaining
        pure ((name,artifact):entries)
    pairs _ = pure (Left "Invalid module artifact arguments")

emitError :: String -> IO ()
emitError message = putStrLn (object [("kind", string "error"), ("output", string message)])

emitOutcome :: Evaluator.EvaluationOutcome -> IO ()
emitOutcome outcome = putStrLn $ object
  [("kind", string kind), ("existence", string existence), ("output", string (Evaluator.renderOutcome outcome))
   ,("source", either (const "null") string (Evaluator.renderSourceOutcome outcome))
   ,("sources", either (const "null") (array . map string) (Evaluator.renderSourceBranches outcome))
   ,("values", array (map value values)), ("constrained", array (map constrainedResult constrained)), ("eliminated", array (map (string . show) (Evaluator.outcomeDiagnostics outcome))), ("residuals", array (map residual pending))]
  where
    (kind, values, constrained, pending) = case Evaluator.inspectOutcome outcome of
      Evaluator.ProvedFailure -> ("failure", [], [], [])
      Evaluator.CompleteResults results -> ("complete", NonEmpty.toList results, [], [])
      Evaluator.IncompleteResults known work -> ("incomplete", known, [], NonEmpty.toList work)
      Evaluator.ConstrainedResults known results work -> ("constrained", known, NonEmpty.toList results, work)
    existence = case Evaluator.outcomeExistence outcome of
      Evaluator.CertainlyEmpty -> "certainly empty"
      Evaluator.CertainlyNonempty -> "certainly nonempty"
      Evaluator.ExistenceUndetermined -> "undetermined"

value :: Evaluator.Value -> String
value result = object [("display", string (Evaluator.renderValue result)), ("structure", string (show (Evaluator.inspectValue result)))]

constrainedResult :: Evaluator.ConstrainedResult -> String
constrainedResult result = let view = Evaluator.inspectConstrained result in object
  [("value", object
    [("display", string (Evaluator.renderConstrainedValue result))
    ,("structure", string (show (Evaluator.inspectValue (Evaluator.constrainedValue view))))])
  ,("constraints", string (refinementsText (Evaluator.constrainedRefinements view) (Evaluator.constrainedDisequalities view) (Evaluator.constrainedKinds view) (Evaluator.constrainedProperties view)))]

refinementsText :: [(Int, Evaluator.Value)] -> [(Evaluator.Value,Evaluator.Value)] -> [(Evaluator.Value,[Syntax.ValueKind])] -> [(Evaluator.Value,Syntax.RelationProperty)] -> String
refinementsText bindings exclusions kinds properties = List.intercalate ", "
  (["?v" ++ show identifier ++ " = " ++ term result | (identifier,result) <- bindings]
    ++ [term x ++ " != " ++ term y | (x,y) <- exclusions]
    ++ [term subject ++ " has kinds " ++ show ks | (subject,ks) <- kinds]
    ++ [term subject ++ " has property " ++ show property | (subject,property) <- properties])
  where
    term value' = case Evaluator.inspectValue value' of
      Evaluator.LogicalVariable n -> "?v" ++ show n
      Evaluator.TupleValues xs -> "[" ++ List.intercalate ", " (map term xs) ++ "]"
      _ -> Evaluator.renderValue value'

residual :: Evaluator.Residual -> String
residual pending = let view = Evaluator.inspectResidual pending in object
  [("computation", string (show (Evaluator.residualComputation view)))
  ,("context", string (contextText (Evaluator.residualContext view)))
  ,("diagnostics", array (map (string . diagnosticText) (Evaluator.residualDiagnostics view)))]

contextText :: Evaluator.ResidualContextView -> String
contextText (Evaluator.RefinedVariables _ bindings exclusions kinds properties) = refinementsText bindings exclusions kinds properties
contextText (Evaluator.UnrestrictedVariables identifiers) =
  "Unrestricted: " ++ List.intercalate ", " ["?v" ++ show identifier | identifier <- identifiers]

diagnosticText :: Evaluator.StopDiagnostic -> String
diagnosticText (Evaluator.StopDiagnostic location message) =
  Evaluator.renderError (Evaluator.EvaluationError location message)

-- JSON boundary only; never interpret rendered Exfol as JSON or HTML.
object :: [(String, String)] -> String
object fields = "{" ++ List.intercalate "," [string key ++ ":" ++ val | (key, val) <- fields] ++ "}"

array :: [String] -> String
array xs = "[" ++ List.intercalate "," xs ++ "]"

string :: String -> String
string xs = '"' : concatMap escape xs ++ "\""
  where
    escape '"' = "\\\""
    escape '\\' = "\\\\"
    escape c | Char.ord c < 32 = "\\u00" ++ [hex (Char.ord c `div` 16), hex (Char.ord c `mod` 16)]
             | otherwise = [c]
    hex n = "0123456789abcdef" !! n

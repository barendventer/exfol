-- | Application acceptance: all transitions and searches are authored in Exfol.
-- Haskell supplies fixed observations and expected data, never a puzzle solver.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Data.List as List
import qualified System.Environment as Environment
import qualified System.Exit as Exit
import qualified System.Process as Process
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Probe as Probe
import Test.Hspec (Spec, describe, hspec, it, expectationFailure)

main :: IO ()
main = do
  arguments <- Environment.getArgs
  case arguments of
    ["--probe-case", file, query, expected] -> do
      outcome <- Exception.try (checkDirect file query expected) :: IO (Either Exception.SomeException ())
      case outcome of
        Right () -> pure ()
        Left problem -> putStrLn (take 1200 (Exception.displayException problem)) >> Exit.exitFailure
    _ -> specifications

specifications :: IO ()
specifications = hspec $ do
  describe "farmer example source" $
    mapM_ (\file -> it ("parses " ++ file) $ do
      source <- readFile file
      either (expectationFailure . show) (const (pure ())) (Parser.parseProgram file source)) files
  describe "crossing-level farmer puzzle" $ do
    checks crossings
      [ ("begins with everyone east", "view startingMap", "[\"east\",\"east\",\"east\",\"east\"]")
      , ("carries the goat west", "view (interpretMove \"goat\" startingMap)", "[\"west\",\"east\",\"west\",\"east\"]")
      , ("rejects abandoning the goat with cabbage", "interpretMove \"wolf\" startingMap", "...{}")
      , ("rejects abandoning the wolf with goat", "interpretMove \"cabbage\" startingMap", "...{}")
      , ("rejects an unsafe empty crossing", "interpretMove \"farmer\" startingMap", "...{}")
      , ("rejects a missing field instead of producing a partial update", "interpretMove \"goat\" {\"farmer\"=>\"east\";\"goat\"=>\"east\";\"wolf\"=>\"east\"}", "...{}")
      , ("checks the published crossing witness", "view (witness {})", "[\"west\",\"west\",\"west\",\"west\"]")
      , ("rejects unknown cargo names", "interpretMove \"stone\" startingMap", "...{}")
      , ("rejects carrying cargo from the opposite shore", "interpretMove \"wolf\" (interpretMove \"goat\" startingMap)", "...{}")
      , ("allows a predator with prey on the attended shore", "allowedMap {\"farmer\"=>\"west\";\"wolf\"=>\"west\";\"goat\"=>\"west\";\"cabbage\"=>\"east\"}", "{}")
      , ("rejects the same predator and prey when unattended", "allowedMap {\"farmer\"=>\"east\";\"wolf\"=>\"west\";\"goat\"=>\"west\";\"cabbage\"=>\"east\"}", "...{}")
      , ("replays the seven-crossing witness", "view (" ++ moves ["goat","farmer","wolf","goat","cabbage","farmer","goat"] ++ ")", "[\"west\",\"west\",\"west\",\"west\"]")
      , ("a complete journey can return to its initial state", "view (" ++ moves ["goat","farmer","wolf","goat","cabbage","farmer","goat","goat","farmer","cabbage","goat","wolf","farmer","goat"] ++ ")", "[\"east\",\"east\",\"east\",\"east\"]")
      ]
    it "materializes the initial legal crossing relation" $
      check crossings "validMovesFor startingMap" "{\"goat\" => {\"farmer\"=>\"west\";\"wolf\"=>\"east\";\"goat\"=>\"west\";\"cabbage\"=>\"east\"}}"
    it "accepts a completed crossing goal without fuel" $ check crossings "Rec.run solver \"solve\" (desiredState, zero)" "{}"
    it "rejects an unfinished crossing goal without fuel" $ check crossings "hasSolution zero" "...{}"
    it "finds a solution with seven crossings" $ check crossings "hasSolution seven" "{}"
    it "proves six crossings insufficient" $ check crossings "hasSolution six" "...{}"
  describe "action-level farmer puzzle" $ do
    checks actions
      [ ("loads a present goat without crossing", "viewAction (interpretStep [\"load\",\"goat\"] startingMap)", "[\"east\",{\"goat\"},{},{\"wolf\";\"cabbage\"}]")
      , ("does not load a second cargo into the occupied boat", "interpretStep [\"load\",\"wolf\"] (interpretStep [\"load\",\"goat\"] startingMap)", "...{}")
      , ("cannot unload an empty boat", "interpretStep [\"unload\"] startingMap", "...{}")
      , ("cannot move east from the east bank", "interpretStep [\"move\",\"east\"] startingMap", "...{}")
      , ("rejects moving the empty boat away from unsafe cargo", "interpretStep [\"move\",\"west\"] startingMap", "...{}")
      , ("rejects a map missing its opposite island", "load \"goat\" {\"farmer\"=>FarmerState {} \"east\";\"east\"=>{\"goat\"}}", "...{}")
      , ("checks the published action witness", "viewAction (witness {})", "[\"west\",{},{\"wolf\";\"goat\";\"cabbage\"},{}]")
      , ("cannot load unknown cargo", "interpretStep [\"load\",\"stone\"] startingMap", "...{}")
      , ("cannot load cargo from the far shore", "interpretStep [\"load\",\"wolf\"] (interpretStep [\"unload\"] (interpretStep [\"move\",\"west\"] (interpretStep [\"load\",\"goat\"] startingMap)))", "...{}")
      , ("replays the seventeen-action witness", "viewAction (" ++ steps actionWitness ++ ")", "[\"west\",{},{\"wolf\";\"goat\";\"cabbage\"},{}]")
      ]
    it "builds six concrete actions rather than tuples with multivalued fields" $
      check actions "validSteps" "{[\"load\",\"wolf\"];[\"load\",\"goat\"];[\"load\",\"cabbage\"];[\"unload\"];[\"move\",\"east\"];[\"move\",\"west\"]}"
    it "accepts a completed action goal without fuel" $ check actions "Rec.run solver \"solve\" (desiredState, zero)" "{}"
    it "rejects an unfinished action goal without fuel" $ check actions "hasSolution zero" "...{}"
    it "finds a solution with seventeen actions" $ check actions "hasSolution seventeen" "{}"
    it "proves sixteen actions insufficient" $ check actions "hasSolution sixteen" "...{}"

files :: [FilePath]
files = [crossings, actions]
crossings, actions :: FilePath
crossings = "examples/next/farmer-crossings.exfol"
actions = "examples/next/farmer-actions.exfol"

-- Observation helpers and all path interpretation remain Exfol source.
observations :: String
observations = "view=?state=>[state \"farmer\",state \"wolf\",state \"goat\",state \"cabbage\"];"
  ++ "viewAction=?state=>[state \"farmer\" \"position\",state \"farmer\" \"cargo\",state \"west\",state \"east\"];"

checks :: FilePath -> [(String,String,String)] -> Spec
checks file = mapM_ (\(label,query,expected) -> it label (check file query expected))

check :: FilePath -> String -> String -> IO ()
check file query expected
  | any (`List.isPrefixOf` query) ["hasSolution", "Rec.run", "validMovesFor"] = do
      -- Isolate costly acceptance: one heap exhaustion must not hide sibling results.
      executable <- Environment.getExecutablePath
      environment <- Environment.getEnvironment
      let child = (Process.proc "./scripts/test-bounded" [executable, "--probe-case", file, query, expected])
            { Process.env = Just (("EXFOL_TEST_TIMEOUT_SECONDS", "10") : filter ((/= "EXFOL_TEST_TIMEOUT_SECONDS") . fst) environment) }
      (status, output, errors) <- Process.readCreateProcessWithExitCode child ""
      if status == Exit.ExitSuccess then pure ()
        else expectationFailure ("bounded probe " ++ show status ++ ": " ++ take 1800 (output ++ errors))
  | otherwise = checkDirect file query expected

checkDirect :: FilePath -> String -> String -> IO ()
checkDirect file query expected = do
  program <- readFile file
  let options = Probe.defaultOptions { Probe.reductionLimit = 100000, Probe.diagnosticLimit = 4 }
      report = Probe.probeReport options file (program ++ observations) query
      wanted = Probe.reportResult (Probe.probeReport options "<expected>" "" expected)
  case wanted of
    Probe.Success _ -> pure ()
    Probe.NoOutputs -> pure ()
    other -> expectationFailure ("invalid expected fixture: " ++ summary other)
  -- Stopped/refused work is a required acceptance gap, never an empty answer.
  case (wanted, Probe.reportResult report) of
    (Probe.Success [Probe.Reusable expectedSource], Probe.Success [Probe.Reusable actualSource]) -> do
      -- Clouds are unordered sets: compare values through Exfol, not printer order.
      let comparison = "(?same => same => {}) (" ++ expectedSource ++ ") (" ++ actualSource ++ ")"
      let compared = Probe.reportResult (Probe.probeReport options "<value comparison>" "" comparison)
      if compared == Probe.Success [Probe.Reusable "{}"] then pure ()
        else expectationFailure ("value comparison: " ++ summary compared)
    _ -> if Probe.reportResult report == wanted then pure ()
      else expectationFailure ("expected " ++ summary wanted ++ " but got " ++ summary (Probe.reportResult report))

-- Never dump reconstructed search terms into build logs or agent context.
summary :: Probe.Result -> String
summary result = case result of
  Probe.Stopped _ reason -> "Stopped: " ++ take 300 reason
  Probe.Partial answers _ reason -> "Partial (" ++ show (length answers) ++ " outputs): " ++ take 300 reason
  Probe.Refused reason -> "Refused: " ++ take 300 reason
  other -> take 600 (show other)

moves :: [String] -> String
moves = foldl (\state cargo -> "interpretMove " ++ show cargo ++ " (" ++ state ++ ")") "startingMap"

steps :: [[String]] -> String
steps = foldl (\state step -> "interpretStep [" ++ List.intercalate "," (map show step) ++ "] (" ++ state ++ ")") "startingMap"

actionWitness :: [[String]]
actionWitness =
  [ ["load","goat"], ["move","west"], ["unload"], ["move","east"]
  , ["load","wolf"], ["move","west"], ["unload"], ["load","goat"]
  , ["move","east"], ["unload"], ["load","cabbage"], ["move","west"]
  , ["unload"], ["move","east"], ["load","goat"], ["move","west"], ["unload"]
  ]

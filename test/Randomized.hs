{-# LANGUAGE GADTs #-}

-- | Opt-in sampling through public semantic APIs. Seeds reproduce a complete
-- run; QuickCheck reports the failing property's shrunk input. Keep generators
-- finite and small independently of the process-level time and memory limits.
module Main (main) where

import qualified Data.List as List
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Syntax as Syntax
import qualified System.Environment as Environment
import qualified System.Exit as Exit
import qualified System.IO as IO
import qualified Test.QuickCheck as QC
import qualified Test.QuickCheck.Random as Random
import qualified Text.Read as Read

-- | A deliberately bounded ground fragment, with shrinking that stays inside
-- the fragment. No source effects, unknown names, or recursive definitions.
data Ground where
  Atom :: Integer -> Ground
  Cloud :: [Ground] -> Ground
  Row :: Ground -> Ground -> Ground
  deriving Show

instance QC.Arbitrary Ground where
  arbitrary = QC.sized (generate . min 3)
    where
      generate 0 = Atom <$> QC.chooseInteger (-5, 5)
      generate n = QC.frequency
        [ (4, generate 0)
        , (2, Cloud <$> (QC.chooseInt (0, 3) >>= \k -> QC.vectorOf k (generate (n - 1))))
        , (1, Row <$> generate (n - 1) <*> generate (n - 1))
        ]
  shrink (Atom n) = Atom <$> QC.shrink n
  shrink (Cloud xs) = xs ++ (Cloud <$> QC.shrinkList QC.shrink xs)
  shrink (Row a b) = [a, b] ++ [Row a' b | a' <- QC.shrink a] ++ [Row a b' | b' <- QC.shrink b]

expression :: Ground -> Syntax.Expression
expression (Atom n) = Syntax.Number n
expression (Cloud xs) = Syntax.Choice (map expression xs)
expression (Row a b) = Syntax.Associate (expression a) (expression b)

source :: Ground -> String
source = Syntax.renderExpression . expression

probe :: String -> Probe.Result
probe = Probe.reportResult . Probe.probeReport options "<randomized>" ""
  where options = Probe.defaultOptions { Probe.reductionLimit = 100000, Probe.diagnosticLimit = 0 }

-- Treat refusal as a test failure for this bounded, supported fragment.
completed :: Probe.Result -> Bool
completed (Probe.Success _) = True
completed Probe.NoOutputs = True
completed _ = False

same :: String -> String -> QC.Property
same left right =
  let a = probe left
      b = probe right
  in QC.counterexample (left ++ "\nversus " ++ right ++ "\n" ++ show (a,b)) $
       QC.conjoin [QC.property (completed a && completed b), a QC.=== b]

properties :: [(String, QC.Property)]
properties =
  [ ("ground inspection preserves meaning and stabilizes", QC.property $ \value ->
      let original = source value
      in case probe original of
        Probe.Success [Probe.Reusable rendered] ->
          QC.conjoin
            [ QC.counterexample (original ++ " reconstructed as " ++ rendered) $
                probe ("(?same => same => {}) (" ++ original ++ ") (" ++ rendered ++ ")")
                  QC.=== Probe.Success [Probe.Reusable "{}"]
            , probe rendered QC.=== Probe.Success [Probe.Reusable rendered]
            ]
        other -> QC.counterexample (original ++ "\n" ++ show other) False)
  , ("outer guard absorbs a redundant member guard", QC.property $ \(a,b) succeeds ->
      let condition = if succeeds then "{}" else "...{}"
      in same ("{" ++ source a ++ ":(" ++ condition ++ ");" ++ source b ++ "}:(" ++ condition ++ ")")
              ("{" ++ source a ++ ";" ++ source b ++ "}:(" ++ condition ++ ")"))
  , ("closed guard conjunction is associative, permutable and idempotent", QC.property $ \value p q ->
      let a = "(" ++ source value ++ ")"
          b = if p then "{}" else "...{}"
          c = if q then "{}" else "...{}"
          chained = "(" ++ a ++ ":(" ++ b ++ ")):(" ++ c ++ ")"
      in QC.conjoin
        [ same chained ("(" ++ a ++ ":(" ++ c ++ ")):(" ++ b ++ ")")
        , same chained (a ++ ":((" ++ b ++ "):(" ++ c ++ "))")
        , same ("(" ++ a ++ ":(" ++ b ++ ")):(" ++ b ++ ")") (a ++ ":(" ++ b ++ ")") ])
  , ("association binders are alpha equivalent", QC.property $ \value ->
      let a = "(?first => first)"
          b = "(?second => second)"
      in QC.conjoin [same a b, same (a ++ "(" ++ source value ++ ")") (source value)])
  , ("finite table lookup agrees with a set reference", QC.forAllShrink rows QC.shrink $ \table ->
      QC.forAll (QC.chooseInt (0, 4)) $ \key ->
        let unique = List.nub table
            relation = "{" ++ List.intercalate ";" [show x ++ "=>" ++ show y | (x,y) <- unique] ++ "}"
            wanted = List.nub $ [Probe.Reusable (show y) | (x,y) <- unique, x == key]
            actual = probe (relation ++ "(" ++ show key ++ ")")
        in QC.counterexample (relation ++ " at " ++ show key ++ "\n" ++ show actual) $
             case actual of
               Probe.NoOutputs -> QC.property (null wanted)
               Probe.Success outputs -> List.sortOn show outputs QC.=== List.sortOn show wanted
               _ -> QC.property False)
  ]
  where
    rows = QC.chooseInt (0, 12) >>= \n -> QC.vectorOf n ((,) <$> QC.chooseInt (0, 4) <*> QC.chooseInt (0, 4))

-- | Each property gets the same seed independently: adding another property
-- does not perturb replay of an existing one. Replay assumes the same code and
-- QuickCheck version. A nonpositive sample count is rejected, never a vacuous pass.
main :: IO ()
main = do
  -- Preserve the replay seed even if process containment interrupts a test.
  IO.hSetBuffering IO.stdout IO.LineBuffering
  arguments <- Environment.getArgs
  (requestedSeed, count) <- either (\message -> putStrLn message >> Exit.exitFailure) pure (parseArguments arguments Nothing 100)
  seed <- maybe (QC.generate (QC.chooseInt (minBound, maxBound))) pure requestedSeed
  putStrLn ("QuickCheck seed: " ++ show seed ++ "; cases per property: " ++ show count)
  putStrLn ("Replay: ./scripts/dev randomized-test --seed " ++ show seed ++ " --cases " ++ show count)
  outcomes <- mapM (\(label, property) -> do
    putStrLn label
    QC.quickCheckWithResult (QC.stdArgs { QC.replay = Just (Random.mkQCGen seed, 0), QC.maxSuccess = count, QC.maxSize = 12 }) property) properties
  if all QC.isSuccess outcomes then pure () else Exit.exitFailure

parseArguments :: [String] -> Maybe Int -> Int -> Either String (Maybe Int, Int)
parseArguments [] seed count = Right (seed, count)
parseArguments ("--seed":value:rest) _ count
  | Just seed <- Read.readMaybe value = parseArguments rest (Just seed) count
parseArguments ("--cases":value:rest) seed _
  | Just count <- Read.readMaybe value, count > 0 = parseArguments rest seed count
parseArguments _ _ _ = Left "Usage: randomized-tests [--seed INT] [--cases POSITIVE_INT]"

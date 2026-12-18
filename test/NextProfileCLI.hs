{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import qualified Data.List as List
import qualified Data.Aeson as JSON
import qualified Data.Aeson.KeyMap as KeyMap
import qualified Data.Text as Text
import qualified Data.Text.Encoding as Text
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy, expectationFailure)

-- Compare the exact nested ordinary report, preserving exit statuses. Counter
-- totals/timing are implementation observations, not whole-program contracts.
main :: IO ()
main = hspec $ do
  describe "profile process protocol" $ do
    mapM_ (\(title, options, file, expression) -> it title $ do
      (normalCode, normalOutput, normalErrors) <- run "probe" options file expression
      (code, output, errors) <- run "profile" options file expression
      code `shouldBe` normalCode
      normalErrors `shouldBe` ""
      errors `shouldBe` ""
      output `shouldSatisfy` List.isPrefixOf
        ("{\"protocol\":\"exfol.profile\",\"version\":1,\"result\":"
          ++ dropNewline normalOutput ++ ",\"profile\":{")
      output `shouldSatisfy` List.isInfixOf "\"host\":{\"probeAndRenderNanoseconds\":"
      length (lines output) `shouldBe` 1
      case JSON.eitherDecodeStrict' (Text.encodeUtf8 (Text.pack output)) of
        Left problem -> expectationFailure problem
        Right (JSON.Object envelope) -> do
          KeyMap.lookup "protocol" envelope `shouldBe` Just (JSON.String "exfol.profile")
          KeyMap.lookup "version" envelope `shouldBe` Just (JSON.Number 1)
          case KeyMap.lookup "profile" envelope of
            Just (JSON.Object profile) -> do
              KeyMap.lookup "unit" profile `shouldBe` Just (JSON.String "semantic_reductions")
              KeyMap.lookup "overflowed" profile `shouldBe` Just (JSON.Bool False)
              mapM_ (\key -> case KeyMap.lookup key profile of
                Just (JSON.Object counters) -> mapM_ (\value -> case value of
                  JSON.Number n -> (n >= 0) `shouldBe` True
                  other -> expectationFailure ("invalid counter: " ++ show other)) (KeyMap.elems counters)
                other -> expectationFailure ("missing counter group: " ++ show other)) ["phases", "operations"]
            other -> expectationFailure ("missing profile: " ++ show other)
        Right other -> expectationFailure ("invalid profile envelope: " ++ show other))
      [ ("preserves successful values", [], basic, "identity(7)")
      , ("preserves returned empty clouds", [], basic, "{}")
      , ("preserves explicit bounded branch tracing", ["--trace-refutations"], basic, "({1=>7})(2)")
      , ("preserves proved absence", [], basic, "...{}")
      , ("preserves alternatives", [], basic, "...choices")
      , ("preserves constrained results", [], "test/next-profile/logical.exfol", "unknown: not ({3=>{}})(unknown)")
      , ("preserves unsupported inverse work", [], empty, "(?f => f(3))(free)")
      , ("preserves unsupported recursive evaluation", [], "test/next-profile/recursion.exfol", "Rec.runWith(0)(machine)(\"loop\")(3)")
      , ("preserves cooperative query stops", ["--limit", "0"], empty, "{}")
      , ("preserves source preparation stops", ["--limit", "0"], basic, "identity(7)")
      , ("preserves parse errors", [], basic, "(")
      , ("preserves unknown-name errors", [], basic, "missing")
      , ("preserves missing-file errors", [], "test/next-profile/absent.exfol", "{}")
      ]
    it "reports invalid invocation limits through JSON and nonzero exit" $ do
      (code, output, errors) <- run "profile" ["--limit", "invalid"] basic "{}"
      code `shouldBe` Exit.ExitFailure 1
      errors `shouldBe` ""
      output `shouldSatisfy` List.isInfixOf "\"status\":\"input_error\""
      output `shouldSatisfy` List.isInfixOf "reduction limit must be an integer"
  where
    basic = "test/next-profile/basic.exfol"
    empty = "test/next-profile/empty.exfol"

run :: String -> [String] -> FilePath -> String -> IO (Exit.ExitCode, String, String)
run command options file expression =
  Process.readProcessWithExitCode "exfol-next" ([command] ++ options ++ [file, expression]) ""

dropNewline :: String -> String
dropNewline = reverse . dropWhile (== '\n') . reverse

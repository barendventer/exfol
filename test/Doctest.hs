module Main (main) where

import qualified Test.DocTest as DocTest

main :: IO ()
main = DocTest.doctest ["-isrc", "src/Exfol/ModuleArtifact.hs", "src/Exfol/Constraint.hs", "src/Exfol/Core.hs", "src/Exfol/Parser.hs", "src/Exfol/Evaluator.hs", "src/Exfol/Evaluator/Value.hs", "src/Exfol/Evaluator/Table.hs", "src/Exfol/Fresh.hs"]

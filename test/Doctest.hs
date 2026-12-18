module Main (main) where

import qualified Test.DocTest as DocTest

main :: IO ()
main = DocTest.doctest ["-isrc", "src/Exfol/Next/Profile.hs", "src/Exfol/Next/Probe.hs", "src/Exfol/Next/Core.hs", "src/Exfol/Next/Evaluation.hs", "src/Exfol/Next/XML.hs", "src/Exfol/Next/Parser.hs", "src/Exfol/Next/IO.hs", "src/Exfol/Next/Syntax.hs", "src/Exfol/ModuleArtifact.hs", "src/Exfol/Constraint.hs", "src/Exfol/Core.hs", "src/Exfol/Parser.hs", "src/Exfol/Evaluator.hs", "src/Exfol/Evaluator/Value.hs", "src/Exfol/Evaluator/Table.hs", "src/Exfol/Fresh.hs"]

-- | Executable experiment: can higher-order associations replace primitive
-- composition and overlay? Behavioral properties and eager materialization are
-- separate requirements. Missing materialization is a real acceptance failure,
-- not a pending test or an expected inequality.
module Main (main) where

import qualified Data.List as List
import qualified Exfol.Evaluator as E
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as H

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

environment :: String -> IO E.Environment
environment source = checked (Parser.parseProgram "library-operators" source) >>= checked . E.evaluateProgram

-- Neither definition refers to the built-in operation it aims to replace.
builderDefinition :: String -> String
builderDefinition "compose" = "compose = {[?f,?g] => {?x => ?g(?f(?x))}}"
builderDefinition _ = "overlay = {[?f,?g] => {?x => ?f(?x); ?x => ?g(?x) where outside(?f,?x)}}"

-- Exact completed outputs, including failure as the empty set. Pending work
-- fails this oracle rather than being confused with no outputs or a value.
outputs :: E.Environment -> String -> IO [E.Value]
outputs env source = checked (Parser.parseExpression "lookup" source) >>= checked . E.evaluateExpression env

sameResults :: String -> [E.Value] -> [E.Value] -> H.Expectation
sameResults label actual expected
  | E.equalResultSets actual expected = pure ()
  | otherwise = H.expectationFailure (label ++ "\nexpected outputs: " ++ show (map E.renderValue expected)
      ++ "\n but got outputs: " ++ show (map E.renderValue actual))

relation :: [(Int,Int)] -> String
relation rows = "{" ++ List.intercalate ";" [show x ++ "=>" ++ show y | (x,y) <- rows] ++ "}"

operators :: [(String,String)]
operators = [("compose","then"),("overlay","else")]

-- Keep empty results in expression position: naming an unacknowledged empty
-- relation would correctly fail before the property was tested.
constructed :: String -> String -> String -> String
constructed name left right = name ++ "([" ++ left ++ "," ++ right ++ "])"

main :: IO ()
main = H.hspec $ do
  H.describe "Finite lookup equivalence" $ do
    let tables = List.subsequences [(x,y) | x <- [0,1], y <- [0,1]]
    mapM_ (\(builder,operator) -> H.describe builder $
      mapM_ (\(left,right) -> H.it (show left ++ " with " ++ show right) $ do
        env <- environment (builderDefinition builder)
        let library = constructed builder (relation left) (relation right)
            builtin = "(" ++ relation left ++ " " ++ operator ++ " " ++ relation right ++ ")"
            expected input = List.nub $ if builder == "compose"
              then [z | (x,y) <- left, x == input, (y',z) <- right, y == y']
              else let first = [y | (x,y) <- left, x == input]
                   in if null first then [y | (x,y) <- right, x == input] else first
        mapM_ (\input -> do
          actual <- outputs env (library ++ "(" ++ show input ++ ")")
          reference <- outputs env (builtin ++ "(" ++ show input ++ ")")
          sameResults ("built-in, input " ++ show input) actual reference
          -- Obtain reference values through the public API; do not construct
          -- private evaluator values or use display text as the equality oracle.
          expectedValues <- concat <$> traverse (\n -> outputs env (show n)) (expected input)
          sameResults ("reference, input " ++ show input) actual expectedValues) [0,1,2])
        [(left,right) | left <- tables, right <- tables]) operators
  H.describe "Identity, cofinite, symbolic and higher-order lookup equivalence" $ do
    let cases =
          [ ("identity", "{?x=>?x}", "{?y=>?y}", ["0","2","[]","{}","{0=>1}"])
          , ("cofinite holes", "unless {0=>[]}", "unless {1=>[]}", ["0","1","2","[]"])
          , ("structural rules", "{?x=>[?x,?x]}", "{[?a,?b]=>?a}", ["0","[]","{}"])
          , ("guarded rules", "{?x=>?x where ?x!=0}", "{?x=>[?x]}", ["0","1","[]"])
          , ("returned empty values", "{0=>{};1=>[]}", "{{}=>7;[]=>8;0=>9;2=>10}", ["0","1","2"])
          , ("relation keys", "{{0=>1}=>{2=>3}}", "{{2=>3}=>{};{0=>1}=>9}", ["{0=>1}","{2=>3}","{}"])
          ]
    mapM_ (\(builder,operator) -> mapM_ (\(label,left,right,inputs) -> H.it (builder ++ ": " ++ label) $ do
      env <- environment (builderDefinition builder)
      mapM_ (\input -> do
        actual <- outputs env (constructed builder left right ++ "(" ++ input ++ ")")
        expected <- outputs env ("(" ++ left ++ " " ++ operator ++ " " ++ right ++ ")(" ++ input ++ ")")
        sameResults ("input " ++ input) actual expected) inputs) cases) operators
  H.describe "Eager materialization acceptance" $ do
    -- These deliberately ask for the result relation itself, not merely its
    -- outputs on probes. Equal lookup behavior alone cannot discharge this check.
    let tables = List.subsequences [(x,y) | x <- [0,1], y <- [0,1]]
    mapM_ (\(builder,operator) -> H.describe builder $
      mapM_ (\(left,right) -> H.it (show left ++ " with " ++ show right) $ do
        env <- environment (builderDefinition builder)
        actual <- outputs env (constructed builder (relation left) (relation right))
        expected <- outputs env ("(" ++ relation left ++ " " ++ operator ++ " " ++ relation right ++ ")")
        sameResults "eager materialization" actual expected)
        [(left,right) | left <- tables, right <- tables]) operators

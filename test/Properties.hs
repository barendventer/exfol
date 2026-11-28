-- | Property domains are refinements, never witnesses or coercions. The finite
-- reference matrix checks every relation on a two-element universe.
module Main (main) where

import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Exfol.Evaluator as E
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Test.Hspec as H

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

environment :: String -> IO E.Environment
environment text = checked (Parser.parseProgram "properties" text) >>= checked . E.evaluateProgram

query :: E.Environment -> String -> IO E.EvaluationOutcome
query env text = checked (Parser.parseExpression "query" text) >>= checked . E.evaluateExpressionOutcome env

outputs :: String -> IO [String]
outputs text = environment text >>= checked . (fmap (map E.renderValue) . (`E.lookupName` ["main"]))

main :: IO ()
main = H.hspec $ do
  H.describe "Ordered relation construction" $ do
    H.it "commits to the first matching literal row" $
      outputs "f=function {1=>2;1=>3;?x=>?x} main=[f(1),f(4)]" `H.shouldReturn` ["[2, 4]"]
    H.it "retains source order before canonical unordered storage" $
      outputs "f=function {?x=>?x;1=>2} main=f(1)" `H.shouldReturn` ["1"]
    H.it "commits even when the selected row returns an empty relation" $
      outputs "f=function {1=>{};?x=>?x} main=[f(1)]" `H.shouldReturn` ["[{}]"]
    H.it "allows duplicate representations of the selected result" $
      outputs "f=function {1=>({0=>2;0=>2})(0);1=>3} main=f(1)" `H.shouldReturn` ["2"]
    H.it "rejects modifiers on unordered existing values" $ do
      parsed <- checked (Parser.parseProgram "unordered" "r={0=>1;0=>2} main=function r")
      case E.evaluateProgram parsed of
        Left err -> E.renderError err `H.shouldContain` "require a relation literal"
        Right _ -> H.expectationFailure "Expected an ordered literal requirement"
    H.it "preserves multiple outputs produced by the selected row" $
      outputs "r=function {0=>({1=>2;1=>3})(1);0=>4} assert r=={0=>2;0=>3} assert empty functions(r) main=true" `H.shouldReturn` ["true"]
    H.it "preserves unrestricted output-only parameters" $
      outputs "r=function {0=>?x} assert empty functions(r) main=true" `H.shouldReturn` ["true"]
    H.it "excludes outputs already covered by earlier rows" $
      outputs "r=injective {1=>7;2=>7;3=>8} assert r=={1=>7;3=>8} main=(converse r)(7)" `H.shouldReturn` ["1"]
    H.it "retains within-row inverse multiplicity" $
      outputs "r=injective {({0=>1;0=>2})(0)=>7;3=>7} assert r=={1=>7;2=>7} assert empty injections(r) main=true" `H.shouldReturn` ["true"]
    H.it "uses both exclusions against earlier surviving associations" $
      outputs "r=injective function {1=>7;1=>8;2=>8;3=>7} assert r=={1=>7;2=>8} main=true" `H.shouldReturn` ["true"]
    H.it "retains uncertain earlier-call exclusions instead of permitting fall-through" $ do
      env <- environment "r=function {?x=>?x(?x);0=>9}"
      result <- query env "r(0)"
      E.outcomeExistence result `H.shouldBe` E.ExistenceUndetermined
    H.it "combines modifiers for an intrinsic-domain bijection" $
      outputs "r=injective function {0=>1;0=>2;1=>2} main=[r(0),r(1),(converse r)(2)]" `H.shouldReturn` ["[1, 2, 1]"]
    H.it "constructs symbolic duplication and its converse" $
      outputs "r=injective function {?x=>[?x,?x]} main=(converse r)([4,4])" `H.shouldReturn` ["4"]
    H.it "constructs empty and identity relations" $
      outputs "empty r=injective function {} id=injective function {?x=>?x} main=id(5)" `H.shouldReturn` ["5"]
    H.it "preserves the distinction between returned empty and failed lookup" $
      outputs "assert functions({})=={} assert empty functions(5) assert empty injections({0=>1;2=>1}) main=true" `H.shouldReturn` ["true"]
  H.describe "Joint property constraints" $ do
    H.it "refines through aliases without replacing the free variable by a witness" $ do
      env <- environment "r=free where r in functions alias=r"
      result <- query env "[r,alias]"
      case E.inspectOutcome result of
        E.ConstrainedResults [] rs [] -> do
          let view = E.inspectConstrained (NonEmpty.head rs)
          map (\(v,p)->(E.inspectValue v,p)) (E.constrainedProperties view)
            `H.shouldBe` [(E.LogicalVariable 0,Syntax.Functional)]
          case E.inspectValue (E.constrainedValue view) of
            E.TupleValues [a,b] -> (E.inspectValue a,E.inspectValue b) `H.shouldBe` (E.LogicalVariable 0,E.LogicalVariable 0)
            other -> H.expectationFailure (show other)
        _ -> H.expectationFailure (E.renderOutcome result)
    H.it "allows a later required use to supply a functional relation" $
      outputs "r=free where r in functions alias=r accept={?x=>[] where ?x=alias} use=accept({0=>1;1=>2}) main=r(1)" `H.shouldReturn` ["2"]
    H.it "refutes a later incompatible assignment" $ do
      parsed <- checked (Parser.parseProgram "conflict" "r=free where r in functions accept={?x=>[] where ?x=r} use=accept({0=>1;0=>2})")
      case E.evaluateProgram parsed of
        Left _ -> pure ()
        Right _ -> H.expectationFailure "Expected the conflicting required use to fail"
    H.it "retains conjunctive functionality and injectivity" $
      outputs "r=free where r in functions,r in injections accept={?x=>[] where ?x=r} use=accept({0=>1;1=>0}) main=r(0)" `H.shouldReturn` ["1"]
    H.it "propagates constraints through an enclosing capture" $
      outputs "r=free holder={0=>{?x=>r where r in functions}} use=holder(0)(5) accept={?x=>[] where ?x=r} chosen=accept({1=>2}) main=r(1)" `H.shouldReturn` ["2"]
    H.it "leaves unproved symbolic property checks stopped" $ do
      env <- environment "f={?x=>?x(?x)}"
      result <- query env "(f where f in functions)"
      E.outcomeExistence result `H.shouldBe` E.ExistenceUndetermined
    H.it "exchanges property requirements through a stopped converse" $ do
      env <- environment "r=free"
      result <- query env "((converse r) where (converse r) in injections)"
      case E.inspectOutcome result of
        E.IncompleteResults [] rs -> case E.residualContext (E.inspectResidual (NonEmpty.head rs)) of
          E.RefinedVariables _ _ _ _ properties -> map snd properties `H.shouldBe` [Syntax.Functional]
          other -> H.expectationFailure (show other)
        _ -> H.expectationFailure (E.renderOutcome result)
  H.describe "Finite uniqueness reference matrix" $ do
    let universe = [(x,y) | x<-[0::Int,1],y<-[0::Int,1]]
        relation pairs = "{" ++ List.intercalate ";" [show x++"=>"++show y | (x,y)<-pairs] ++ "}"
        functional pairs = and [x/=u || y==v | (x,y)<-pairs,(u,v)<-pairs]
        injective pairs = functional [(y,x) | (x,y)<-pairs]
    mapM_ (\pairs -> H.it ("checks "++show pairs) $ do
      env <- environment ""
      mapM_ (\(name,expected)->do
        result <- query env (name++"("++relation pairs++")")
        E.outcomeExistence result `H.shouldBe` if expected then E.CertainlyNonempty else E.CertainlyEmpty)
        [("functions",functional pairs),("injections",injective pairs)]
      -- Converse must exchange both checks.
      result <- query env ("injections(converse "++relation pairs++")")
      E.outcomeExistence result `H.shouldBe` if functional pairs then E.CertainlyNonempty else E.CertainlyEmpty)
      (List.subsequences universe)

  H.describe "Cofinite uniqueness reference matrix" $ do
    let universe = [(x,y) | x<-[0::Int,1],y<-[0::Int,1,2]]
        relation pairs = "({" ++ List.intercalate ";" [show x++"=>"++show y | (x,y)<-pairs] ++ "} else (unless {0=>[];1=>[]}))"
        functional pairs = and [x/=u || y==v | (x,y)<-pairs,(u,v)<-pairs]
        injective pairs = all ((/=2) . snd) pairs && functional [(y,x) | (x,y)<-pairs]
    mapM_ (\pairs -> H.it ("checks identity exceptions "++show pairs) $ do
      env <- environment ""
      mapM_ (\(name,expected)->do
        result <- query env (name++"("++relation pairs++")")
        E.outcomeExistence result `H.shouldBe` if expected then E.CertainlyNonempty else E.CertainlyEmpty)
        [("functions",functional pairs),("injections",injective pairs)])
      (List.subsequences universe)

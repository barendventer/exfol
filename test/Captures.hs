module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.UUID as UUID
import qualified Exfol.Evaluator as E
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as H

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

environment :: String -> IO E.Environment
environment source = checked (Parser.parseProgram "captures" source) >>= checked . E.evaluateProgram

outputs :: String -> IO [String]
outputs source = environment source >>= checked . (fmap (map E.renderValue) . (`E.lookupName` ["main"]))

rejects :: String -> String -> H.Expectation
rejects source fragment = do
  program <- checked (Parser.parseProgram "captures" source)
  E.evaluateProgram program `H.shouldSatisfy` either (List.isInfixOf fragment . E.renderError) (const False)

base :: String
base = "constant={?value=>{?ignored=>?value}} "

main :: IO ()
main = H.hspec $ do
  H.describe "Lexical capture construction and specialization" $ do
    H.it "specializes an outer parameter without rebinding it as an inner output" $
      outputs (base ++ "f=constant(5) main=f(9)") `H.shouldReturn` ["5"]
    H.it "keeps separate calls independent" $
      outputs (base ++ "f=constant(5) g=constant(7) main=[f(0),g(0)]") `H.shouldReturn` ["[5, 7]"]
    H.it "captures tuples and relation values without executing them" $
      outputs (base ++ "f=constant([1,{?x=>[?x,?x]}]) main=f(0)")
        `H.shouldReturn` ["[1, { ?p0 => [?p0, ?p0] }]"]
    H.it "keeps lexical names fixed across a nested module that shadows them" $
      outputs (base ++ "Outer { value=5 f=constant(value) Inner { value=9 result=f(value) } } main=Outer.Inner.result")
        `H.shouldReturn` ["5"]
    H.it "allows an inner input binder to shadow an outer parameter" $
      outputs "f={?x=>{?x=>?x}} main=f(5)(9)" `H.shouldReturn` ["9"]
    H.it "supports explicit enclosing references in an inner input" $
      outputs "f={?x=>{^(?x)=>true}} g=f(5) assert empty g(9) main=g(5)" `H.shouldReturn` ["true"]
    H.it "keeps capture names alpha-canonical through nested scopes" $
      outputs "a={?x=>{?y=>[?x,?y]}} b={?v=>{?w=>[?v,?w]}} assert a==b main=a(5)(9)"
        `H.shouldReturn` ["[5, 9]"]
    H.it "treats nested constructor associations as unordered and duplicate-free" $
      outputs "a={?x=>{0=>?x;1=>true}} b={?y=>{1=>true;0=>?y;0=>?y}} assert a==b main=a(5)(0)"
        `H.shouldReturn` ["5"]
    H.it "keeps references to two different ancestor scopes distinct" $
      outputs "f={?a=>{?b=>{?c=>[?a,?b,?c]}}} main=f(1)(2)(3)" `H.shouldReturn` ["[1, 2, 3]"]
    H.it "does not merge captured values with an inner local that has the same ID" $
      outputs (base ++ "f=constant(5) g={?x=>[?x,?other]} main=[f(7),g(7)]")
        `H.shouldReturn` ["[5, [7, ?v0 (unrestricted)]]"]
    H.it "specializes a captured outer value in a nested disequality" $
      outputs "f={?limit=>{?x=>?x where ?x!=?limit}} g=f(0) assert empty g(0) main=g(2)"
        `H.shouldReturn` ["2"]
    H.it "freshens output-only captured parameters per outer call" $
      outputs "f={0=>{?ignored=>?fresh} where ?fresh=?fresh} a=f(0) b=f(0) x=a(1) y=b(1) one={1=>true} two={2=>true} ok=one(x) ok2=two(y) main=[a(2),b(2)]"
        `H.shouldReturn` ["[1, 2]"]
  H.describe "Kind-restricted enclosing values" $ do
    H.it "propagates a later relation assignment through a captured alias" $
      outputs "outer={?r=>{0=>?r}} x=free r=kinds [relation](x) f=outer(r) eq={[?a,?a]=>true} required=eq([f(0),{0=>1}]) main=[x(0),r(0),f(0)(0)]"
        `H.shouldReturn` ["[1, 1, 1]"]
    H.it "keeps an inner primitive requirement local when its input shadows the outer name" $
      outputs "outer={?r=>{?r=>?r then ?r}} inner=outer(5) main=inner({0=>0})(0)"
        `H.shouldReturn` ["0"]
    H.it "checks an explicit enclosing kind guard without constraining the shadowing local" $
      outputs "factory={?value=>{?r=>{?r=>[?value,?r] where outside(unless kinds [relation],^(?r))}}} f=factory(5)({0=>1}) empty rejected=factory(5)(6) main=f(7)"
        `H.shouldReturn` ["[5, 7]"]
    H.it "retains one joint requirement through a namespaced captured binding" $
      outputs "M { r=free required=kinds [relation](r) get={0=>r} } eq={[?a,?a]=>true} selected=eq([M.get(0),{1=>2}]) main=M.r(1)"
        `H.shouldReturn` ["2"]
  H.describe "Shared logical captures" $ do
    H.it "propagates a later required use back through a captured result" $
      outputs (base ++ "x=free f=constant(x) y=f(0) ok={7=>true}(y) main=[x,f(1)]")
        `H.shouldReturn` ["[7, 7]"]
    H.it "preserves sharing across several associations" $
      outputs "x=free f={0=>x;1=>x} ok={7=>true}(f(0)) main=[x,f(1)]" `H.shouldReturn` ["[7, 7]"]
    H.it "captures an unrestricted module variable in an input pattern" $
      outputs "x=free f={x=>true} ok=f(7) main=x" `H.shouldReturn` ["7"]
    H.it "retains a capture's disequality until a compatible later use" $
      outputs (base ++ "x=free where x!=0 f=constant(x) ok={7=>true}(f(0)) main=x") `H.shouldReturn` ["7"]
    H.it "rejects an incompatible later use without dropping the restriction" $
      rejects (base ++ "x=free where x!=0 f=constant(x) bad={0=>true}(f(1))") "Definition has no result"
    H.it "occurs-checks a variable against a relation that captures that same variable" $
      rejects "x=free f={0=>x} eq={[?a,?a]=>true} bad=eq([x,f])" "Definition has no result"
    H.it "occurs-checks indirect cycles through captured values" $
      rejects "x=free y=free f={0=>y} g={0=>x} eq={[?a,?a]=>true} a=eq([x,f]) b=eq([y,g])" "Definition has no result"
    H.it "does not manufacture inequality for an undetermined captured relation key" $ do
      env <- environment "x=free f={0=>x} registry={f=>true}"
      expression <- checked (Parser.parseExpression "query" "registry({0=>5})")
      result <- checked (E.evaluateExpressionOutcome env expression)
      E.outcomeExistence result `H.shouldBe` E.ExistenceUndetermined
    H.it "retains captured-variable scope in stopped work" $ do
      env <- environment "x=free f={0=>x}"
      expression <- checked (Parser.parseExpression "query" "f then {1=>true}")
      result <- checked (E.evaluateExpressionOutcome env expression)
      case E.inspectOutcome result of
        E.IncompleteResults _ residuals -> do
          refined <- checked (Parser.parseExpression "refine" "1")
          continued <- checked (E.resumeResidual (NonEmpty.head residuals) [(0,refined)])
          E.outcomeExistence continued `H.shouldBe` E.CertainlyNonempty
        _ -> H.expectationFailure (E.renderOutcome result)
  H.describe "Lexical supporting bindings" $ do
    H.it "shares a local captured variable across calls" $
      outputs "main=let x=free in let f={0=>x;1=>x} in let accepted={7=>true}(f(0)) in f(1)"
        `H.shouldReturn` ["7"]
    H.it "does not silently allocate a fresh parameter for a rule-body let capture" $
      rejects "f={?x=>let y=5 in ?x}" "Unsupported: parameterized expressions"
    H.it "finds unsupported rule-body parameters through tuples containing let" $
      rejects "f={?x=>[let y=5 in ?x]}" "Unsupported: parameterized expressions"
    H.it "does not recursively bind its own initializer" $
      rejects "main=let x=x in x" "Unbound name"
    H.it "permits lexical shadowing while preserving an already constructed capture" $
      outputs "main=let x=5 in let f={0=>x} in let x=9 in f(0)" `H.shouldReturn` ["5"]
    H.it "keeps a local free occurrence shared across ambient alternatives" $
      rejects "x=free selected={1=>true;2=>true}(x) y=let local=free in local one={1=>true}(y) two={2=>true}(y)" "Definition has no result"
    H.it "keeps distinct local free occurrences independent despite shared alternatives" $
      outputs "x=free selected={1=>true;2=>true}(x) a=let local=free in local b=let local=free in local one={1=>true}(a) two={2=>true}(b) main=[a,b]"
        `H.shouldReturn` ["[1, 2]"]
  H.describe "Capture effects and invalid references" $ do
    H.it "resolves a nested new occurrence once and preserves it across calls" $ do
      program <- checked (Parser.parseProgram "effects" "f={?x=>{?y=>[?x,new]}} a=f(1) b=f(2) main=[a(0),a(9),b(0)]")
      let (result,remaining) = State.runState (E.evaluateProgramWith Fresh.fromList program)
            [UUID.fromWords 0 0 0 1,UUID.fromWords 0 0 0 2]
      remaining `H.shouldBe` [UUID.fromWords 0 0 0 2]
      env <- checked result
      mainValues <- checked (E.lookupName env ["main"])
      map E.renderValue mainValues `H.shouldBe`
        ["[[1, tag \"00000000-0000-0000-0000-000000000001\"], [1, tag \"00000000-0000-0000-0000-000000000001\"], [2, tag \"00000000-0000-0000-0000-000000000001\"]]"]
    H.it "rejects an enclosing reference without an enclosing association" $
      rejects "main=^(?x)" "enclosing association"
    H.it "rejects a dangling enclosing name instead of creating a new local" $
      rejects "f={?x=>{?y=>^(?missing)}}" "Unbound enclosing parameter"

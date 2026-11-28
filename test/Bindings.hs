module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.UUID as UUID
import qualified Exfol.Evaluator as E
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Test.Hspec as H

-- Named output variables share an immutable module context. Every test reaches
-- the real source parser; the process-boundary suite covers diagnostics too.
base :: String
base = "seed = { 0 => ?v } x = seed(0) alias = x one = { 1 => true } two = { 2 => false } "

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

environment :: String -> IO E.Environment
environment text = checked (Parser.parseProgram "bindings" text) >>= checked . E.evaluateProgram

outputs :: String -> String -> IO [String]
outputs text name = do
  env <- environment text
  map E.renderValue <$> checked (E.lookupName env [name])

rejects :: String -> String -> H.Expectation
rejects text fragment = do
  program <- checked (Parser.parseProgram "bindings" text)
  E.evaluateProgram program `H.shouldSatisfy`
    either (List.isInfixOf fragment . E.renderError) (const False)

main :: IO ()
main = H.hspec $ H.describe "Same-module binding inference" $ do
  H.describe "attached declaration constraints" $ do
    H.it "pre-restricts a fresh value and retains the restriction for later uses" $
      outputs "x = free where x != 0 accept = {2=>true} ok=accept(x) main=x" "main"
        `H.shouldReturn` ["2"]
    H.it "rejects a later use that violates the declaration constraint" $
      rejects "x=free where x != 0 accept={0=>true} ok=accept(x)" "Definition has no result"
    H.it "refines an initializer rather than allowing recursive initialization" $
      outputs "x=free where x = 7 main=x" "main" `H.shouldReturn` ["7"]
    H.it "rejects contradictory declaration clauses" $
      rejects "x=free where x=1, x!=1" "Definition has no result"
    H.it "keeps tuple correlations in declaration clauses" $
      outputs "pair=[free,free] where pair=[3,3] main=pair" "main"
        `H.shouldReturn` ["[3, 3]"]
    H.it "keeps the declaration name out of the initializer scope" $
      rejects "x=x where x=1" "Unbound name"
    H.it "eliminates contradictory association clauses" $
      outputs "empty f={?x=>?x where ?x=1, ?x!=1} empty main=f" "main"
        `H.shouldReturn` ["{}"]
    H.it "does not silently rebind an outer parameter inside an exclusion relation" $
      rejects "f={?x=>?x where outside({1=>?x},?x)}" "outside requires a closed relation value"
    H.it "specializes both sides from a whole-association equation" $
      outputs "f={?x=>?y where ?y=[?x,?x]} main=f(5)" "main"
        `H.shouldReturn` ["[5, 5]"]
    H.it "occurs-checks explicit association equations" $
      outputs "empty f={?x=>?x where ?x=[?x]} empty main=f" "main"
        `H.shouldReturn` ["{}"]
    H.it "does not treat a returned empty value as outside a domain" $
      outputs "empty f={1=>true where outside({1=>{}},1)} empty main=f" "main"
        `H.shouldReturn` ["{}"]
    H.it "retains a domain restriction on a declared variable" $
      rejects "x=free where outside({0=>true},x) ok={0=>true}(x)" "Definition has no result"
    H.it "restores equal nominal references without a fresh source" $
      outputs "a=tag \"00000000-0000-0000-0000-000000000001\" b=tag \"00000000-0000-0000-0000-000000000001\" assert a==b main=true" "main"
        `H.shouldReturn` ["true"]
    H.it "rejects an invalid nominal reference" $
      rejects "main=tag \"not-a-uuid\"" "Invalid tag identity"
    H.it "does not let a generator reuse a restored identity as fresh" $ do
      ast <- checked (Parser.parseProgram "restore" "saved=tag \"00000000-0000-0000-0000-000000000001\" main=new")
      let (result,remaining) = State.runState (E.evaluateProgramWith Fresh.fromList ast) [UUID.fromWords 0 0 0 1]
      remaining `H.shouldBe` []
      result `H.shouldSatisfy` either (List.isInfixOf "previously allocated identity" . E.renderError) (const False)
    H.it "keeps a contextual outside name usable as an ordinary binding" $
      outputs "outside=5 main=outside" "main" `H.shouldReturn` ["5"]
  H.it "refines earlier bindings and aliases from a constant-returning use" $
    outputs (base ++ "accepted = one(alias) main = [x, alias, accepted]") "main"
      `H.shouldReturn` ["[1, 1, true]"]
  H.it "propagates through structural aliases" $
    outputs (base ++ "pair = [x, x] accept = { [2, 2] => true } ok = accept(pair) main = pair") "main"
      `H.shouldReturn` ["[2, 2]"]
  H.it "filters earlier alternative outputs after a later use" $
    outputs (base ++ "pick = { 1 => 10; 2 => 20 } y = pick(x) ok = two(alias) main = [x, y]") "main"
      `H.shouldReturn` ["[2, 20]"]
  H.it "preserves correlations across two named choices" $
    outputs (base ++ "pick = { 1 => 10; 2 => 20 } a = pick(x) b = pick(alias) main = [x, a, b]") "main"
      `H.shouldReturn` ["[1, 10, 10]", "[2, 20, 20]"]
  H.it "retains ordinary multivalued result-set semantics" $
    outputs "r = { 0 => 1; 0 => 2 } x = r(0) main = [x, x]" "main"
      `H.shouldReturn` ["[1, 1]", "[1, 2]", "[2, 1]", "[2, 2]"]
  H.it "rejects incompatible requirements through an alias" $
    rejects (base ++ "a = one(x) b = two(alias)") "incompatible binding constraints"
  H.it "rejects an occurs-check contradiction across a binding" $
    rejects (base ++ "same = { [?a, ?a] => true } bad = same([x, [alias]])") "Definition has no result"
  H.it "conjoins retained exclusions with later positive refinements" $
    rejects (base ++ "outside = (unless one)(x) conflict = one(alias)") "Definition has no result"
  H.it "discharges exclusions once later use determines a compatible value" $
    outputs (base ++ "outside = (unless one)(x) ok = two(alias) main = [x, outside]") "main"
      `H.shouldReturn` ["[2, 2]"]
  H.it "keeps an unrestricted call-local parameter distinct from an existing name" $
    outputs (base ++ "a = one(?local) b = two(?local) ok = one(x) main = [x, a, b]") "main"
      `H.shouldReturn` ["[1, true, false]"]
  H.it "shares repeated call-local occurrences within one expression" $
    rejects "same = { [?a, ?a] => true } bad = same([?local, [?local]])" "Definition has no result"
  H.it "retains call-local parameters that escape in a named result" $
    outputs "id = { ?v => ?v } x = id(?local) alias = x one = { 1 => true } ok = one(alias) main = x" "main"
      `H.shouldReturn` ["1"]
  H.it "freshens output parameters on separate calls" $
    outputs "f = { 0 => ?v } x = f(0) y = f(0) one = { 1 => true } two = { 2 => true } a = one(x) b = two(y) main = [x,y]" "main"
      `H.shouldReturn` ["[1, 2]"]
  H.it "keeps partial exclusions inspectable without labeling the value unrestricted" $ do
    env <- environment (base ++ "outside = (unless one)(x)")
    query <- checked (Parser.parseExpression "query" "outside")
    result <- checked (E.evaluateExpressionOutcome env query)
    E.renderOutcome result `H.shouldContain` "?v0 != 1"
    E.lookupName env ["outside"] `H.shouldSatisfy` either (const True) (const False)
  H.it "inspection does not refine an established binding" $ do
    env <- environment base
    query <- checked (Parser.parseExpression "query" "one(x)")
    _ <- checked (E.evaluateExpressionOutcome env query)
    fmap (map E.renderValue) (E.lookupName env ["x"]) `H.shouldBe` Right ["?v0 (unrestricted)"]
  H.it "allocates new once even with two possible module contexts" $ do
    program <- checked (Parser.parseProgram "effects" (base ++ "pick = {1 => 10; 2 => 20} y = pick(x) tag = new main = [tag, tag]"))
    let first = UUID.fromWords 0 0 0 1
        second = UUID.fromWords 0 0 0 2
        (result, rest) = State.runState (E.evaluateProgramWith Fresh.fromList program) [first,second]
    rest `H.shouldBe` [second]
    env <- checked result
    fmap (map E.renderValue) (E.lookupName env ["main"]) `H.shouldBe`
      Right ["[tag \"00000000-0000-0000-0000-000000000001\", tag \"00000000-0000-0000-0000-000000000001\"]"]
  H.it "diagnostic spans do not merge distinct new occurrences" $ do
    let spanOfNode = Syntax.Span "same" (Syntax.Position 1 1) (Syntax.Position 1 1)
        located = Syntax.Located spanOfNode
        program = Syntax.Program [located (Syntax.Define "main" (located (Syntax.Tuple [located Syntax.Fresh, located Syntax.Fresh])))]
        first = UUID.fromWords 0 0 0 1
        second = UUID.fromWords 0 0 0 2
        (result,rest) = State.runState (E.evaluateProgramWith Fresh.fromList program) [first,second]
    rest `H.shouldBe` []
    env <- checked result
    fmap (map E.renderValue) (E.lookupName env ["main"]) `H.shouldBe`
      Right ["[tag \"00000000-0000-0000-0000-000000000001\", tag \"00000000-0000-0000-0000-000000000002\"]"]
  H.it "checks failed calls without imposing a failed use on the module" $
    outputs (base ++ "assert empty one(3) ok = two(x) main = x") "main" `H.shouldReturn` ["2"]
  H.it "absence checks cannot hide satisfiable constrained results" $
    rejects (base ++ "assert empty one(x)") "symbolic input"
  H.it "absence checks reject returned empty and false values" $ do
    rejects "assert empty {}" "Emptiness assertion failed"
    rejects "assert empty false" "Emptiness assertion failed"
  H.it "absence checks cannot accept stopped work" $
    rejects (base ++ "assert empty x(1)") "symbolic target"
  H.it "rechecks earlier assertions after narrowing their output sets" $
    rejects (base ++ "pick = {1 => 10; 2 => 20} y = pick(x) both = {0 => 10; 0 => 20} assert y == both(0) ok = two(x)") "after binding refinement"
  H.it "rechecks unacknowledged empty-relation bindings after narrowing" $
    rejects (base ++ "pick = {1 => {}; 2 => 20} y = pick(x) ok = one(x)") "explicit empty declaration after binding refinement"
  H.it "a failed bare assertion cannot supply a desired assignment" $
    rejects (base ++ "assert x == 1") "representations differ"
  H.it "strict direct calls can hide solved call-local inputs" $
    outputs "one = {1 => true} assert one(?local) == true main = one(?fresh)" "main"
      `H.shouldReturn` ["true"]
  H.it "independent-use orderings yield the same inferred value" $ do
    let before = base ++ "pick = {1 => 10; 2 => 20} y = pick(x) ok = two(alias) main = [x,y]"
        after = base ++ "pick = {1 => 10; 2 => 20} ok = two(alias) y = pick(x) main = [x,y]"
    first <- outputs before "main"
    outputs after "main" `H.shouldReturn` first

  H.it "free allocates independent variables while aliases preserve sharing" $
    outputs "x = free alias = x y = free one = {1=>true} two = {2=>true} a = one(alias) b = two(y) main = [x,alias,y]" "main"
      `H.shouldReturn` ["[1, 1, 2]"]
  H.it "independently fresh variables may later unify" $
    outputs "x = free y = free eq = {[?a,?a]=>true} same = eq([x,y]) one = {1=>true} ok = one(x) main = [x,y]" "main"
      `H.shouldReturn` ["[1, 1]"]
  H.it "anonymous occurrences are distinct while named parameters repeat" $
    outputs "main = [?x, free, ?x, free]" "main"
      `H.shouldReturn` ["[?v0 (unrestricted), ?v1 (unrestricted), ?v0 (unrestricted), ?v2 (unrestricted)]"]
  H.it "a free occurrence is shared across alternative module contexts" $ do
    env <- environment "x = free choices = {1=>true;2=>false} selected = choices(x) y = free alias = y"
    query <- checked (Parser.parseExpression "query" "alias")
    result <- checked (E.evaluateExpressionOutcome env query)
    case E.inspectOutcome result of
      E.ConstrainedResults _ answers [] ->
        map (E.inspectValue . E.constrainedValue . E.inspectConstrained) (NonEmpty.toList answers)
          `H.shouldBe` [E.LogicalVariable 1,E.LogicalVariable 1]
      other -> H.expectationFailure (show other)
  H.it "identical diagnostic spans do not merge free occurrences" $ do
    let spanOfNode = Syntax.Span "same" (Syntax.Position 1 1) (Syntax.Position 1 1)
        located = Syntax.Located spanOfNode
        ast = Syntax.Program [located (Syntax.Define "main" (located (Syntax.Tuple [located Syntax.Free, located Syntax.Free])))]
    env <- checked (E.evaluateProgram ast)
    fmap (map E.renderValue) (E.lookupName env ["main"]) `H.shouldBe`
      Right ["[?v0 (unrestricted), ?v1 (unrestricted)]"]
  H.it "free inside an association is an anonymous local parameter" $
    outputs "wildcards = {[free,free]=>true} assert wildcards([1,2]) == true main = wildcards([3,4])" "main"
      `H.shouldReturn` ["true"]
  H.it "anonymous output parameters freshen on each rule application" $
    outputs "factory = {0=>free} x = factory(0) y = factory(0) one = {1=>true} two = {2=>true} a = one(x) b = two(y) main = [x,y]" "main"
      `H.shouldReturn` ["[1, 2]"]
  H.it "free on both association sides does not imply identity" $
    outputs "independent = {free=>free} value = independent(5) one = {1=>true} ok = one(value) main = value" "main"
      `H.shouldReturn` ["1"]
  H.it "an unused anonymous parameter is irrelevant to a selected branch" $
    outputs "cond = {[true,?chosen,?other]=>?chosen;[false,?other,?chosen]=>?chosen} main = cond([true,5,free])" "main"
      `H.shouldReturn` ["5"]

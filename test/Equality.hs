-- | Assertions compare existing results; they never solve for favorable values.
module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.UUID as UUID
import qualified Exfol.Evaluator as Evaluator
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as Hspec

checked :: String -> Either String ()
checked source = do
  program <- either (Left . Parser.renderError) Right (Parser.parseProgram "assertions.exfol" source)
  let supply = [UUID.fromWords 0 0 0 n | n <- [1 .. 8]]
      result = State.evalState (Evaluator.evaluateProgramWith Fresh.fromList program) supply
  either (Left . Evaluator.renderError) (const (Right ())) result

rejects :: String -> String -> Hspec.Expectation
rejects source fragment = checked source `Hspec.shouldSatisfy` matches
  where
    matches (Left problem) = fragment `List.isInfixOf` problem
    matches _ = False

main :: IO ()
main = Hspec.hspec $ do
  Hspec.describe "Equality assertions" $ do
    mapM_ (\expression -> Hspec.it ("reflexive: " ++ expression) $
      checked ("assert " ++ expression ++ " == " ++ expression) `Hspec.shouldBe` Right ())
      ["true", "false", "-42", "\"hello\"", "[]", "[true, 4, \"x\"]", "{}", "{ 1 => 2 }", "{ 1 => { 2 => 3 } }"]
    mapM_ (\(left, right) -> Hspec.it ("different representations: " ++ left ++ " == " ++ right) $
      rejects ("assert " ++ left ++ " == " ++ right) "Equality assertion failed")
      [("true", "false"), ("1", "2"), ("1", "\"1\""), ("true", "1"),
       ("[]", "[1]"), ("[1, 2]", "[1, 3]"), ("{}", "[]"),
       ("{ 1 => 2 }", "{ 1 => 3 }"), ("{ 1 => 2 }", "{ 2 => 2 }"),
       ("{ 1 => 2; 1 => 3 }", "{ 1 => 2 }"),
       ("{ 1 => { 2 => 3 } }", "{ 1 => { 2 => 4 } }")]
    Hspec.it "compares association sets independently of order and duplicates" $
      checked "assert { 1 => 2; 3 => 4; 1 => 2 } == { 3 => 4; 1 => 2 }" `Hspec.shouldBe` Right ()
    Hspec.it "compares constructed compositions extensionally" $
      checked "assert ({ 1 => 2; 1 => 3 } then { 2 => 4; 3 => 4 }) == { 1 => 4 }" `Hspec.shouldBe` Right ()
    Hspec.it "compares cofinite domain guards exactly" $
      checked "f = { 1 => 2 } assert unless (unless f) == if f" `Hspec.shouldBe` Right ()
    Hspec.it "distinguishes an identity hole from global identity" $
      rejects "assert unless { 1 => 2 } == { ?x => ?x }" "Equality assertion failed"
    Hspec.it "compares double converse including identity exceptions" $
      checked "f = { 1 => 2 } else { ?x => ?x } assert converse (converse f) == f" `Hspec.shouldBe` Right ()
    Hspec.it "can check an empty result without an empty declaration" $
      checked "assert ({ 1 => 2 } then { 3 => 4 }) == {}" `Hspec.shouldBe` Right ()
    Hspec.it "treats a returned empty relation as a value" $
      checked "f = { 1 => {} } assert f(1) == {}" `Hspec.shouldBe` Right ()
    Hspec.it "does not equate two failed lookups" $
      rejects "f = { 1 => 2 } assert f(3) == f(4)" "has no left result"
    Hspec.it "reports right-operand failure distinctly" $
      rejects "f = { 1 => 2 } assert 2 == f(3)" "has no right result"
    Hspec.it "compares complete alternative sets" $
      checked "f = { 0 => 1; 0 => 2 } g = { 0 => 2; 0 => 1; 0 => 1 } assert f(0) == g(0)" `Hspec.shouldBe` Right ()
    Hspec.it "does not choose a single matching alternative" $
      rejects "f = { 0 => 1; 0 => 2 } assert f(0) == 1" "Equality assertion failed"
    Hspec.it "does not create a name or require a main binding" $
      checked "assert 1 == 1; assert 2 == 2;" `Hspec.shouldBe` Right ()
    Hspec.it "uses sequential lexical scope inside modules" $
      checked "x = 1 M { x = 2 assert x == 2 } assert x == 1" `Hspec.shouldBe` Right ()
    Hspec.it "checks assertions in otherwise unused modules" $
      rejects "M { assert true == false }" "Equality assertion failed"
    Hspec.it "does not allow forward references" $
      rejects "assert later == 1 later = 1" "Unbound name"
    Hspec.it "reports the assertion source position and compared outputs" $ do
      rejects "x = 1\nassert x == 2" "assertions.exfol:2:1:"
      rejects "assert 1 == 2" "left outputs: [1]"
      rejects "assert 1 == 2" "right outputs: [2]"
    Hspec.it "keeps nominal tags and aliases equal" $
      checked "tag = new alias = tag assert tag == alias" `Hspec.shouldBe` Right ()
    Hspec.it "does not merge distinct nominal tags" $
      rejects "A { tag = new } B { tag = new } assert A.tag == B.tag" "Equality assertion failed"
    Hspec.it "evaluates fresh operands independently" $
      rejects "assert new == new" "Equality assertion failed"
    Hspec.it "does not equate a tag to its UUID text" $
      rejects "tag = new assert tag == \"00000000-0000-0000-0000-000000000001\"" "Equality assertion failed"
  Hspec.describe "Symbolic representation equality" $ do
    Hspec.it "proves alpha-equivalent first-order rules" $
      checked "assert { ?x => [?x, ?x] } == { ?renamed => [?renamed, ?renamed] }" `Hspec.shouldBe` Right ()
    Hspec.it "normalizes rule ordering before comparing" $
      checked "assert { ?x => 1; ?y => 2 } == { ?a => 2; ?b => 1 }" `Hspec.shouldBe` Right ()
    Hspec.it "proves normalized symbolic composition" $
      checked "assert ({ ?x => [?x, ?x] } then { [?a, ?b] => ?b }) == { ?v => ?v }" `Hspec.shouldBe` Right ()
    Hspec.it "distinguishes a symbolic rule representation from an empty table" $
      rejects "assert { ?x => 1 } == {}" "Equality assertion failed"
    Hspec.it "rejects different representations even when they denote equivalent relations" $
      rejects "a = { ?x => [?x, ?x] } b = { ?x => [?x, ?x]; 1 => [1, 1] } assert a == b" "representations differ"
    Hspec.it "does not invoke a prover for differing symbolic expressions" $
      rejects "assert { ?x => 1 } == { ?x => 2 }" "representations differ"
    Hspec.it "proves reflexivity of the same shared unknown" $
      checked "f = { 1 => ?x } x = f(1) assert x == x" `Hspec.shouldBe` Right ()
    Hspec.it "compares an unknown literally without instantiating it" $
      rejects "f = { 1 => ?x } x = f(1) assert x == 5" "representations differ"
    Hspec.it "distinguishes logical variable identities without deciding their possible values" $
      rejects "f = { 1 => ?x } x = f(1) y = f(1) assert x == y" "representations differ"
    Hspec.it "compares differing tuple fields literally despite unknown fields" $
      rejects "f = { 1 => ?x } x = f(1) y = f(1) assert [x, 1] == [y, 2]" "Equality assertion failed"
    Hspec.it "does not substitute a concrete alternative for a symbolic variable" $
      rejects "f = { 1 => ?x } x = f(1) choices = { 0 => 1; 0 => 2 } assert x == choices(0)" "representations differ"
    Hspec.it "exposes proof results separately from representation equality" $ do
      let comparison = do
            p <- either (Left . Parser.renderError) Right (Parser.parseProgram "proof" "a = { ?x => 1 } b = { ?x => 2 }")
            environment <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateProgram p)
            xs <- either (Left . Evaluator.renderError) Right (Evaluator.lookupName environment ["a"])
            ys <- either (Left . Evaluator.renderError) Right (Evaluator.lookupName environment ["b"])
            pure (Evaluator.compareResults xs ys)
      comparison `Hspec.shouldBe` Right (Evaluator.Undetermined "semantic equality of differing symbolic rule sets is not implemented")

    Hspec.it "can represent a symbolic request without executing it" $
      checked "tag = new f = { ?x => 1 } alias = f assert [tag, f, [1]] == [tag, alias, [1]]" `Hspec.shouldBe` Right ()
    Hspec.it "does not interpret a symbolic request to compare its result" $
      rejects "tag = new assert [tag, 1] == 1" "representations differ"
    Hspec.it "keeps a diagnostic comparison unprovable while literal comparison differs" $ do
      let results = do
            p <- either (Left . Parser.renderError) Right (Parser.parseProgram "proof" "a = { ?x => [?x, ?x] } b = { ?x => [?x, ?x]; 1 => [1, 1] }")
            environment <- either (Left . Evaluator.renderError) Right (Evaluator.evaluateProgram p)
            xs <- either (Left . Evaluator.renderError) Right (Evaluator.lookupName environment ["a"])
            ys <- either (Left . Evaluator.renderError) Right (Evaluator.lookupName environment ["b"])
            pure (Evaluator.equalResultSets xs ys, Evaluator.compareResults xs ys)
      results `Hspec.shouldBe` Right (False, Evaluator.Undetermined "semantic equality of differing symbolic rule sets is not implemented")

  Hspec.describe "Output-emptiness assertions" $ do
    Hspec.it "checks unequal arguments through eq without declaring a failed binding" $
      checked "yes = { ?v => ?v } eq = { [?x, ?x] => yes } assert empty eq([3, 5])" `Hspec.shouldBe` Right ()
    Hspec.it "checks lookup on an empty relation" $
      checked "empty no assert empty no(1)" `Hspec.shouldBe` Right ()
    Hspec.it "checks an empty composition followed by lookup" $
      checked "assert empty ({ 1 => 2 } then { 3 => 4 })(1)" `Hspec.shouldBe` Right ()
    Hspec.it "supports module scope without binding a name" $
      checked "M { f = { 1 => 2 } assert empty f(3); } assert empty M.f(3)" `Hspec.shouldBe` Right ()
    Hspec.it "rejects an actual output" $
      rejects "assert empty { 1 => false }(1)" "Emptiness assertion failed"
    Hspec.it "does not mistake a returned empty relation for absent outputs" $
      rejects "assert empty {}" "a returned empty relation is still a value"
    Hspec.it "does not mistake an empty tuple for absent outputs" $
      rejects "assert empty []" "Emptiness assertion failed"
    Hspec.it "a successful free variable is nonempty, even without a concrete assignment" $
      rejects "free = { 0 => ?x } assert empty free(0)" "Emptiness assertion failed"
    Hspec.it "does not accept unresolved equality as proved empty" $
      rejects "free = { 0 => ?x } x = free(0) eq = { [?a, ?a] => true } assert empty eq([x, 5])" "symbolic input"
    Hspec.it "does not accept unbound-name errors as emptiness" $
      rejects "assert empty missing(1)" "Unbound name"
    Hspec.it "keeps checked empty-relation declarations distinct" $
      rejects "f = { 1 => 2 } empty no = f(3)" "failed lookup is not that value"

  Hspec.describe "Diagnostic equality acceptance policies" $ do
    Hspec.it "accepts a proved equality under either policy" $ do
      Evaluator.applyEqualityPolicy Evaluator.RequireProof Evaluator.ProvenEqual
        `Hspec.shouldBe` Right Evaluator.ProvenEqual
      Evaluator.applyEqualityPolicy Evaluator.PermitUnprovable Evaluator.ProvenEqual
        `Hspec.shouldBe` Right Evaluator.ProvenEqual
    Hspec.it "rejects a proved inequality under either policy" $ do
      Evaluator.applyEqualityPolicy Evaluator.RequireProof Evaluator.ProvenDifferent
        `Hspec.shouldBe` Left Evaluator.ProvenDifferent
      Evaluator.applyEqualityPolicy Evaluator.PermitUnprovable Evaluator.ProvenDifferent
        `Hspec.shouldBe` Left Evaluator.ProvenDifferent
    Hspec.it "permits unprovable only explicitly and preserves its status and reason" $ do
      let unknown = Evaluator.Undetermined "residual constraints"
      Evaluator.applyEqualityPolicy Evaluator.RequireProof unknown `Hspec.shouldBe` Left unknown
      Evaluator.applyEqualityPolicy Evaluator.PermitUnprovable unknown `Hspec.shouldBe` Right unknown

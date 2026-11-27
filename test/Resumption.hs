module Main (main) where

import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Exfol.Evaluator as E
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Test.Hspec as Hspec

success :: Show e => Either e a -> IO a
success (Right value) = pure value
success (Left problem) = Hspec.expectationFailure (show problem) >> fail (show problem)

expression :: String -> IO (Syntax.Located Syntax.Expression)
expression = success . Parser.parseExpression "refinement.exfol"

environment :: String -> IO E.Environment
environment source = success (Parser.parseProgram "resume.exfol" source) >>= success . E.evaluateProgram

query :: E.Environment -> String -> IO E.EvaluationOutcome
query env source = expression source >>= success . E.evaluateExpressionOutcome env

residual :: E.EvaluationOutcome -> IO E.Residual
residual result = case E.inspectOutcome result of
  E.IncompleteResults _ work -> pure (NonEmpty.head work)
  E.ConstrainedResults _ _ (work:_) -> pure work
  _ -> Hspec.expectationFailure (E.renderOutcome result) >> fail "expected residual"

values :: E.EvaluationOutcome -> [String]
values result = case E.inspectOutcome result of
  E.CompleteResults xs -> map E.renderValue (NonEmpty.toList xs)
  E.ConstrainedResults xs cs _ -> map E.renderValue xs ++ map (E.renderValue . E.constrainedValue . E.inspectConstrained) (NonEmpty.toList cs)
  E.IncompleteResults xs _ -> map E.renderValue xs
  E.ProvedFailure -> []

refine :: E.Residual -> [(Int,String)] -> IO E.EvaluationOutcome
refine work assignments = do
  equations <- traverse (\(identifier,source) -> (,) identifier <$> expression source) assignments
  success (E.resumeResidual work equations)

main :: IO ()
main = Hspec.hspec $ do
  Hspec.describe "Explicit residual resumption" $ do
    Hspec.it "retains a declaration constraint's operation and output while an operand is stopped" $ do
      env <- environment "x=free"
      parsed <- success (Parser.parseProgram "clause" "y=7 where y=x(1)")
      body <- case parsed of
        Syntax.Program [Syntax.Located _ (Syntax.Define _ expressionNode)] -> pure expressionNode
        _ -> fail "expected one constrained definition"
      work <- success (E.evaluateExpressionOutcome env body) >>= residual
      accepted <- refine work [(0,"{1=>7}")]
      values accepted `Hspec.shouldBe` ["7"]
      rejected <- refine work [(0,"{1=>8}")]
      E.outcomeExistence rejected `Hspec.shouldBe` E.CertainlyEmpty

    Hspec.it "resumes an unknown target to a concrete answer" $ do
      env <- environment "seed = {0 => ?x} x = seed(0)"
      work <- query env "x(1)" >>= residual
      result <- refine work [(0,"{1=>5}")]
      values result `Hspec.shouldBe` ["5"]
      E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty
    Hspec.it "proves failure when a supplied target has no matching input" $ do
      env <- environment "seed = {0=>?x} x = seed(0)"
      work <- query env "x(1)" >>= residual
      result <- refine work [(0,"{2=>5}")]
      E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
    Hspec.it "agrees between staged and joint refinement" $ do
      env <- environment "seed = {0=>?x} x = seed(0) y = seed(0)"
      work <- query env "(x then y)(1)" >>= residual
      partial <- refine work [(0,"{1=>2}")] >>= residual
      staged <- refine partial [(1,"{2=>3}")]
      joint <- refine work [(0,"{1=>2}"),(1,"{2=>3}")]
      E.equalOutcomeRepresentations staged joint `Hspec.shouldBe` True
      values staged `Hspec.shouldBe` ["3"]
    Hspec.it "rejects conflicting duplicate equations rather than overwriting" $ do
      env <- environment "seed = {0=>?x} x = seed(0)"
      work <- query env "x(1)" >>= residual
      result <- refine work [(0,"{1=>2}"),(0,"{1=>3}")]
      E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
    Hspec.it "rejects assignments outside the snapshot scope" $ do
      env <- environment "seed = {0=>?x} x = seed(0)"
      work <- query env "x(1)" >>= residual
      term <- expression "5"
      E.resumeResidual work [(99,term)] `Hspec.shouldSatisfy` either (const True) (const False)
    Hspec.it "does not retry unchanged work automatically" $ do
      env <- environment "seed = {0=>?x} x = seed(0)"
      work <- query env "x(1)" >>= residual
      result <- refine work [] >>= residual
      E.equalResidualRepresentations work result `Hspec.shouldBe` True
    Hspec.it "cannot allocate a fresh tag from an assignment" $ do
      env <- environment "seed = {0=>?x} x = seed(0)"
      work <- query env "x(1)" >>= residual
      term <- expression "new"
      E.resumeResidual work [(0,term)] `Hspec.shouldSatisfy` either (const True) (const False)
  Hspec.describe "Symbolic domains and overlays" $ do
    Hspec.it "overlays a repeated-parameter domain and a fallback" $ do
      env <- environment "primary = {[?x,?x]=>true} fallback = {?x=>false} both = primary else fallback"
      query env "both([1,1])" >>= (\r -> values r `Hspec.shouldBe` ["true"])
      query env "both([1,2])" >>= (\r -> values r `Hspec.shouldBe` ["false"])
      query env "both(5)" >>= (\r -> values r `Hspec.shouldBe` ["false"])
    Hspec.it "uses successful false and empty outputs for domain membership" $ do
      env <- environment "primary = {[?x,?x]=>{}} excluded = unless primary"
      query env "excluded([1,1])" >>= (\r -> E.outcomeExistence r `Hspec.shouldBe` E.CertainlyEmpty)
      query env "excluded([1,2])" >>= (\r -> values r `Hspec.shouldBe` ["[1, 2]"])
    Hspec.it "resumes both sides of a symbolic domain exclusion" $ do
      env <- environment "seed = {0=>?x} x = seed(0) primary = {[?x,?x]=>false}"
      work <- query env "(unless primary)(x)" >>= residual
      yes <- refine work [(0,"[1,2]")]
      no <- refine work [(0,"[1,1]")]
      values yes `Hspec.shouldBe` ["[1, 2]"]
      E.outcomeExistence no `Hspec.shouldBe` E.CertainlyEmpty
    Hspec.it "eagerly composes rules with cofinite identity exceptions" $ do
      env <- environment "primary = {[?x,?x]=>true} hole = unless {true=>false} empty composed = primary then hole"
      query env "composed([1,1])" >>= (\r -> E.outcomeExistence r `Hspec.shouldBe` E.CertainlyEmpty)
    Hspec.it "composes guarded domains and specializes their exclusions" $ do
      env <- environment "pair = {[?x,?x]=>true} one = (unless pair) then {1=>5} assert one == {1=>5}"
      query env "one(1)" >>= (\r -> values r `Hspec.shouldBe` ["5"])

    Hspec.it "recognizes a nonempty double complement with a structural witness" $ do
      env <- environment "pair = {[?x,?x]=>true} both = unless (unless pair)"
      query env "both([1,1])" >>= (\r -> values r `Hspec.shouldBe` ["[1, 1]"])
    Hspec.it "preserves guard-local binders through composition and converse" $ do
      env <- environment "pair = {[?x,?x]=>true} r = (unless pair) then {[?x,?y]=>[?y,?x]} back = converse r"
      query env "back([1,2])" >>= (\r -> values r `Hspec.shouldBe` ["[2, 1]"])
      query env "back([1,1])" >>= (\r -> E.outcomeExistence r `Hspec.shouldBe` E.CertainlyEmpty)
    Hspec.it "keeps eliminated-branch explanations outside empty semantics" $ do
      env <- environment "seed = {0=>?x} x = seed(0) same = {[?a,?a]=>true}"
      result <- query env "same([x,[x]])"
      E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
      E.outcomeDiagnostics result `Hspec.shouldSatisfy` (not . null)
      let stripped = E.stripOutcomeDiagnostics result
      E.outcomeDiagnostics stripped `Hspec.shouldBe` []
      E.equalOutcomeRepresentations result stripped `Hspec.shouldBe` True
    Hspec.it "explains a guard-eliminated branch after resumption" $ do
      env <- environment "seed = {0=>?x} x = seed(0) pair = {[?a,?a]=>false}"
      work <- query env "(unless pair)(x)" >>= residual
      result <- refine work [(0,"[1,1]")]
      E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
      E.outcomeDiagnostics result `Hspec.shouldSatisfy` (not . null)

  Hspec.describe "Quantified exclusion boundary" $ do
    Hspec.it "does not choose a witness for an excluded relation's output-only parameters" $ do
      env <- environment "pair = {[?x,?x]=>true} combined = pair else {?x=>false} back = converse combined"
      result <- query env "(unless back)(false)"
      E.outcomeExistence result `Hspec.shouldBe` E.ExistenceUndetermined
      _ <- residual result
      pure ()
    Hspec.it "preserves a complementary residual alongside the known matching branch" $ do
      env <- environment "seed = {0=>?x} x = seed(0) pair = {[?a,?a]=>true} combined = pair else {?b=>false}"
      result <- query env "combined(x)"
      case E.inspectOutcome result of
        E.ConstrainedResults _ known pending -> do
          length (NonEmpty.toList known) `Hspec.shouldBe` 1
          length pending `Hspec.shouldBe` 1
        other -> Hspec.expectationFailure (show other)
  Hspec.describe "Finite reference for symbolic guards and overlay" $
    mapM_ (\(first,second,input) -> Hspec.it (show (first,second,input)) $ do
      env <- environment ("f = " ++ first ++ " g = " ++ second)
      left <- values <$> query env ("f(" ++ input ++ ")")
      right <- values <$> query env ("g(" ++ input ++ ")")
      actual <- values <$> query env ("(f else g)(" ++ input ++ ")")
      List.sort (List.nub actual) `Hspec.shouldBe` List.sort (List.nub (if null left then right else left))
      positive <- values <$> query env ("(if f)(" ++ input ++ ")")
      negative <- values <$> query env ("(unless f)(" ++ input ++ ")")
      inputValues <- values <$> query env input
      positive `Hspec.shouldBe` (if null left then [] else inputValues)
      negative `Hspec.shouldBe` (if null left then inputValues else []))
      [(first,second,input)
      | first <- ["{[?x,?x]=>true}","{[?x,?y]=>[?y,?x]}","{?x=>[?x,?x]}","{1=>false;2=>{}}"]
      , second <- ["{?x=>false}","{[?x,?x]=>?x}","{1=>true}","unless {1=>false}"]
      , input <- ["0","1","2","[]","[1,1]","[1,2]","[[1],[1]]","{}"]]

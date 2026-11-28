-- | Result-contract tests exercise real parsed programs/expressions, rather than
-- constructing possibly malformed residuals or claiming unresolved success.
module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.List as List
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.UUID as UUID
import qualified Exfol.Evaluator as E
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Test.Hspec as Hspec

environment :: String -> Either String E.Environment
environment source = do
  program <- either (Left . Parser.renderError) Right (Parser.parseProgram "residual.exfol" source)
  either (Left . E.renderError) Right (E.evaluateProgram program)

expression :: String -> Either String (Syntax.Located Syntax.Expression)
expression = either (Left . Parser.renderError) Right . Parser.parseExpression "query.exfol"

outcome :: String -> String -> Either String E.EvaluationOutcome
outcome source query = do
  env <- environment source
  node <- expression query
  either (Left . E.renderError) Right (E.evaluateExpressionOutcome env node)

success :: Either String a -> IO a
success (Right value) = pure value
success (Left problem) = Hspec.expectationFailure problem >> fail problem

parts :: E.EvaluationOutcome -> ([E.Value], [E.Residual])
parts result = case E.inspectOutcome result of
  E.ProvedFailure -> ([], [])
  E.CompleteResults values -> (NonEmpty.toList values, [])
  E.IncompleteResults values residuals -> (values, NonEmpty.toList residuals)
  E.ConstrainedResults values _ residuals -> (values,residuals)

shared :: String
shared = "seed = { 0 => ?x } x = seed(0) alias = x accept = { 1 => true }"

main :: IO ()
main = Hspec.hspec $ Hspec.describe "Residual-result contract" $ do
  Hspec.it "distinguishes concrete success from absent lookup results" $ do
    yes <- success (outcome "f = { 1 => false }" "f(1)")
    no <- success (outcome "f = { 1 => false }" "f(2)")
    E.outcomeExistence yes `Hspec.shouldBe` E.CertainlyNonempty
    map E.renderValue (fst (parts yes)) `Hspec.shouldBe` ["false"]
    E.outcomeExistence no `Hspec.shouldBe` E.CertainlyEmpty
    snd (parts no) `Hspec.shouldSatisfy` null
  Hspec.it "a returned empty relation is a successful value" $ do
    result <- success (outcome "f = { 1 => {} }" "f(1)")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["{}"]
  Hspec.it "an unrestricted output variable is successful, not stopped work" $ do
    result <- success (outcome "f = { 1 => [?x, ?x] }" "f(1)")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["[?v0 (unrestricted), ?v0 (unrestricted)]"]
    snd (parts result) `Hspec.shouldSatisfy` null
  Hspec.it "unknown membership is neither proved failure nor successful output" $ do
    result <- success (outcome shared "x(1)")
    E.outcomeExistence result `Hspec.shouldBe` E.ExistenceUndetermined
    fst (parts result) `Hspec.shouldSatisfy` null
    length (snd (parts result)) `Hspec.shouldBe` 1
  Hspec.it "retains resolved operands, shared variables, and a located stopping reason" $ do
    result <- success (outcome shared "x(1)")
    case snd (parts result) of
      [pending] -> do
        let view = E.inspectResidual pending
        case E.residualContext view of
          E.RefinedVariables [0] [] [] [(subject,[Syntax.RelationKind])] [] -> E.inspectValue subject `Hspec.shouldBe` E.LogicalVariable 0
          other -> Hspec.expectationFailure (show other)
        case stripContext (E.residualComputation view) of
          E.LookupComputation (E.ValueOperand target) (E.ValueOperand input) -> do
            E.inspectValue target `Hspec.shouldBe` E.LogicalVariable 0
            E.renderValue input `Hspec.shouldBe` "1"
          other -> Hspec.expectationFailure (show other)
        case E.residualDiagnostics view of
          [E.StopDiagnostic location reason] -> do
            Syntax.file location `Hspec.shouldBe` "query.exfol"
            Syntax.start location `Hspec.shouldBe` Syntax.Position 1 1
            reason `Hspec.shouldContain` "symbolic target"
          other -> Hspec.expectationFailure (show other)
      other -> Hspec.expectationFailure (show other)
  Hspec.it "known success does not imply all alternatives have been determined" $ do
    result <- success (outcome "choices = { 0 => 1; 0 => ?x } accept = { 1 => true }" "accept(choices(0))")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["true"]
    length (snd (parts result)) `Hspec.shouldBe` 0
    case E.inspectOutcome result of
      E.ConstrainedResults _ conditional [] -> length (NonEmpty.toList conditional) `Hspec.shouldBe` 1
      other -> Hspec.expectationFailure (show other)
  Hspec.it "propagates a stopped child through tuple construction" $ do
    result <- success (outcome shared "[x(1), x]")
    E.outcomeExistence result `Hspec.shouldBe` E.ExistenceUndetermined
    case snd (parts result) of
      [pending] -> case stripContext (E.residualComputation (E.inspectResidual pending)) of
        E.TupleComputation [E.LookupComputation _ _, E.ValueOperand input] ->
          E.inspectValue input `Hspec.shouldBe` E.LogicalVariable 0
        other -> Hspec.expectationFailure (show other)
      other -> Hspec.expectationFailure (show other)
  Hspec.it "does not lose correlation between stopped tuple elements" $ do
    result <- success (outcome shared "[x(1), alias(1)]")
    case snd (parts result) of
      [pending] -> do
        let view = E.inspectResidual pending
        case E.residualContext view of
          E.RefinedVariables [0] [] [] [(subject,[Syntax.RelationKind])] [] -> E.inspectValue subject `Hspec.shouldBe` E.LogicalVariable 0
          other -> Hspec.expectationFailure (show other)
        case stripContext (E.residualComputation view) of
          E.TupleComputation [a, b] -> a `Hspec.shouldBe` b
          other -> Hspec.expectationFailure (show other)
      other -> Hspec.expectationFailure (show other)
  Hspec.it "a proven failed tuple component eliminates the entire combination" $ do
    result <- success (outcome shared "[accept(x), accept(2)]")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
  Hspec.it "retains an unresolved child used as a later lookup argument" $ do
    result <- success (outcome shared "accept(x(1))")
    E.outcomeExistence result `Hspec.shouldBe` E.ExistenceUndetermined
    case snd (parts result) of
      [pending] -> case stripContext (E.residualComputation (E.inspectResidual pending)) of
        E.LookupComputation _ (E.LookupComputation _ _) -> pure ()
        other -> Hspec.expectationFailure (show other)
      other -> Hspec.expectationFailure (show other)
  Hspec.it "does not mistake a symbolic target for a definite nonrelation" $ do
    result <- success (outcome shared "x(1)")
    E.outcomeExistence result `Hspec.shouldBe` E.ExistenceUndetermined
  Hspec.it "known nonrelation application remains an error" $
    outcome shared "5(1)" `Hspec.shouldSatisfy` either (List.isInfixOf "Expected a relation") (const False)
  Hspec.it "unbound names are errors rather than residuals" $
    outcome shared "missing(x)" `Hspec.shouldSatisfy` either (List.isInfixOf "Unbound name") (const False)
  Hspec.it "a universal symbolic domain has empty complement" $ do
    result <- success (outcome "f = { ?x => 1 }" "unless f")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["{}"]
    snd (parts result) `Hspec.shouldSatisfy` null
  Hspec.it "symbolic overlay removes a fallback shadowed everywhere" $ do
    result <- success (outcome "f = { ?x => 1 }" "f else { 2 => 3 }")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["{ ?p0 => 1 }"]
  Hspec.it "a proved empty symbolic guard composes to empty" $ do
    result <- success (outcome "f = { ?x => 1 }" "(unless f) then { 2 => 3 }")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["{}"]
  Hspec.it "required source bindings reject stopped computations" $
    environment (shared ++ " main = x(1)") `Hspec.shouldSatisfy`
      either (List.isInfixOf "symbolic target") (const False)
  Hspec.it "bare assertion does not accept an unresolved lookup as a value" $
    environment (shared ++ " assert accept(x) == true") `Hspec.shouldSatisfy`
      either (List.isInfixOf "symbolic input") (const False)
  Hspec.it "stripping diagnostics preserves existence and representation equality" $ do
    result <- success (outcome shared "[x(1), x]")
    let stripped = E.stripOutcomeDiagnostics result
    E.outcomeExistence stripped `Hspec.shouldBe` E.outcomeExistence result
    E.equalOutcomeRepresentations result stripped `Hspec.shouldBe` True
    map (E.residualDiagnostics . E.inspectResidual) (snd (parts stripped)) `Hspec.shouldBe` [[]]
  Hspec.it "source locations and lexical aliases do not change residual representations" $ do
    env <- success (environment shared)
    left <- success (expression "accept(x)")
    right <- success (expression "\n  accept(alias)")
    a <- success (either (Left . E.renderError) Right (E.evaluateExpressionOutcome env left))
    b <- success (either (Left . E.renderError) Right (E.evaluateExpressionOutcome env right))
    E.equalOutcomeRepresentations a b `Hspec.shouldBe` True
  Hspec.it "the residual snapshot retains lexical values" $ do
    result <- success (outcome shared "x(1)")
    case snd (parts result) of
      [pending] -> fmap (map E.renderValue) (E.lookupName (E.residualEnvironment pending) ["alias"])
        `Hspec.shouldBe` Right ["?v0 (unrestricted)"]
      other -> Hspec.expectationFailure (show other)
  Hspec.it "resolved fresh operands run once and are retained without replay" $ do
    env <- success (environment shared)
    node <- success (expression "[x(1), new]")
    let first = UUID.fromWords 0 0 0 1
        second = UUID.fromWords 0 0 0 2
        (actual, rest) = State.runState (E.evaluateExpressionOutcomeWith Fresh.fromList env node) [first, second]
    rest `Hspec.shouldBe` [second]
    case actual of
      Right (result, updated) -> do
        case snd (parts result) of
          [pending] -> case stripContext (E.residualComputation (E.inspectResidual pending)) of
            E.TupleComputation [_, E.ValueOperand tag] ->
              E.renderValue tag `Hspec.shouldBe` "tag \"00000000-0000-0000-0000-000000000001\""
            other -> Hspec.expectationFailure (show other)
          other -> Hspec.expectationFailure (show other)
        fresh <- success (expression "new")
        let repeated = State.evalState (E.evaluateExpressionOutcomeWith Fresh.fromList updated fresh) [first]
        repeated `Hspec.shouldSatisfy` either (List.isInfixOf "previously allocated" . E.renderError) (const False)
      Left problem -> Hspec.expectationFailure (E.renderError problem)
  Hspec.it "strict evaluation still stops before later effects after an unsupported child" $ do
    env <- success (environment shared)
    node <- success (expression "[x(1), new]")
    let first = UUID.fromWords 0 0 0 1
        (actual, rest) = State.runState (E.evaluateExpressionWith Fresh.fromList env node) [first]
    actual `Hspec.shouldSatisfy` either (List.isInfixOf "symbolic target" . E.renderError) (const False)
    rest `Hspec.shouldBe` [first]

  Hspec.it "a residual snapshot reserves logical IDs allocated by the stopped query" $ do
    env <- success (environment shared)
    query <- success (expression "seed(0)(1)")
    let evaluated = State.evalState (E.evaluateExpressionOutcomeWith Fresh.fromList env query) []
    case evaluated of
      Right (result, updated) -> case snd (parts result) of
        [pending] -> do
          case E.residualContext (E.inspectResidual pending) of
            E.RefinedVariables [1] [] [] [(subject,[Syntax.RelationKind])] [] -> E.inspectValue subject `Hspec.shouldBe` E.LogicalVariable 1
            other -> Hspec.expectationFailure (show other)
          next <- success (expression "seed(0)")
          let fromSnapshot = E.evaluateExpressionOutcome (E.residualEnvironment pending) next
              fromUpdated = E.evaluateExpressionOutcome updated next
          a <- success (either (Left . E.renderError) Right fromSnapshot)
          b <- success (either (Left . E.renderError) Right fromUpdated)
          map E.renderValue (fst (parts a)) `Hspec.shouldBe` ["?v2 (unrestricted)"]
          E.equalOutcomeRepresentations a b `Hspec.shouldBe` True
        other -> Hspec.expectationFailure (show other)
      Left problem -> Hspec.expectationFailure (E.renderError problem)
  Hspec.it "diagnostic rendering can change while residual representation remains equal" $ do
    result <- success (outcome shared "x(1)")
    let stripped = E.stripOutcomeDiagnostics result
    E.renderOutcome result `Hspec.shouldSatisfy` List.isInfixOf "stopped:"
    E.renderOutcome stripped `Hspec.shouldSatisfy` (not . List.isInfixOf "stopped:")
    E.equalOutcomeRepresentations result stripped `Hspec.shouldBe` True

  Hspec.it "partially evaluates a structural argument and preserves the caller variable" $ do
    result <- success (outcome (shared ++ " choose = { [true, ?a, ?b] => ?a; [false, ?a, ?b] => ?b }") "choose([true, [5, x], 0])")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["[5, ?v0 (unrestricted)]"]
    snd (parts result) `Hspec.shouldSatisfy` null
  Hspec.it "proves an unused unrestricted argument irrelevant to the selected result" $ do
    result <- success (outcome (shared ++ " choose = { [true, ?a, ?b] => ?a; [false, ?a, ?b] => ?b }") "choose([true, 5, x])")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["5"]
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty
    snd (parts result) `Hspec.shouldSatisfy` null
  Hspec.it "does not choose a conditional branch when its selector is unknown" $ do
    result <- success (outcome (shared ++ " choose = { [true, ?a, ?b] => ?a; [false, ?a, ?b] => ?b }") "choose([x, 5, 9])")
    fst (parts result) `Hspec.shouldSatisfy` null
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty
  Hspec.it "repeated parameters recognize aliases without equating independent unknowns" $ do
    let source = shared ++ " y = seed(0) same = { [?a, ?a] => true }"
    aliases <- success (outcome source "same([x, alias])")
    map E.renderValue (fst (parts aliases)) `Hspec.shouldBe` ["true"]
    distinct <- success (outcome source "same([x, y])")
    E.outcomeExistence distinct `Hspec.shouldBe` E.CertainlyNonempty
  Hspec.it "a later known mismatch excludes a rule after an uncertain equality" $ do
    result <- success (outcome (shared ++ " f = { [?a, ?a, true] => 1 }") "f([x, 5, false])")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
  Hspec.it "freshens output-only local parameters without capturing caller unknowns" $ do
    result <- success (outcome (shared ++ " f = { [?a, ?b] => [?a, ?fresh, ?fresh] }") "f([x, 5])")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["[?v0 (unrestricted), ?v1 (unrestricted), ?v1 (unrestricted)]"]
  Hspec.it "retains constrained outputs alongside known unconditional success" $ do
    result <- success (outcome (shared ++ " f = { ?a => 0; [?b, ?b] => 1 }") "f([x, 5])")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["0"]
    case E.inspectOutcome result of
      E.ConstrainedResults _ conditional [] ->
        map (E.renderValue . E.constrainedValue . E.inspectConstrained) (NonEmpty.toList conditional) `Hspec.shouldBe` ["1"]
      other -> Hspec.expectationFailure (show other)

  Hspec.it "an absent output variable can still constrain branch membership" $ do
    result <- success (outcome (shared ++ " f = { [true, ?a, ?a] => 5 }") "f([true, 5, x])")
    fst (parts result) `Hspec.shouldSatisfy` null
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty

  Hspec.it "eq returns yes as a closed symbolic relation without capturing its binders" $ do
    result <- success (outcome "yes = { ?v => ?v } eq = { [?a, ?a] => yes }" "eq([5, 5])")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["{ ?x => ?x }"]
    snd (parts result) `Hspec.shouldSatisfy` null
  Hspec.it "eq recognizes shared unknowns but retains a required refinement" $ do
    let source = shared ++ " yes = { ?v => ?v } eq = { [?a, ?a] => yes }"
    same <- success (outcome source "eq([x, alias])")
    map E.renderValue (fst (parts same)) `Hspec.shouldBe` ["{ ?x => ?x }"]
    needed <- success (outcome source "eq([x, 5])")
    E.outcomeExistence needed `Hspec.shouldBe` E.CertainlyNonempty
    different <- success (outcome source "eq([5, 6])")
    E.outcomeExistence different `Hspec.shouldBe` E.CertainlyEmpty
  Hspec.it "nested closed rules keep binders independent of matching outer parameters" $ do
    result <- success (outcome "f = { ?x => { ?x => ?x } }" "f(5)")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["{ ?x => ?x }"]
  Hspec.it "captured caller unknowns retain identity instead of becoming local binders" $ do
    result <- success (outcome shared "{ 0 => x }(0)")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["?v0 (unrestricted)"]

  Hspec.it "threads allocation context across successive successful queries" $ do
    env <- success (environment "seed = { 0 => [?x, ?x] }")
    query <- success (expression "seed(0)")
    let run environment' = State.evalState (E.evaluateExpressionOutcomeWith Fresh.fromList environment' query) []
    (first, updated) <- success (either (Left . E.renderError) Right (run env))
    (second, _) <- success (either (Left . E.renderError) Right (run updated))
    map E.renderValue (fst (parts first)) `Hspec.shouldBe` ["[?v0 (unrestricted), ?v0 (unrestricted)]"]
    map E.renderValue (fst (parts second)) `Hspec.shouldBe` ["[?v1 (unrestricted), ?v1 (unrestricted)]"]
  Hspec.it "alpha-renamed source binders preserve output sharing" $ do
    first <- success (outcome "seed = { 0 => [?x, ?y, ?x] }" "seed(0)")
    second <- success (outcome "seed = { 0 => [?renamed, ?other, ?renamed] }" "seed(0)")
    -- Compare displays, not session-local values from independent environments.
    map E.renderValue (fst (parts first)) `Hspec.shouldBe` map E.renderValue (fst (parts second))

  Hspec.it "proves finite occurs-check contradictions in conditional input matching" $ do
    result <- success (outcome (shared ++ " same = { [?a, ?a] => true }") "same([x, [x]])")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
    snd (parts result) `Hspec.shouldSatisfy` null
  Hspec.it "retains satisfiable equality refinements as constrained results" $ do
    result <- success (outcome (shared ++ " same = { [?a, ?a] => true }") "same([x, 5])")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyNonempty
  Hspec.it "does not freshen one caller variable separately in different tuple positions" $ do
    result <- success (outcome (shared ++ " f = { [?a, [?a]] => true }") "f([x, x])")
    E.outcomeExistence result `Hspec.shouldBe` E.CertainlyEmpty
  Hspec.it "a solved impossible branch does not eliminate a universally matching branch" $ do
    result <- success (outcome (shared ++ " f = { [?a, ?a] => 1; ?b => 2 }") "f([x, [x]])")
    map E.renderValue (fst (parts result)) `Hspec.shouldBe` ["2"]
    snd (parts result) `Hspec.shouldSatisfy` null

-- Semantic restrictions are checked separately from the saved operation shape.
stripContext :: E.ComputationView -> E.ComputationView
stripContext (E.RefinedComputation _ _ _ _ child) = stripContext child
stripContext work = work

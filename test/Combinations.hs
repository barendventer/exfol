module Main (main) where

import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.List as List
import qualified Exfol.Evaluator as E
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Test.Hspec as H

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

environment :: String -> IO E.Environment
environment text = checked (Parser.parseProgram "combinations" text) >>= checked . E.evaluateProgram

outputs :: String -> IO [String]
outputs text = environment text >>= checked . (fmap (map E.renderValue) . (`E.lookupName` ["main"]))

query :: E.Environment -> String -> IO E.EvaluationOutcome
query env text = checked (Parser.parseExpression "query" text) >>= checked . E.evaluateExpressionOutcome env

residual :: E.EvaluationOutcome -> IO E.Residual
residual result = case E.inspectOutcome result of
  E.IncompleteResults [] rs -> pure (NonEmpty.head rs)
  _ -> fail (E.renderOutcome result)

base :: String
base = "compose={[?f,?g]=>?f then ?g} overlay={[?f,?g]=>?f else ?g} "

main :: IO ()
main = H.hspec $ do
  H.describe "Parameterized finite relation constructors" $ do
    H.it "constructs composition from supplied relations" $
      outputs (base ++ "not={true=>false;false=>true} twice=compose([not,not]) main=twice(true)")
        `H.shouldReturn` ["true"]
    H.it "retains multiple outputs and deduplicates composition paths" $
      outputs (base ++ "f={0=>1;0=>2} g={1=>3;2=>3;2=>4} h=compose([f,g]) main=h(0)")
        `H.shouldReturn` ["3","4"]
    H.it "returns an empty relation value when there are no composition matches" $
      outputs (base ++ "empty h=compose([{0=>1},{2=>3}]) main=[h]")
        `H.shouldReturn` ["[{}]"]
    H.it "preserves overlay input precedence including returned empty values" $
      outputs (base ++ "f={1=>{};2=>false} g={1=>9;2=>9;3=>9} h=overlay([f,g]) main=[h(1),h(2),h(3)]")
        `H.shouldReturn` ["[{}, false, 9]"]
    H.it "supports cofinite identity operands" $
      outputs (base ++ "id={?x=>?x} hole=unless {1=>true} h=compose([id,hole]) assert empty h(1) main=h(2)")
        `H.shouldReturn` ["2"]
    H.it "supports structural symbolic rule operands" $
      outputs (base ++ "dup={?x=>[?x,?x]} first={[?a,?b]=>?a} h=compose([dup,first]) main=h(7)")
        `H.shouldReturn` ["7"]
    H.it "preserves guarded symbolic exclusions" $
      outputs (base ++ "f={?x=>?x where ?x!=0} id={?v=>?v} h=compose([f,id]) assert empty h(0) main=h(2)")
        `H.shouldReturn` ["2"]
    H.it "captures an outer operand without rebinding the inner parameter" $
      outputs "curried={?f=>{?g=>?f then ?g}} f=curried({0=>1}) g=f({1=>2}) main=g(0)"
        `H.shouldReturn` ["2"]
    H.it "keeps three ancestor operands distinct through nested operation templates" $
      outputs "builder={?a=>{?b=>{?c=>(?a then ?b) else ?c}}} h=builder({0=>1})({1=>2})({0=>3;5=>9}) main=[h(0),h(5)]"
        `H.shouldReturn` ["[2, 9]"]
    H.it "canonicalizes binder renaming across operation operands" $
      outputs "a={[?f,?g]=>?f then ?g} b={[?x,?y]=>?x then ?y} assert a==b main=true"
        `H.shouldReturn` ["true"]
    H.it "uses a parameterized constructor as a literal alpha-canonical key" $
      outputs (base ++ "registry={compose=>true} main=registry({[?a,?b]=>?a then ?b})")
        `H.shouldReturn` ["true"]
    H.it "refutes a scalar operand introduced by clause refinement" $ do
      program <- checked (Parser.parseProgram "invalid" "f={?x=>?x then ?x where ?x=5}")
      case E.evaluateProgram program of
        Left err -> E.renderError err `H.shouldContain` "Empty relation definition"
        Right _ -> H.expectationFailure "Accepted a scalar operand introduced by refinement"
    H.it "refutes a known nonrelation operand" $ do
      program <- checked (Parser.parseProgram "invalid" (base ++ "main=compose([5,{1=>2}])"))
      case E.evaluateProgram program of
        Left err -> E.renderError err `H.shouldContain` "no result"
        Right _ -> H.expectationFailure "Accepted a nonrelation composition operand"
    H.it "eliminates impossible specialized rows in a curried constructor" $
      outputs "curried={?f=>{?g=>?f then ?g}} empty bad=curried([]) assert bad=={} assert empty bad({}) main=[bad]"
        `H.shouldReturn` ["[{}]"]
    H.it "keeps valid sibling associations after specialization" $
      outputs "builder={?f=>{0=>5;?g=>?f then ?g}} h=builder([]) assert h=={0=>5} main=h(0)"
        `H.shouldReturn` ["5"]
    H.it "allows an explicit empty declaration for a refuted rule" $
      outputs "empty f={?x=>?x then ?x where ?x=5} assert f=={} main=true"
        `H.shouldReturn` ["true"]
  H.describe "Undetermined construction snapshots" $ do
    H.it "retains a supplied unknown operand for explicit resumption" $ do
      env <- environment (base ++ "x=free")
      work <- query env "compose([x,{1=>2}])" >>= residual
      value <- checked (Parser.parseExpression "refine" "{0=>1}")
      result <- checked (E.resumeResidual work [(0,value)])
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
    H.it "refutes an unknown operand when resumed with a ground tuple" $ do
      env <- environment (base ++ "x=free")
      work <- query env "compose([x,{1=>2}])" >>= residual
      value <- checked (Parser.parseExpression "refine" "[]")
      result <- checked (E.resumeResidual work [(0,value)])
      E.outcomeExistence result `H.shouldBe` E.CertainlyEmpty
    H.it "exposes output-only operands instead of discarding their fresh identities" $ do
      env <- environment "builder={0=>?f then ?g}"
      work <- query env "builder(0)" >>= residual
      let ids = case E.residualContext (E.inspectResidual work) of
            E.UnrestrictedVariables ns -> ns
            E.RefinedVariables ns _ _ _ _ -> ns
      length ids `H.shouldBe` 2
      a <- checked (Parser.parseExpression "first" "{0=>1}")
      b <- checked (Parser.parseExpression "second" "{1=>2}")
      result <- checked (E.resumeResidual work (zip ids [a,b]))
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      E.renderOutcome result `H.shouldContain` "0 => 2"
    H.it "freshens output-only operands on separate calls" $ do
      env <- environment "builder={0=>?f then ?f}"
      work <- query env "[builder(0),builder(0)]" >>= residual
      case E.residualContext (E.inspectResidual work) of
        E.UnrestrictedVariables ns -> length ns `H.shouldBe` 2
        E.RefinedVariables ns _ _ _ _ -> length ns `H.shouldBe` 2
    H.it "preserves identity when an output-only operand is repeated" $ do
      env <- environment "builder={0=>?f then ?f}"
      work <- query env "builder(0)" >>= residual
      case E.residualContext (E.inspectResidual work) of
        E.UnrestrictedVariables ns -> length ns `H.shouldBe` 1
        E.RefinedVariables ns _ _ _ _ -> length ns `H.shouldBe` 1
    H.it "preserves conjunction with a guarded output-only operand" $ do
      env <- environment "builder={?x=>?f then ?f where ?x!=0}"
      work <- query env "builder(1)" >>= residual
      source <- checked (E.renderResidualSource work)
      emptyEnv <- environment ""
      restored <- query emptyEnv source
      E.outcomeExistence restored `H.shouldBe` E.ExistenceUndetermined

    H.it "retains caller guard constraints while the output combination is stopped" $ do
      env <- environment "x=free builder={?x=>?f then ?f where ?x!=0}"
      work <- query env "builder(x)" >>= residual
      zero <- checked (Parser.parseExpression "refine" "0")
      rejected <- checked (E.resumeResidual work [(0,zero)])
      E.outcomeExistence rejected `H.shouldBe` E.CertainlyEmpty

  H.describe "Propagated built-in kind constraints" $ do
    H.it "returns a successful relation-restricted variable without inventing associations" $ do
      env <- environment "x=free"
      result <- query env "kinds [relation](x)"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      case E.inspectOutcome result of
        E.ConstrainedResults [] values [] -> do
          let view = E.inspectConstrained (NonEmpty.head values)
          E.inspectValue (E.constrainedValue view) `H.shouldBe` E.LogicalVariable 0
          map (\(value,ks) -> (E.inspectValue value,ks)) (E.constrainedKinds view)
            `H.shouldBe` [(E.LogicalVariable 0,[Syntax.RelationKind])]
        other -> H.expectationFailure (show other)
    H.it "retains inferred target membership alongside a stopped lookup" $ do
      env <- environment "x=free"
      work <- query env "x(1)" >>= residual
      case E.residualContext (E.inspectResidual work) of
        E.RefinedVariables [0] [] [] [(value,[Syntax.RelationKind])] [] ->
          E.inspectValue value `H.shouldBe` E.LogicalVariable 0
        other -> H.expectationFailure (show other)
    H.it "intersects masks through aliases and rejects incompatible kinds" $ do
      env <- environment "x=free alias=x"
      result <- query env "[kinds [relation](x),kinds [integer](alias)]"
      E.outcomeExistence result `H.shouldBe` E.CertainlyEmpty
    H.it "retains masks on source bindings and specializes them with equality" $
      outputs "x=free r=kinds [relation](x) eq={[?a,?a]=>true} checked=eq([r,{0=>1}]) main=[r,x]"
        `H.shouldReturn` ["[{ 0 => 1 }, { 0 => 1 }]"]
    H.it "checks the finite boolean domain against retained disequalities" $ do
      env <- environment "x=free"
      result <- query env "(kinds [boolean](x) where x!=true,x!=false)"
      E.outcomeExistence result `H.shouldBe` E.CertainlyEmpty
    H.it "preserves a remaining boolean solution without choosing it" $ do
      env <- environment "x=free"
      result <- query env "(kinds [boolean](x) where x!=true)"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      rebuiltSource <- checked (E.renderSourceOutcome result)
      rebuilt <- query env rebuiltSource
      E.renderSourceOutcome rebuilt `H.shouldBe` Right rebuiltSource
    H.it "supports the nonrelation complement as an ordinary domain relation" $
      outputs "nonrelations=unless kinds [relation] assert empty nonrelations({}) main=nonrelations([1,2])"
        `H.shouldReturn` ["[1, 2]"]
    H.it "proves disjoint kind-domain composition empty" $
      outputs "empty disjoint=kinds [integer] then kinds [text] assert disjoint=={} main=true"
        `H.shouldReturn` ["true"]
    H.it "keeps kinds correlated across independent alternatives" $ do
      env <- environment "x=free pick={0=>kinds [relation];0=>kinds [integer]}"
      result <- query env "pick(0)(x)"
      case E.inspectOutcome result of
        E.ConstrainedResults [] branches [] ->
          map (map snd . E.constrainedKinds . E.inspectConstrained) (NonEmpty.toList branches)
            `H.shouldMatchList` [[[Syntax.IntegerKind]],[[Syntax.RelationKind]]]
        other -> H.expectationFailure (show other)
    H.it "does not allocate tags as satisfiability witnesses" $ do
      env <- environment "x=free"
      result <- query env "kinds [tag](x)"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty

  H.describe "Finite kind-mask reference checks" $ do
    mapM_ (\allowed -> H.it ("membership for " ++ kindExpression allowed) $ do
      env <- environment ""
      mapM_ (\(kind,value) -> do
        result <- query env ("(" ++ kindExpression allowed ++ ")(" ++ value ++ ")")
        let expected = if kind `elem` allowed then E.CertainlyNonempty else E.CertainlyEmpty
        (value,E.outcomeExistence result) `H.shouldBe` (value,expected)) representatives)
      (List.subsequences [minBound .. maxBound])
    mapM_ (\(left,right) -> H.it ("composition/overlay for " ++ show (left,right)) $ do
      env <- environment ""
      mapM_ (\(operator,allowed) -> mapM_ (\(kind,value) -> do
        result <- query env ("((" ++ kindExpression left ++ ") " ++ operator ++ " (" ++ kindExpression right ++ "))(" ++ value ++ ")")
        let expected = if kind `elem` allowed then E.CertainlyNonempty else E.CertainlyEmpty
        (operator,value,E.outcomeExistence result) `H.shouldBe` (operator,value,expected)) representatives)
        [("then",[kind | kind <- left,kind `elem` right]),("else",List.nub (left ++ right))])
      [(left,right) | left <- selectedMasks,right <- selectedMasks]

  H.describe "Direct membership constraints" $ do
    H.it "retains a positive relation requirement on a declaration" $ do
      env <- environment "r=free where r in kinds [relation]"
      result <- query env "r"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      source <- checked (E.renderSourceOutcome result)
      source `H.shouldContain` " in kinds [relation]"
      source `H.shouldNotContain` "outside"
    H.it "round trips local membership without confusing the let delimiter" $ do
      env <- environment ""
      result <- query env "let r=free where r in kinds [relation] in r"
      first <- checked (E.renderSourceOutcome result)
      restored <- query env first
      second <- checked (E.renderSourceOutcome restored)
      restoredAgain <- query env second
      E.renderSourceOutcome restoredAgain `H.shouldBe` Right second
    H.it "prints inferred kind requirements directly on curried associations" $ do
      env <- environment "curried={?f=>{?g=>?f then ?g}}"
      result <- query env "curried"
      source <- checked (E.renderSourceOutcome result)
      source `H.shouldContain` " in kinds [relation]"
      source `H.shouldNotContain` "outside"
      source `H.shouldNotContain` "unless"
    H.it "accepts a domain member even when the domain returns an empty value" $
      outputs "main=(9 where 1 in {1=>{}})" `H.shouldReturn` ["9"]
    H.it "does not return or multiply the domain relation's outputs" $
      outputs "main=(9 where 1 in {1=>2;1=>3})" `H.shouldReturn` ["9"]
    H.it "refines a free input to all members of a finite domain" $ do
      env <- environment "x=free"
      result <- query env "(x where x in {1=>{};2=>true})"
      case E.inspectOutcome result of
        E.ConstrainedResults [] branches [] ->
          map (E.renderValue . E.constrainedValue . E.inspectConstrained) (NonEmpty.toList branches)
            `H.shouldMatchList` ["1","2"]
        other -> H.expectationFailure (show other)
    H.it "preserves the exact existing exclusion representation for kind and finite domains" $
      outputs "domain={1=>{};2=>true} a={?x=>?x where ?x in domain} b={?x=>?x where outside(unless domain,?x)} assert a==b c={?r=>?r where ?r in kinds [relation]} d={?r=>?r where outside(unless kinds [relation],?r)} assert c==d main=true"
        `H.shouldReturn` ["true"]
    H.it "prints finite and structural positive domain requirements directly" $ do
      env <- environment ""
      mapM_ (\expression -> do
        result <- query env expression
        source <- checked (E.renderSourceOutcome result)
        source `H.shouldContain` " in "
        source `H.shouldNotContain` "outside"
        source `H.shouldNotContain` "unless")
        ["{?x=>?x where ?x in {1=>true}}","{?x=>?x where ?x in {[?a,?a]=>[]}}"]
    H.it "refutes nonmembers without confusing failure and a returned empty value" $ do
      env <- environment ""
      result <- query env "({} where 3 in {1=>{}})"
      E.outcomeExistence result `H.shouldBe` E.CertainlyEmpty
    H.it "does not assume membership in an unknown domain" $ do
      env <- environment "domain=free x=free"
      result <- query env "(x where x in domain)"
      E.outcomeExistence result `H.shouldBe` E.ExistenceUndetermined
      source <- checked (E.renderSourceOutcome result)
      source `H.shouldContain` " in "
      restored <- query env source
      E.outcomeExistence restored `H.shouldBe` E.ExistenceUndetermined
    H.it "does not prove membership from the input pattern of a call-bearing domain" $ do
      env <- environment "domain={?f=>?f(?f)} x=free"
      result <- query env "(7 where x in domain)"
      E.outcomeExistence result `H.shouldBe` E.ExistenceUndetermined
    H.it "retains a captured unknown domain key and resolves it on explicit resumption" $ do
      env <- environment "x=free domain={x=>true}"
      result <- query env "(7 where 1 in domain)"
      E.outcomeExistence result `H.shouldBe` E.ExistenceUndetermined
      work <- residual result
      one <- checked (Parser.parseExpression "one" "1")
      two <- checked (Parser.parseExpression "two" "2")
      accepted <- checked (E.resumeResidual work [(0,one)])
      rejected <- checked (E.resumeResidual work [(0,two)])
      E.outcomeExistence accepted `H.shouldBe` E.CertainlyNonempty
      E.outcomeExistence rejected `H.shouldBe` E.CertainlyEmpty
    H.it "rejects a nonrelation membership domain" $ do
      program <- checked (Parser.parseProgram "invalid" "main=(7 where 1 in 5)")
      case E.evaluateProgram program of
        Left problem -> E.renderError problem `H.shouldContain` "Expected a relation"
        Right _ -> H.expectationFailure "Accepted a nonrelation membership domain"

kindExpression :: [Syntax.ValueKind] -> String
kindExpression kinds = "kinds [" ++ List.intercalate ", " [name | (kind,name) <- zip [minBound .. maxBound] ["boolean","integer","text","tag","tuple","relation"],kind `elem` kinds] ++ "]"

representatives :: [(Syntax.ValueKind,String)]
representatives = zip [minBound .. maxBound] ["true","0","\"text\"","tag \"00000000-0000-0000-0000-000000000001\"","[]","{}"]

selectedMasks :: [[Syntax.ValueKind]]
selectedMasks = [[],[Syntax.RelationKind],[Syntax.IntegerKind],[Syntax.IntegerKind,Syntax.RelationKind],[minBound .. maxBound]]

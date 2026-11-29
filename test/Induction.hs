-- | Recursion is Exfol request data. The host knows application, self and quote,
-- not list constructors, folds, or a list-specific validity checker.
module Main (main) where
import qualified Data.List.NonEmpty as NonEmpty
import qualified Exfol.Evaluator as E
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as H

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

environment :: String -> IO E.Environment
environment text = checked (Parser.parseProgram "induction" text) >>= checked . E.evaluateProgram

query :: E.Environment -> String -> IO E.EvaluationOutcome
query env text = checked (Parser.parseExpression "reduction" text) >>= checked . E.evaluateExpressionOutcome env

base :: String
base = unlines
  [ "nil={?v=>?v([false])}"
  , "cons={[?h,?t]=>{?v=>?v([true,?h,?t])}}"
  , "pack={[?h,?t]=>[2,[?h,?t]]}"
  , "foldList={[?f,?z,?xs]=>[0,{[false]=>[2,?z];[true,?h,?t]=>[0,?f,[[2,?h],[1,[?f,[2,?z],?t]]]]},[0,?xs,{?x=>?x}]]}"
  ]

folding :: String -> String
folding list = "reduce([0,1,2,foldList,[pack,[]," ++ list ++ "]])"

values :: E.EvaluationOutcome -> [String]
values result = case E.inspectOutcome result of
  E.CompleteResults xs -> map E.renderValue (NonEmpty.toList xs)
  E.ConstrainedResults xs cs [] -> map E.renderValue xs ++ map (E.renderValue . E.constrainedValue . E.inspectConstrained) (NonEmpty.toList cs)
  E.ProvedFailure -> []
  _ -> [E.renderOutcome result]

main :: IO ()
main = H.hspec $ do
  H.describe "Symbolic recursion and an Exfol-defined fold" $ do
    H.it "uses foldList as an ordinary relation name and returns request data before reduction" $ do
      env <- environment base
      result <- query env "foldList([pack,[],nil])"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      values result `H.shouldSatisfy` all (/= "[]")
    H.it "folds empty and recursively constructed lists" $ do
      env <- environment base
      mapM_ (\(source,expected) -> query env (folding source) >>= (\r -> values r `H.shouldBe` [expected]))
        [("nil","[]"),("cons([1,nil])","[1, []]"),("cons([1,cons([2,nil])])","[1, [2, []]]")]
    H.it "does not constrain an unused nil-case step" $ do
      env <- environment base
      query env "reduce([0,1,2,foldList,[5,9,nil]])" >>= (\r -> values r `H.shouldBe` ["9"])
    H.it "preserves relation-valued elements and returned empty values" $ do
      env <- environment base
      query env (folding "cons([{},nil])") >>= (\r -> values r `H.shouldBe` ["[{}, []]"])
    H.it "keeps alternative algebra outputs" $ do
      env <- environment (base ++ "step={[?h,?t]=>true;[?h,?t]=>false}")
      query env "reduce([0,1,2,foldList,[step,[],cons([1,nil])]])" >>= (\r -> values r `H.shouldMatchList` ["false","true"])
    H.it "rejects concrete malformed lists through ordinary relation lookup" $ do
      env <- environment base
      mapM_ (\source -> query env source >>= (\r -> E.outcomeExistence r `H.shouldBe` E.CertainlyEmpty))
        [folding "5",folding "cons([1,5])",folding "{?v=>?v([true,1])}","reduce([0,1,2,foldList,[5,[],cons([1,nil])]])",folding "{?v=>?v([42])}"]
    H.it "retains shared input refinements from the fold algebra" $ do
      env <- environment (base ++ "x=free step={[5,[]]=>true}")
      result <- query env "reduce([0,1,2,foldList,[step,[],cons([x,nil])]])"
      values result `H.shouldBe` ["true"]
      case E.inspectOutcome result of
        E.ConstrainedResults [] cs [] ->
          map (map (\(n,v)->(n,E.renderValue v)) . E.constrainedRefinements . E.inspectConstrained) (NonEmpty.toList cs)
            `H.shouldBe` [[(0,"5")]]
        _ -> H.expectationFailure (E.renderOutcome result)
    H.it "returns successful inspectable request data for an unresolved tail" $ do
      env <- environment (base ++ "tail=free")
      result <- query env (folding "cons([1,tail])")
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      source <- checked (E.renderSourceOutcome result)
      restored <- environment "" >>= (\e -> query e source)
      checked (E.renderSourceOutcome restored) `H.shouldReturn` source
    H.it "can reduce saved request data after a later tail refinement" $ do
      env <- environment (base ++ "tail=free request=" ++ folding "cons([1,tail])" ++ " accept={?x=>[] where ?x=tail} chosen=accept(nil)")
      query env "reduce([0,1,2,request])" >>= (\r -> values r `H.shouldBe` ["[1, []]"])
  H.describe "Branching structural schemes" $ do
    H.it "reduces both children of a visitor-encoded tree" $ do
      env <- environment "leaf={?x=>{?v=>?v([false,?x])}} branch={[?l,?r]=>{?v=>?v([true,?l,?r])}} id={?x=>?x} foldTree={[?t]=>[0,{[false,?x]=>[2,?x];[true,?l,?r]=>[0,{[?a,?b]=>[2,[?a,?b]]},[[1,[?l]],[1,[?r]]]]},[0,?t,id]]}"
      query env "reduce([0,1,2,foldTree,[branch([leaf(1),branch([leaf(2),leaf(3)])])]])" >>= (\r -> values r `H.shouldBe` ["[1, [2, 3]]"])
    H.it "retains and reconstructs an unresolved tree child" $ do
      env <- environment "leaf={?x=>{?v=>?v([false,?x])}} branch={[?l,?r]=>{?v=>?v([true,?l,?r])}} id={?x=>?x} foldTree={[?t]=>[0,{[false,?x]=>[2,?x];[true,?l,?r]=>[0,{[?a,?b]=>[2,[?a,?b]]},[[1,[?l]],[1,[?r]]]]},[0,?t,id]]} child=free"
      result <- query env "reduce([0,1,2,foldTree,[branch([leaf(1),child])]])"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      source <- checked (E.renderSourceOutcome result)
      restored <- environment "" >>= (\e -> query e source)
      checked (E.renderSourceOutcome restored) `H.shouldReturn` source
  H.describe "Generic request evaluation boundaries" $ do
    H.it "declines output-only targets before allocating escaping variables" $ do
      env <- environment "program={0=>[0,?f,?x]}"
      result <- query env "reduce([0,1,2,program,0])"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      case values result of
        [request] -> query env ("reduce([0,1,2," ++ request ++ "])") >>= (\r -> values r `H.shouldBe` values result)
        actual -> H.expectationFailure (show actual)
    H.it "reduces a non-list structural recursion scheme" $ do
      env <- environment "peel={[]=>[2,true];[?tail]=>[1,?tail]}"
      query env "reduce([0,1,2,peel,[[[[]]]]])" >>= (\r -> values r `H.shouldBe` ["true"])
    H.it "quotes application-shaped data literally" $ do
      env <- environment ""
      query env "reduce([0,1,2,[2,[0,{},5]]])" >>= (\r -> values r `H.shouldBe` ["[0, {}, 5]"])
    H.it "retains equal-input self recursion as a value with its explicit target" $ do
      env <- environment "loop={?x=>[1,?x]}"
      result <- query env "reduce([0,1,2,loop,5])"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      source <- checked (E.renderSourceOutcome result)
      source `H.shouldContain` "127"
      case values result of
        [request] -> query env ("reduce([0,1,2," ++ request ++ "])") >>= (\r -> values r `H.shouldBe` values result)
        actual -> H.expectationFailure (show actual)
    H.it "keeps quoted completed arguments protected inside a held application" $ do
      env <- environment "program={?x=>[0,{[?a,?b]=>[2,[?a,?b]]},[[2,[0,{},5]],[1,?x]]]}"
      result <- query env "reduce([0,1,2,program,5])"
      case values result of
        [request] -> query env ("reduce([0,1,2," ++ request ++ "])") >>= (\r -> values r `H.shouldBe` values result)
        actual -> H.expectationFailure (show actual)
    H.it "keeps self bound to the selected scheme across helper applications" $ do
      env <- environment "helper={?x=>[1,?x]} program={?x=>[0,helper,?x]} get={[1,?arg,?depth,[?target,?bound]]=>?target} request=reduce([0,1,2,program,5]) assert get(request)==program"
      query env "get(request)" >>= (\r -> E.outcomeExistence r `H.shouldBe` E.CertainlyNonempty)
    H.it "bounds application recursion even when it uses no self request" $ do
      env <- environment "loop={?f=>[0,?f,?f]}"
      result <- query env "reduce([0,1,2,loop,loop])"
      E.outcomeExistence result `H.shouldBe` E.CertainlyNonempty
      source <- checked (E.renderSourceOutcome result)
      source `H.shouldContain` "0"
    H.it "can match an unreduced self request as ordinary data" $ do
      env <- environment "loop={?x=>[1,?x]} request=loop(7) get={ [1,?x]=>?x }"
      query env "get(request)" >>= (\r -> values r `H.shouldBe` ["7"])

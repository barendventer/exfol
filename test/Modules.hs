module Main (main) where

import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.UUID.Types as UUID
import qualified Exfol.Fresh as FreshSupply
import qualified Data.Functor.Identity as Identity
import qualified Data.Map.Strict as Map
import qualified Exfol.Evaluator as E
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.ModuleArtifact as Artifact
import qualified Exfol.Parser as Parser
import qualified Test.Hspec as H

checked :: Show e => Either e a -> IO a
checked = either (fail . show) pure

compile :: String -> IO Artifact.ModuleArtifact
compile text = do
  program <- checked (Parser.parseProgram "dependency" text)
  checked (E.evaluateProgram program >>= E.sealModule)

run :: [(String,Artifact.ModuleArtifact)] -> String -> IO E.Environment
run deps text = do
  program <- checked (Parser.parseProgram "importer" text)
  checked (Identity.runIdentity (E.evaluateProgramWithModules (Map.fromList deps) Fresh.unavailable program))

runFresh :: [(String,Artifact.ModuleArtifact)] -> String -> [UUID.UUID] -> IO (E.Environment,[UUID.UUID])
runFresh deps text supply = do
  program <- checked (Parser.parseProgram "generative-importer" text)
  let (result,remaining) = State.runState
        (E.evaluateProgramWithModules (Map.fromList deps) FreshSupply.fromList program) supply
  env <- checked result
  pure (env,remaining)

uuid :: Integer -> UUID.UUID
uuid n = UUID.fromWords 0 0 0 (fromInteger n)

main :: IO ()
main = H.hspec $ H.describe "Sealed module artifacts" $ do
  H.it "round trips the artifact and independently refines repeated imports" $ do
    original <- compile "x=free pair=[x,x] get={[]=>x}"
    artifact <- checked (Artifact.decodeModule (Artifact.encodeModule original))
    Artifact.encodeModule artifact `H.shouldBe` Artifact.encodeModule original
    _ <- run [("config",artifact)] "import A from \"config\" import B from \"config\" a={5=>[]}(A.x) b={6=>[]}(B.x) assert A.pair==[5,5] assert B.pair==[6,6] assert A.get([])==5 assert B.get([])==6"
    pure ()
  H.it "preserves correlated export alternatives instead of independently choosing outputs" $ do
    artifact <- compile "x=free y=free chosen={[3,5]=>[];[5,3]=>[]}([x,y])"
    env <- run [("d",artifact)] "import A from \"d\" chosen={3=>[]}(A.x) main=A.y"
    map E.renderValue <$> checked (E.lookupName env ["main"]) `H.shouldReturn` ["5"]
  H.it "preserves a concrete joint alternative when exports are split into bindings" $ do
    artifact <- checked (Artifact.sealDescription [["x"],["y"]] "{0=>[3,5];0=>[5,3]}(0)")
    _ <- run [("d",artifact)] "import A from \"d\" chosen={3=>[]}(A.x) assert A.y==5"
    pure ()
  H.it "seals selected exports with hidden correlated variables still in scope" $ do
    program <- checked (Parser.parseProgram "private" "hidden=free x=free selected={[3,5]=>[];[5,3]=>[]}([x,hidden]) get={[]=>hidden}")
    original <- checked (E.evaluateProgram program)
    artifact <- checked (E.sealModuleExports [["x"],["get"]] original)
    Artifact.exportNames artifact `H.shouldBe` [["x"],["get"]]
    _ <- run [("d",artifact)] "import A from \"d\" chosen={3=>[]}(A.x) assert A.get([])==5"
    pure ()
  H.it "preserves nominal identities and acknowledged empty exports" $ do
    artifact <- compile "tagValue=tag \"00000000-0000-0000-0000-000000000001\" empty nothing"
    _ <- run [("d",artifact)] "import A from \"d\" import B from \"d\" assert A.tagValue==B.tagValue assert A.nothing=={}"
    pure ()
  H.it "freshens diamond re-exports as complete independent contexts" $ do
    dependency <- compile "x=free pair=[x,x]"
    first <- run [("d",dependency)] "import D from \"d\"" >>= checked . E.sealModule
    second <- run [("d",dependency)] "import D from \"d\"" >>= checked . E.sealModule
    _ <- run [("a",first),("b",second)] "import A from \"a\" import B from \"b\" a={5=>[]}(A.D.x) b={6=>[]}(B.D.x) assert A.D.pair==[5,5] assert B.D.pair==[6,6]"
    pure ()
  H.it "keeps hidden disequalities and rejects conflicting later refinements" $ do
    artifact <- compile "x=free where x!=3"
    program <- checked (Parser.parseProgram "bad" "import A from \"d\" impossible={3=>[]}(A.x)")
    Identity.runIdentity (E.evaluateProgramWithModules (Map.singleton "d" artifact) Fresh.unavailable program)
      `H.shouldSatisfy` either (const True) (const False)
  H.it "rejects missing artifacts and duplicate import namespaces" $ do
    artifact <- compile "x=1"
    mapM_ (\text -> do
      program <- checked (Parser.parseProgram "bad" text)
      Identity.runIdentity (E.evaluateProgramWithModules (Map.singleton "d" artifact) Fresh.unavailable program)
        `H.shouldSatisfy` either (const True) (const False))
      ["import A from \"missing\"", "import A from \"d\" import A from \"d\""]
  H.it "round trips inspected imported captures with their shared restrictions" $ do
    artifact <- compile "x=free where x!=3 get={[]=>x}"
    env <- run [("d",artifact)] "import A from \"d\""
    query <- checked (Parser.parseExpression "query" "[A.x,A.get]")
    outcome <- checked (E.evaluateExpressionOutcome env query)
    source <- checked (E.renderSourceOutcome outcome)
    empty <- run [] ""
    restoredQuery <- checked (Parser.parseExpression "reconstruction" source)
    restored <- checked (E.evaluateExpressionOutcome empty restoredQuery)
    E.renderSourceOutcome restored `H.shouldBe` Right source
  H.it "rejects out-of-scope artifact names rather than capturing importer bindings" $ do
    artifact <- checked (Artifact.sealDescription [["x"]] "[outsideName]")
    program <- checked (Parser.parseProgram "bad" "outsideName=5 import A from \"d\"")
    Identity.runIdentity (E.evaluateProgramWithModules (Map.singleton "d" artifact) Fresh.unavailable program)
      `H.shouldSatisfy` either (const True) (const False)
  H.it "rejects conflicting exports and unsupported artifact formats" $ do
    Artifact.sealDescription [["a"],["a","b"]] "[1,2]" `H.shouldSatisfy` either (const True) (const False)
    Artifact.decodeModule "(2,\"\",[],\"[]\")" `H.shouldSatisfy` either (const True) (const False)
  H.it "validates untrusted artifact shape and never supplies a fresh effect" $ do
    mapM_ (\source -> do
      artifact <- checked (Artifact.sealDescription [["x"]] source)
      program <- checked (Parser.parseProgram "bad" "import A from \"d\"")
      Identity.runIdentity (E.evaluateProgramWithModules (Map.singleton "d" artifact) Fresh.unavailable program)
        `H.shouldSatisfy` either (const True) (const False)) ["[]", "[new]", "[free(0)]", "[outsideName]"]

  H.describe "Generative module instances" $ do
    H.it "freshens local constructor identities once and consistently across captures and guards" $ do
      (original,_) <- runFresh [] "tagValue=new ctor={?x=>{?v=>?v([tagValue,?x])}} recognize={[tagValue,?x]=>?x} domain=unless {tagValue=>[]} registry={{tagValue=>true}=>7}" [uuid 1]
      artifact <- checked (E.sealModule original)
      Artifact.ownedTagIds artifact `H.shouldBe` Just [uuid 1]
      (_,remaining) <- runFresh [("d",artifact)] (unlines
        [ "import Original from \"d\" import new A from \"d\" import new B from \"d\""
        , "id={?x=>?x} alias=A.tagValue"
        , "assert alias==A.tagValue"
        , "assert empty {[?x,?x]=>[]}([A.tagValue,B.tagValue])"
        , "assert empty {[?x,?x]=>[]}([A.tagValue,Original.tagValue])"
        , "assert A.recognize(A.ctor(9)(id))==9"
        , "assert empty B.recognize(A.ctor(9)(id))"
        , "assert empty A.domain(A.tagValue)"
        , "assert A.domain(Original.tagValue)==Original.tagValue"
        , "assert A.registry({A.tagValue=>true})==7"
        ]) [uuid 2,uuid 3,uuid 4]
      remaining `H.shouldBe` [uuid 4]
    H.it "recanonicalizes unordered rules and nested captures when tag ordering reverses" $ do
      (original,_) <- runFresh [] "first=new second=new choices={[first,?x]=>?x;[second,?x]=>[?x]} guarded={?x=>first where ?x!=first;?x=>second where ?x!=second} nested={0=>{[first,?x]=>?x;[second,?x]=>[?x]}}" [uuid 1,uuid 2]
      artifact <- checked (E.sealModule original)
      _ <- runFresh [("d",artifact)] "import new A from \"d\" assert A.choices=={[A.first,?x]=>?x;[A.second,?x]=>[?x]} assert A.guarded=={?x=>A.first where ?x!=A.first;?x=>A.second where ?x!=A.second} assert A.nested(0)=={[A.first,?x]=>?x;[A.second,?x]=>[?x]}" [uuid 9,uuid 8]
      pure ()
    H.it "preserves dependency tags while freshening the module's own declarations" $ do
      (dependency,_) <- runFresh [] "protocol=new" [uuid 1]
      dep <- checked (E.sealModule dependency)
      (wrapper,_) <- runFresh [("d",dep)] "import D from \"d\" local=new pair=[local,D.protocol]" [uuid 2]
      artifact <- checked (E.sealModule wrapper)
      Artifact.ownedTagIds artifact `H.shouldBe` Just [uuid 2]
      (_,remaining) <- runFresh [("w",artifact)] "import new A from \"w\" import new B from \"w\" assert A.D.protocol==B.D.protocol assert empty {[?x,?x]=>[]}([A.local,B.local])" [uuid 3,uuid 4,uuid 5]
      remaining `H.shouldBe` [uuid 5]
    H.it "does not claim tags allocated by a generative dependency as importer-owned" $ do
      (dependency,_) <- runFresh [] "tagValue=new" [uuid 1]
      dep <- checked (E.sealModule dependency)
      (wrapper,_) <- runFresh [("d",dep)] "import new D from \"d\" own=new" [uuid 2,uuid 3]
      artifact <- checked (E.sealModule wrapper)
      Artifact.ownedTagIds artifact `H.shouldBe` Just [uuid 3]
      (_,remaining) <- runFresh [("w",artifact)] "import Ordinary from \"w\" import new A from \"w\" assert Ordinary.D.tagValue==A.D.tagValue assert empty {[?x,?x]=>[]}([Ordinary.own,A.own])" [uuid 4,uuid 5]
      remaining `H.shouldBe` [uuid 5]
    H.it "renames nominal values in joint constraints and preserves logical independence" $ do
      (original,_) <- runFresh [] "tagValue=new x=free where x!=tagValue captured={[]=>x}" [uuid 1]
      artifact <- checked (E.sealModule original)
      (_,remaining) <- runFresh [("d",artifact)] "import new A from \"d\" import new B from \"d\" a={5=>[]}(A.x) b={6=>[]}(B.x) assert A.captured([])==5 assert B.captured([])==6" [uuid 2,uuid 3,uuid 4]
      remaining `H.shouldBe` [uuid 4]
      program <- checked (Parser.parseProgram "conflict" "import new A from \"d\" bad={[?v,?v]=>[]}([A.x,A.tagValue])")
      State.evalState (E.evaluateProgramWithModules (Map.singleton "d" artifact) FreshSupply.fromList program) [uuid 2]
        `H.shouldSatisfy` either (const True) (const False)
    H.it "round trips generated constructor captures and constrained variables without new allocation" $ do
      (original,_) <- runFresh [] "tagValue=new x=free where x!=tagValue ctor={?x=>{?v=>?v([tagValue,?x])}}" [uuid 1]
      artifact <- checked (E.sealModule original)
      (env,_) <- runFresh [("d",artifact)] "import new A from \"d\"" [uuid 2]
      expression <- checked (Parser.parseExpression "query" "[A.ctor,A.x]")
      outcome <- checked (E.evaluateExpressionOutcome env expression)
      source <- checked (E.renderSourceOutcome outcome)
      empty <- run [] ""
      parsed <- checked (Parser.parseExpression "restored" source)
      restored <- checked (E.evaluateExpressionOutcome empty parsed)
      E.renderSourceOutcome restored `H.shouldBe` Right source
    H.it "rejects colliding nominal supplies without retry" $ do
      (original,_) <- runFresh [] "tagValue=new" [uuid 1]
      artifact <- checked (E.sealModule original)
      program <- checked (Parser.parseProgram "collision" "import new A from \"d\"")
      let (result,remaining) = State.runState (E.evaluateProgramWithModules (Map.singleton "d" artifact) FreshSupply.fromList program) [uuid 1,uuid 2]
      result `H.shouldSatisfy` either (const True) (const False)
      remaining `H.shouldBe` [uuid 2]
    H.it "keeps legacy imports readable but rejects generation without ownership metadata" $ do
      legacy <- checked (Artifact.decodeModule "(1,\"\",[[\"value\"]],\"[3]\")")
      Artifact.ownedTagIds legacy `H.shouldBe` Nothing
      _ <- run [("d",legacy)] "import A from \"d\" assert A.value==3"
      program <- checked (Parser.parseProgram "legacy" "import new A from \"d\"")
      case Identity.runIdentity (E.evaluateProgramWithModules (Map.singleton "d" legacy) Fresh.unavailable program) of
        Left problem -> E.renderError problem `H.shouldContain` "ownership metadata"
        Right _ -> H.expectationFailure "Generative import accepted unknown tag ownership"
    H.it "does not treat restored literals as locally allocated declarations" $ do
      artifact <- compile "tagValue=tag \"00000000-0000-0000-0000-000000000001\""
      Artifact.ownedTagIds artifact `H.shouldBe` Just []
      _ <- run [("d",artifact)] "import A from \"d\" import new B from \"d\" assert A.tagValue==B.tagValue"
      pure ()

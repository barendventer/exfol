module Main (main) where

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

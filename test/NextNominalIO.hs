{-# LANGUAGE GADTs #-}

-- | Independent checks for ordinary nominal protocol construction and explicit
-- driver registration. No application algorithm is implemented by this harness.
module Main (main) where

import qualified Control.Exception as Exception
import qualified Control.Monad.Trans.State.Strict as State
import qualified Data.Map.Strict as Map
import qualified Data.List as List
import qualified Data.UUID.Types as UUID
import qualified Exfol.Fresh as Fresh
import qualified Exfol.Next.IO as Effects
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.Probe as Probe
import qualified Exfol.Next.Syntax as Syntax
import qualified System.Directory as Directory
import qualified System.IO as IO
import qualified System.Exit as Exit
import qualified System.Process as Process
import Test.Hspec (hspec, describe, it, shouldBe, shouldSatisfy)

main :: IO ()
main = hspec $ do
  describe "ordinary nominal I/O request construction" $ do
    it "shares symbol identity through two ordinary imports and aliases" $ do
      plan <- prepared "App = module Application { A = import Standard.IO; B = import Standard.IO; same = {A.writeTag => \"shared\"}(B.writeTag); main = A.write(same)(B.done); }; main = App.main;"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right "shared"
    it "different new declarations are unequal without relying on their spelling" $ do
      plan <- prepared "App = module Application { IO = import Standard.IO; a = new; b = new; different = \"distinct\" : not ({a => {}}(b)); main = IO.write(different)(IO.done); }; main = App.main;"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right "distinct"
    it "constructs a plain request that can be inspected by ordinary relation matching" $ do
      plan <- prepared "App = module Application { IO = import Standard.IO; request = IO.write(\"payload\")(IO.done); inspect = (IO.writeTag, ?text, ?continuation) => text; main = IO.write(inspect(request))(IO.done); }; main = App.main;"
      fmap Effects.output (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right "payload"
    it "does not write a real file during preparation or simulation" $
      withAbsentPath $ \path -> do
        plan <- prepared ("App = module Application { IO = import Standard.IO; main = IO.writeFile(" ++ Syntax.renderExpression (Syntax.Text path) ++ ")(\"text\")(IO.done); }; main = App.main;")
        Directory.doesPathExist path >>= (`shouldBe` False)
        fmap (Map.lookup path . Effects.files) (Effects.simulate Effects.emptyWorld plan) `shouldBe` Right (Just "text")
        Directory.doesPathExist path >>= (`shouldBe` False)
    it "reconstructs nominal requests with references in the extraction scope" $ do
      library <- readFile "library/next/io.exfol"
      let source = library ++ "\nApp = module Application { IO = import Standard.IO; request = IO.write(\"payload\")(IO.done); };"
          probe query = State.evalState (Probe.probeWith Fresh.fromList "nominal-source" source query)
            [UUID.fromWords 0 0 0 identifier | identifier <- [1..100]]
      representation <- case probe "App.request" of
        Probe.Success [Probe.Reusable expression] -> pure expression
        other -> fail ("required nominal request source; got " ++ show other)
      probe representation `shouldBe` Probe.Success [Probe.Reusable representation]
      probe ("((App.IO.writeTag, ?text, ?following) => text)(" ++ representation ++ ")")
        `shouldBe` Probe.Success [Probe.Reusable "\"payload\""]
    it "rejects repeated identities from an injected provider without retrying" $ do
      program <- linked "main = Standard.IO.done;"
      let result = State.evalState (Effects.prepareRegisteredWith Fresh.rotating Effects.standardIORegistry program) [UUID.nil]
      fmap (const ()) result `shouldSatisfy` leftContaining "repeated"
  describe "finite materialization preserves unresolved allocations" $ do
    it "does not execute a finite rule's new while constructing or inspecting it" $
      noSpeculativeAllocation
        "domain = {1=>{}}; f = ?x => (new : domain(x));" "f"
    it "does not execute an allocator reached through a qualified captured name" $
      noSpeculativeAllocation
        "namespace Factory { emit = ?ignored => new; } domain = {1=>{}}; f = ?x => (Factory.emit(x) : domain(x));" "f"
    it "does not allocate while discovering the range of an inverse input pattern" $
      noSpeculativeAllocation
        "domain = {1=>{}}; f = ?x => (new : domain(x)); inverse = f(?x) => x;" "inverse"
    it "still allocates once when the finite rule is actually called" $ do
      let allocated = probeAllocation
            "domain = {1=>{}}; f = ?x => (new : domain(x));" "f(1)"
      fmap (length . snd) allocated `shouldBe` Right 9
  describe "runtime registration checks symbol identity" $ do
    it "does not dispatch a string that happens to spell an operation name" $ do
      plan <- prepared "main = (\"write\", \"bad\", Standard.IO.done);"
      Effects.simulate Effects.emptyWorld plan `shouldSatisfy` isLeft
    it "does not dispatch an unregistered fresh tag" $ do
      plan <- prepared "App = module Application { tag = new; main = (tag, \"bad\", Standard.IO.done); }; main = App.main;"
      Effects.simulate Effects.emptyWorld plan `shouldSatisfy` isLeft
    it "rejects registering the same tag for two handlers" $ do
      program <- linked "main = Standard.IO.done;"
      let registry = [(["Standard","IO","writeTag"], "write"), (["Standard","IO","writeTag"], "writeError")]
      fmap (const ()) (prepareWith registry program) `shouldSatisfy` isLeft
    it "rejects a ground value as a registration key" $ do
      program <- linked "bad = \"write\"; main = Standard.IO.done;"
      fmap (const ()) (prepareWith [(["bad"], "write")] program) `shouldSatisfy` isLeft

  describe "native registered I/O process boundary" $ do
    it "uses the ordinary imported constructors for pipe input and output" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "--standard-io", "test/next-nominal-io/echo.exfol"] "🌱\npipe text"
      status `shouldBe` Exit.ExitSuccess
      output `shouldBe` "🌱\npipe text"
      errors `shouldBe` ""
    it "writes and reads an actual file through registered request tags" $
      withAbsentPath $ \path -> do
        (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
          ["run", "--standard-io", "test/next-nominal-io/file.exfol"] path
        status `shouldBe` Exit.ExitSuccess
        output `shouldBe` "file text"
        errors `shouldBe` ""
        readFile path >>= (`shouldBe` "file text")

prepared :: String -> IO Effects.Plan
prepared source = do
  program <- linked source
  either fail pure (prepareWith Effects.standardIORegistry program)

prepareWith :: [([String], String)] -> Syntax.Program -> Either String Effects.Plan
prepareWith registry program = State.evalState
  (Effects.prepareRegisteredWith Fresh.fromList registry program)
  [UUID.fromWords 0 0 0 identifier | identifier <- [1..100]]

linked :: String -> IO Syntax.Program
linked source = do
  library <- readFile "library/next/io.exfol"
  either (fail . show) pure (Parser.parseProgram "nominal-io" (library ++ "\n" ++ source))

-- Inject a finite source so inspection cannot hide speculative allocations.
-- These are general relation constructions, independent of the I/O protocol.
probeAllocation :: String -> String -> Either String ([Probe.Output], [UUID.UUID])
probeAllocation source query =
  let identifiers = [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]
      (result, remaining) = State.runState
        (Probe.probeWith Fresh.fromList "allocation-source" source query) identifiers
  in case result of
    Probe.Success values -> Right (values, remaining)
    other -> Left ("allocation probe failed: " ++ show other)

noSpeculativeAllocation :: String -> String -> IO ()
noSpeculativeAllocation source query = do
  result <- either fail pure (probeAllocation source query)
  length (fst result) `shouldBe` 1
  snd result `shouldBe` [UUID.fromWords 0 0 0 identifier | identifier <- [1..10]]

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

leftContaining :: String -> Either String a -> Bool
leftContaining needle (Left message) = List.isInfixOf needle message
leftContaining _ _ = False

withAbsentPath :: (FilePath -> IO a) -> IO a
withAbsentPath action = do
  temporary <- Directory.getTemporaryDirectory
  Exception.bracket (IO.openTempFile temporary "exfol-nominal-io")
    (\(path, _) -> do exists <- Directory.doesPathExist path; if exists then Directory.removeFile path else pure ())
    (\(path, handle) -> IO.hClose handle >> Directory.removeFile path >> action path)

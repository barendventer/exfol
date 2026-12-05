module Main (main) where

import qualified Control.Exception as Exception
import qualified Data.List as List
import qualified Data.Map.Strict as Map
import qualified Exfol.Next.IO as Effects
import qualified Exfol.Next.Parser as Parser
import qualified Exfol.Next.XML as XML
import qualified Exfol.Next.XMLCommand as Command
import qualified System.Directory as Directory
import qualified System.Exit as Exit
import qualified System.IO as IO
import qualified System.Process as Process
import Test.Hspec (describe, hspec, it, shouldBe, shouldSatisfy, expectationFailure)

main :: IO ()
main = hspec $ do
  describe "restricted XML editing" $ do
    it "renames nested matching elements and changes attributes" $
      withDocument "<root><item a='old'>A &amp; B</item><group><item/></group></root>" $ \document -> do
        let edited = XML.rename "item" "entry" document >>= XML.setAttribute "entry" "a" "\"<&"
        shouldBe (fmap XML.render edited) (Right "<root><entry a=\"&quot;&lt;&amp;\">A &amp; B</entry><group><entry a=\"&quot;&lt;&amp;\"/></group></root>")
    it "deletes attributes and extracts matching subtrees" $
      withDocument "<root><item a='old'>one</item><item>two</item></root>" $ \document ->
        shouldBe (XML.extract "item" (XML.deleteAttribute "item" "a" document)) "<item>one</item><item>two</item>"
    it "updates only existing attributes, and extracts the first attribute value" $
      withDocument "<root><item a='one'/><item/></root>" $ \document -> do
        shouldBe (fmap XML.render (XML.updateAttribute "item" "a" "two" document)) (Right "<root><item a=\"two\"/><item/></root>")
        shouldBe (XML.attributeValue "item" "a" document) "one"
    it "preserves mixed text, comments, Unicode and escaped character data" $ do
      let source = "<?xml version='1.0' encoding='UTF-8'?><!--before--><r>🌱<![CDATA[<x>]]>&#13;]]&gt;<!--inside--></r>"
      withDocument source $ \document -> do
        let printed = XML.render document
        shouldBe (fmap XML.render (XML.parse printed)) (Right printed)
        shouldSatisfy printed (List.isInfixOf "&#13;")
    mapM_ (\source -> it ("rejects malformed/unsupported XML: " ++ source) $ shouldSatisfy (XML.parse source) isLeft)
      ["<a><b></a>", "<a x='1' x='2'/>", "<a>&unknown;</a>", "<!DOCTYPE a><a/>",
       "<a/><?other x?>", "<?xml version=\'1.0\' standalone=\'yes\' encoding=\'UTF-8\'?><a/>", "<a/><b/>", "<a>&#0;</a>", "<a>]]></a>", "<a><!--bad--comment--></a>"]
  describe "savepoints and simulated commit" $ do
    it "rolls back tentative file and stdout edits before trying another branch" $ do
      source <- readFile "examples/next/xml/fallback.exfol"
      withPlan source $ \plan -> case Effects.simulate initial plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Map.lookup "db.xml" (Effects.files world)) (Just "<root><item status=\"ready\"/></root>")
          shouldBe (Effects.output world) "committed\n"
          shouldBe (length (filter (== Effects.ReadFile "db.xml") (Effects.requests world))) 1
          shouldSatisfy (show (Effects.requests world)) (not . List.isInfixOf "discarded")
    it "revisits a nested savepoint after its continuation fails" $ do
      source <- readFile "examples/next/xml/nested.exfol"
      withPlan source $ \plan -> case Effects.simulate initial plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Map.lookup "db.xml" (Effects.files world)) (Just "<wanted/>")
          shouldBe (Effects.output world) "<wanted/>"
    it "restores the parent overlay after a failed child" $ do
      source <- readFile "examples/next/xml/parent-savepoint.exfol"
      withPlan source $ \plan -> case Effects.simulate initial plan of
        Left problem -> expectationFailure problem
        Right world -> do
          shouldBe (Map.lookup "db.xml" (Effects.files world)) (Just "<parent/>")
          shouldBe (Effects.output world) "<parent/>"
    it "commits no writes or console output when every branch fails" $ do
      source <- readFile "examples/next/xml/all-fail.exfol"
      withPlan source $ \plan -> do
        shouldBe (Effects.simulate initial plan) (Left "all transaction alternatives failed")
        -- A custom handler rejects any commit: failure must never call it.
        let handler request = pure $ case request of
              Effects.Commit _ -> Left "unexpected commit"
              Effects.ReadText -> Right (Effects.Text "db.xml")
              _ -> Left "unexpected external request"
        Effects.runPlan handler plan >>= \result -> shouldBe result (Left "all transaction alternatives failed")
    it "does not treat unresolved work as permission to choose a fallback" $
      withPlan "main = IO.transaction({ IO.readFile(\"missing\")(?x => IO.done); IO.write(\"fallback\")(IO.done); })(IO.done);" $ \plan ->
        shouldBe (Effects.simulate Effects.emptyWorld plan) (Left "file not found: missing")
    it "refuses live speculative input and multiple-file commits" $ do
      withPlan "main = IO.transaction({IO.readLine(?x => IO.done)})(IO.done);" $ \plan ->
        shouldSatisfy (Effects.simulate Effects.emptyWorld plan) isLeft
      withPlan "main = IO.transaction({IO.writeFile(\"a\")(\"x\")(IO.writeFile(\"b\")(\"y\")(IO.done))})(IO.done);" $ \plan ->
        shouldBe (Effects.simulate Effects.emptyWorld plan) (Left "transaction commit supports at most one file")
    it "commits an append as the final snapshot image, not a live replay" $
      withPlan "main = IO.transaction({IO.appendFile(\"db.xml\")(\"-new\")(IO.done)})(IO.done);" $ \plan -> do
        let handler request = pure $ case request of
              Effects.ReadFile "db.xml" -> Right (Effects.Text "old")
              Effects.Commit [Effects.Write (Effects.File "db.xml" Effects.Replace) "old-new"] -> Right Effects.Written
              _ -> Left "unexpected replay or request"
        Effects.runPlan handler plan >>= \result -> shouldBe result (Right ())
    it "stops after a refused commit without executing the following program" $
      withPlan "main = IO.transaction({IO.writeFile(\"db.xml\")(\"new\")(IO.done)})(IO.write(\"outside\")(IO.done));" $ \plan -> do
        let handler request = pure $ case request of
              Effects.Commit _ -> Left "commit refused"
              _ -> Left "unexpected following request"
        Effects.runPlan handler plan >>= \result -> shouldBe result (Left "commit refused")
    it "reconstructs transactional XML descriptions without replaying requests" $ do
      source <- readFile "examples/next/xml/fallback.exfol"
      withPlan source $ \plan -> withPlan (Effects.renderPlan plan) $ \other ->
        shouldBe (Effects.simulate initial plan) (Effects.simulate initial other)
  describe "XML command and native transactions" $ do
    it "edits a piped document with XMLStarlet-style options" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["xml", "ed", "-r", "//item", "-v", "entry", "-u", "//entry/@status", "-v", "ready", "-"] "<root><item status='new'/></root>"
      shouldBe (status, output, errors) (Exit.ExitSuccess, "<root><entry status=\"ready\"/></root>", "")
    it "extracts elements and attribute values" $ do
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["xml", "sel", "-t", "-c", "//item", "-"] "<root><item a='x'/><item/></root>"
      shouldBe (status, output, errors) (Exit.ExitSuccess, "<item a=\"x\"/><item/>", "")
      (_, value, _) <- Process.readProcessWithExitCode "exfol-next"
        ["xml", "sel", "-t", "-v", "//item/@a", "-"] "<root><item a='x'/></root>"
      shouldBe value "x"
    it "updates a single live file through the commit handler" $ temporary $ \path -> do
      writeFile path "<root><item a='x'/></root>"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["xml", "ed", "-L", "-d", "//item/@a", path] ""
      shouldBe (status, output, errors) (Exit.ExitSuccess, "", "")
      readFile path >>= \text -> shouldBe text "<root><item/></root>"
    it "runs the same branching program against a native file" $ temporary $ \path -> do
      writeFile path "<root><item/></root>"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "examples/next/xml/fallback.exfol"] path
      shouldBe (status, output, errors) (Exit.ExitSuccess, "committed\n", "")
      readFile path >>= \text -> shouldBe text "<root><item status=\"ready\"/></root>"
    it "backtracks through nested savepoints with the native handler" $ temporary $ \path -> do
      writeFile path "<original/>"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "examples/next/xml/nested.exfol"] path
      shouldBe (status, output, errors) (Exit.ExitSuccess, "<wanted/>", "")
      readFile path >>= \text -> shouldBe text "<wanted/>"
    it "leaves the live file and output unchanged after all branches fail" $ temporary $ \path -> do
      writeFile path "original"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["run", "examples/next/xml/all-fail.exfol"] path
      shouldBe status (Exit.ExitFailure 1)
      shouldBe output ""
      shouldBe errors "all transaction alternatives failed\n"
      readFile path >>= \text -> shouldBe text "original"
    it "refuses malformed XML before changing the file" $ temporary $ \path -> do
      writeFile path "<broken>"
      (status, output, errors) <- Process.readProcessWithExitCode "exfol-next"
        ["xml", "ed", "-L", "-r", "//broken", "-v", "fixed", path] ""
      shouldBe status (Exit.ExitFailure 1)
      shouldBe output ""
      shouldSatisfy errors (not . null)
      readFile path >>= \text -> shouldBe text "<broken>"
    it "rejects unsupported XPath rather than pretending no elements matched" $
      shouldSatisfy (Command.compileCommand ["sel", "-t", "-c", "//a[1]", "-"]) isLeft

initial :: Effects.World
initial = Effects.emptyWorld { Effects.input = "db.xml", Effects.files = Map.singleton "db.xml" "<root><item/></root>" }

withPlan :: String -> (Effects.Plan -> IO ()) -> IO ()
withPlan source action = either expectationFailure action (either (Left . show) Effects.prepare (Parser.parseProgram "test" source))

withDocument :: String -> (XML.Document -> IO ()) -> IO ()
withDocument source action = either expectationFailure action (XML.parse source)

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

temporary :: (FilePath -> IO a) -> IO a
temporary = Exception.bracket create Directory.removeFile
  where
    create = do
      directory <- Directory.getTemporaryDirectory
      (path, handle) <- IO.openTempFile directory "exfol-xml-test"
      IO.hClose handle
      pure path

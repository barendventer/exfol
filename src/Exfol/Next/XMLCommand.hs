-- | XMLStarlet-style command subset compiled into the same inspectable Exfol
-- effect descriptions as hand-written programs. No separate file mutation path.
module Exfol.Next.XMLCommand (compileCommand) where

import qualified Data.List as List
import qualified Exfol.Next.Syntax as S
import qualified Exfol.Next.XML as XML

type Edit = S.Expression -> S.Expression

compileCommand :: [String] -> Either String S.Program
compileCommand arguments = case arguments of
  "ed":rest -> edits False [] rest
  ["sel", "-t", "-c", selector, file] -> do
    tag <- tagSelector selector
    pure (program file False (call "XML.extract" [S.Text tag]))
  ["sel", "-t", "-v", selector, file] -> do
    (tag, attribute) <- attributeSelector selector
    pure (program file False (call "XML.attributeValue" [S.Text tag, S.Text attribute]))
  _ -> Left usage
  where
    edits inplace operations rest = case rest of
      "-L":tailArguments -> edits True operations tailArguments
      "-r":selector:"-v":value:tailArguments -> do
        tag <- tagSelector selector
        if XML.validName value then edits inplace (operations ++ [call "XML.rename" [S.Text tag, S.Text value]]) tailArguments else Left "invalid replacement tag name"
      "-u":selector:"-v":value:tailArguments -> do
        (tag, attribute) <- attributeSelector selector
        edits inplace (operations ++ [call "XML.updateAttribute" [S.Text tag, S.Text attribute, S.Text value]]) tailArguments
      "-d":selector:tailArguments -> do
        (tag, attribute) <- attributeSelector selector
        edits inplace (operations ++ [call "XML.deleteAttribute" [S.Text tag, S.Text attribute]]) tailArguments
      [file] | not (null operations) ->
        if inplace && file == "-" then Left "in-place editing requires a file" else
          Right (program file inplace (\source -> foldl (\current operation -> operation current) source operations))
      _ -> Left usage

program :: FilePath -> Bool -> Edit -> S.Program
program file inplace transform = S.Program [S.Bind "main" $
  let document = S.Name ["document"]
      result = transform document
      done = S.Name ["IO", "done"]
      writeResult = if inplace then call "IO.writeFile" [S.Text file, result] done else call "IO.write" [result] done
      transaction = call "IO.transaction" [S.Choice [writeResult]] done
      continuation = S.Associate (S.Introduce "document") transaction
  in if file == "-" then call "IO.readText" [] continuation else call "IO.readFile" [S.Text file] continuation]

call :: String -> [S.Expression] -> S.Expression -> S.Expression
call name arguments lastArgument = foldl S.Apply (S.Name (splitName name)) (arguments ++ [lastArgument])
  where
    splitName value = case break (== '.') value of
      (part, []) -> [part]
      (part, _:rest) -> part : splitName rest

tagSelector :: String -> Either String String
tagSelector selector = case List.stripPrefix "//" selector of
  Just tag | XML.validName tag -> Right tag
  _ -> Left "supported tag selectors have the form //tag (no general XPath)"

attributeSelector :: String -> Either String (String, String)
attributeSelector selector = case List.stripPrefix "//" selector of
  Just rest -> case break (== '/') rest of
    (tag, '/':'@':attribute) | XML.validName tag && XML.validName attribute -> Right (tag, attribute)
    _ -> Left "supported attribute selectors have the form //tag/@attribute"
  Nothing -> Left "supported attribute selectors have the form //tag/@attribute"

usage :: String
usage = "xml ed [-L] (-r //tag -v NAME | -u //tag/@attr -v VALUE | -d //tag/@attr)... FILE; xml sel -t (-c //tag | -v //tag/@attr) FILE; use - for stdin"

{-# LANGUAGE GADTs #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Restricted pure XML editing for the effects experiment. No DTD loading,
-- XPath engine or namespace resolution. Names are ASCII; Unicode text is kept.
module Exfol.Next.XML (Document, parse, render, rename, setAttribute, deleteAttribute, extract, hasTag, validName, updateAttribute, attributeValue) where

import Control.Applicative ((<|>))
import qualified Data.Char as Char
import qualified Data.List as List
import qualified Numeric
import qualified Text.Parsec as P
import qualified Text.Parsec.String as PS

data Node where
  Element :: String -> [(String, String)] -> [Node] -> Node
  Text :: String -> Node
  Comment :: String -> Node
deriving instance Eq Node
deriving instance Show Node
data Document = Document [Node] Node [Node] deriving (Eq, Show)

-- | Finite recursive descent. Each nested element consumes its opening tag.
-- Unsupported declarations are rejected, not silently discarded.
--
-- >>> fmap render (parse "<item a='&amp;'/>")
-- Right "<item a=\"&amp;\"/>"
parse :: String -> Either String Document
parse source = either (Left . show) Right $ P.parse document "XML" (normalize source)
  where
    normalize [] = []
    normalize ('\r':'\n':rest) = '\n' : normalize rest
    normalize ('\r':rest) = '\n' : normalize rest
    normalize (c:rest) = c : normalize rest

document :: PS.Parser Document
document = do
  _ <- P.optional (P.char '\xfeff')
  _ <- P.optional declaration
  before <- P.many misc
  root <- element
  after <- P.many misc
  _ <- P.eof
  pure (Document before root after)
  where
    declaration = do
      _ <- P.try (P.string "<?xml")
      raw <- P.lookAhead (P.manyTill P.anyChar (P.try (P.string "?>")))
      if elem '&' raw then fail "entity references are not allowed in an XML declaration" else pure ()
      attributes <- P.many1 attribute
      spaces
      _ <- P.string "?>"
      case attributes of
        ("version", "1.0"):rest | validDeclaration rest -> pure ()
        _ -> fail "only XML 1.0 UTF-8 declarations are supported"
    validDeclaration rest = case rest of
      [] -> True
      [("encoding", encoding)] -> map Char.toUpper encoding == "UTF-8"
      [("standalone", standalone)] -> elem standalone ["yes", "no"]
      [("encoding", encoding), ("standalone", standalone)] ->
        map Char.toUpper encoding == "UTF-8" && elem standalone ["yes", "no"]
      _ -> False

spaces :: PS.Parser ()
spaces = P.skipMany (P.oneOf " \t\r\n")

name :: PS.Parser String
name = (:) <$> P.oneOf (['a'..'z'] ++ ['A'..'Z'] ++ "_:") <*> P.many (P.oneOf (['a'..'z'] ++ ['A'..'Z'] ++ ['0'..'9'] ++ "_:.-"))

validName :: String -> Bool
validName text = case P.parse (name <* P.eof) "name" text of Right _ -> True; Left _ -> False

validCharacter :: Char -> Bool
validCharacter c = elem c "\t\n\r" || let n = Char.ord c in
  (n >= 0x20 && n <= 0xd7ff) || (n >= 0xe000 && n <= 0xfffd) || (n >= 0x10000 && n <= 0x10ffff)

reference :: PS.Parser Char
reference = do
  _ <- P.char '&'
  value <- P.many1 (P.noneOf ";< \t\n\r")
  _ <- P.char ';'
  case value of
    "amp" -> pure '&'
    "lt" -> pure '<'
    "gt" -> pure '>'
    "quot" -> pure '"'
    "apos" -> pure '\''
    '#':'x':digits -> numeric 16 digits
    '#':digits -> numeric 10 digits
    _ -> fail "unsupported entity reference (DTDs are not supported)"
  where
    numeric base digits
      | null digits = fail "empty character reference"
      | otherwise = case (if base == (16 :: Int) then Numeric.readHex digits else Numeric.readDec digits) :: [(Integer,String)] of
          [(n, "")] | n <= 0x10ffff && validCharacter (Char.chr (fromInteger n)) -> pure (Char.chr (fromInteger n))
          _ -> fail "invalid XML character reference"

attribute :: PS.Parser (String, String)
attribute = P.try $ do
  _ <- P.many1 (P.oneOf " \t\r\n")
  key <- name
  spaces
  _ <- P.char '='
  spaces
  quote <- P.oneOf "\"'"
  value <- P.many (reference <|> (normalize <$> P.satisfy (\c -> c /= quote && notElem c "<&" && validCharacter c)))
  _ <- P.char quote
  pure (key, value)
  where normalize c = if elem c "\t\r\n" then ' ' else c

element :: PS.Parser Node
element = do
  _ <- P.char '<'
  tag <- name
  attributes <- P.many attribute
  if length attributes /= length (List.nub (map fst attributes)) then fail "duplicate attribute" else pure ()
  spaces
  (P.try (P.string "/>") *> pure (Element tag attributes [])) <|> do
    _ <- P.char '>'
    children <- P.manyTill content (P.try (P.string "</"))
    closing <- name
    spaces
    _ <- P.char '>'
    if closing == tag then pure (Element tag attributes children) else fail "mismatched closing tag"

content :: PS.Parser Node
content = comment <|> cdata <|> element <|> textNode

comment :: PS.Parser Node
comment = do
  _ <- P.try (P.string "<!--")
  body <- P.manyTill (P.satisfy validCharacter) (P.try (P.string "-->"))
  if List.isInfixOf "--" body || (not (null body) && last body == '-') then fail "invalid XML comment" else pure (Comment body)

cdata :: PS.Parser Node
cdata = Text <$> (P.try (P.string "<![CDATA[") *> P.manyTill (P.satisfy validCharacter) (P.try (P.string "]]>")))

textNode :: PS.Parser Node
textNode = do
  Text <$> P.many1 (P.notFollowedBy (P.try (P.string "]]>")) *> (reference <|> P.satisfy (\c -> notElem c "<&" && validCharacter c)))

misc :: PS.Parser Node
misc = comment <|> (Text <$> P.many1 (P.oneOf " \t\r\n"))

render :: Document -> String
render (Document before root after) = concatMap renderNode (before ++ [root] ++ after)

renderNode :: Node -> String
renderNode node = case node of
  Text text -> escape text
  Comment text -> "<!--" ++ text ++ "-->"
  Element tag attributes children ->
    "<" ++ tag ++ concatMap (\(key,value) -> " " ++ key ++ "=\"" ++ escapeAttribute value ++ "\"") attributes
      ++ if null children then "/>" else ">" ++ concatMap renderNode children ++ "</" ++ tag ++ ">"
  where
    escapeAttribute = concatMap (\c -> case c of '\t' -> "&#9;"; '\n' -> "&#10;"; '\r' -> "&#13;"; _ -> escape [c])

escape :: String -> String
escape = concatMap (\c -> case c of '\r' -> "&#13;"; '&' -> "&amp;"; '<' -> "&lt;"; '>' -> "&gt;"; '"' -> "&quot;"; _ -> [c])

mapElements :: (Node -> Node) -> Document -> Document
mapElements transform (Document before root after) = Document before (go root) after
  where
    go (Element tag attributes children) = transform (Element tag attributes (map go children))
    go node = node

rename :: String -> String -> Document -> Either String Document
rename old new documentValue
  | not (validName new) = Left "invalid replacement tag name"
  | otherwise = Right $ mapElements (\node -> case node of
      Element tag attributes children | tag == old -> Element new attributes children
      _ -> node) documentValue

setAttribute :: String -> String -> String -> Document -> Either String Document
setAttribute tag key value documentValue
  | not (validName key) || not (all validCharacter value) = Left "invalid attribute name or value"
  | otherwise = Right $ mapElements (\node -> case node of
      Element current attributes children | current == tag -> Element current (replace attributes) children
      _ -> node) documentValue
  where
    replace attributes
      | elem key (map fst attributes) = map (\(k,v) -> (k, if k == key then value else v)) attributes
      | otherwise = attributes ++ [(key,value)]

deleteAttribute :: String -> String -> Document -> Document
deleteAttribute tag key = mapElements (\node -> case node of
  Element current attributes children | current == tag -> Element current (filter ((/= key) . fst) attributes) children
  _ -> node)

selected :: String -> Document -> [Node]
selected tag (Document _ root _) = go root
  where
    go node@(Element current _ children) = (if current == tag then [node] else []) ++ concatMap go children
    go _ = []

extract :: String -> Document -> String
extract tag = concatMap renderNode . selected tag

hasTag :: String -> Document -> Bool
hasTag tag = not . null . selected tag

-- | Updating existing attributes follows the XMLStarlet update subset.
updateAttribute :: String -> String -> String -> Document -> Either String Document
updateAttribute tag key value documentValue
  | not (validName key) || not (all validCharacter value) = Left "invalid attribute name or value"
  | otherwise = Right $ mapElements (\node -> case node of
      Element current attributes children | current == tag ->
        Element current (map (\(k,v) -> (k, if k == key then value else v)) attributes) children
      _ -> node) documentValue

attributeValue :: String -> String -> Document -> String
attributeValue tag key documentValue = case [value | Element _ attributes _ <- selected tag documentValue, (current,value) <- attributes, current == key] of
  [] -> ""
  first:_ -> first

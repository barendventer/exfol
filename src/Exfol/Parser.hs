{-# LANGUAGE GADTs #-}

-- | A terminating parser for the first concrete syntax slice.
-- All repeated parsers consume at least one token; recursive expression parsing
-- descends past an operator, opening delimiter, or prefix. This module only
-- constructs syntax: successful parsing is not proof of a valid Exfol definition.
module Exfol.Parser (parseProgram, parseExpression, renderError) where

import Control.Applicative ((<|>))
import qualified Data.Char as Char
import qualified Exfol.Syntax as Syntax
import qualified Text.Parsec as Parse
import qualified Text.Parsec.String as ParseString

type Parser = ParseString.Parser

-- | Parse an entire file, retaining its filename in spans and errors.
--
-- >>> fmap (const "parsed") (parseProgram "example.exfol" "empty no\nyes = { ?x => ?x }")
-- Right "parsed"
-- >>> either (const "rejected") (const "parsed") (parseProgram "bad.exfol" "x = :oldSymbol")
-- "rejected"
parseProgram :: FilePath -> String -> Either Parse.ParseError Syntax.Program
parseProgram = Parse.parse (space *> (Syntax.Program <$> declarations) <* Parse.eof)

-- | Parse one expression, requiring complete consumption.
--
-- >>> fmap (const "parsed") (parseExpression "repl" "(if f) then g else h")
-- Right "parsed"
parseExpression :: FilePath -> String -> Either Parse.ParseError (Syntax.Located Syntax.Expression)
parseExpression = Parse.parse (space *> expression <* Parse.eof)

-- | Render filename, line, column, and expected syntax from a parse error.
renderError :: Parse.ParseError -> String
renderError = show

space :: Parser ()
space = Parse.skipMany (Parse.skipMany1 (Parse.satisfy Char.isSpace) <|> comment)
  where comment = Parse.char '#' *> Parse.skipMany (Parse.noneOf "\n")

lexeme :: Parser a -> Parser a
lexeme parser = parser <* space

symbol :: String -> Parser String
symbol = lexeme . Parse.string

identifierCharacter :: Parser Char
identifierCharacter = asciiLetter <|> Parse.oneOf "0123456789_"

asciiLetter :: Parser Char
asciiLetter = Parse.oneOf (['a'..'z'] ++ ['A'..'Z'])

reserved :: [String]
reserved = ["true", "false", "new", "free", "empty", "then", "else", "if", "unless", "converse", "function", "this", "assert"]

keyword :: String -> Parser ()
keyword word = lexeme (Parse.try (Parse.string word *> Parse.notFollowedBy identifierCharacter))

identifier :: Parser String
identifier = lexeme $ Parse.try $ do
  first <- asciiLetter <|> Parse.char '_'
  rest <- Parse.many identifierCharacter
  let name = first : rest
  if name `elem` reserved then Parse.unexpected ("reserved word " ++ show name)
  else pure name

located :: Parser a -> Parser (Syntax.Located a)
located parser = do
  begin <- Parse.getPosition
  value <- parser
  finish <- Parse.getPosition
  pure (Syntax.Located (Syntax.Span (Parse.sourceName begin) (position begin) (position finish)) value)
  where position p = Syntax.Position (Parse.sourceLine p) (Parse.sourceColumn p)

declarations :: Parser [Syntax.Located Syntax.Declaration]
declarations = Parse.many (located declaration <* Parse.optional (symbol ";"))

declaration :: Parser Syntax.Declaration
declaration = assertion <|> emptyDeclaration <|> namedDeclaration
  where
    assertion = do
      keyword "assert"
      (keyword "empty" *> (Syntax.AssertEmpty <$> expression)) <|> equalityAssertion
    equalityAssertion = do
      left <- expression
      _ <- symbol "=="
      Syntax.AssertEqual left <$> expression
    emptyDeclaration = do
      keyword "empty"
      name <- identifier
      value <- Parse.optionMaybe (symbol "=" *> expression)
      pure (Syntax.Empty name value)
    namedDeclaration = do
      name <- identifier
      (Syntax.Module name <$> between "{" "}" declarations)
        <|> (Syntax.Define name <$> (symbol "=" *> expression))

between :: String -> String -> Parser a -> Parser a
between open close = Parse.between (symbol open) (symbol close)

expression :: Parser (Syntax.Located Syntax.Expression)
expression = chain composition "else" Syntax.Else

composition :: Parser (Syntax.Located Syntax.Expression)
composition = chain prefix "then" Syntax.Then

chain :: Parser (Syntax.Located Syntax.Expression) -> String -> Syntax.Binary
      -> Parser (Syntax.Located Syntax.Expression)
chain operand word operator = Parse.chainl1 operand $ do
  keyword word
  pure $ \left right -> Syntax.Located
    (Syntax.Span (Syntax.file (Syntax.location left))
      (Syntax.start (Syntax.location left)) (Syntax.end (Syntax.location right)))
    (Syntax.Binary operator left right)

prefix :: Parser (Syntax.Located Syntax.Expression)
prefix = located prefixed <|> application
  where
    prefixed = do
      operator <- (keyword "if" *> pure Syntax.If)
        <|> (keyword "unless" *> pure Syntax.Unless)
        <|> (keyword "converse" *> pure Syntax.Converse)
      Syntax.Unary operator <$> prefix

application :: Parser (Syntax.Located Syntax.Expression)
application = atom >>= suffix
  where
    suffix target = (do
      argument <- between "(" ")" expression
      finish <- Parse.getPosition
      let spanOfCall = Syntax.Span (Syntax.file (Syntax.location target))
            (Syntax.start (Syntax.location target))
            (Syntax.Position (Parse.sourceLine finish) (Parse.sourceColumn finish))
      suffix (Syntax.Located spanOfCall (Syntax.Apply target argument)))
      <|> pure target

atom :: Parser (Syntax.Located Syntax.Expression)
atom = between "(" ")" expression <|> located value
  where
    value = (keyword "true" *> pure (Syntax.Boolean True))
      <|> (keyword "false" *> pure (Syntax.Boolean False))
      <|> (keyword "new" *> pure Syntax.Fresh)
      <|> (keyword "free" *> pure Syntax.Free)
      <|> (Syntax.Parameter <$> (Parse.char '?' *> identifier))
      <|> (Syntax.Text <$> stringLiteral)
      <|> integerLiteral
      <|> (Syntax.Tuple <$> between "[" "]" (expression `Parse.sepBy` symbol ","))
      <|> (Syntax.Relation <$> between "{" "}" (association `Parse.sepEndBy` symbol ";"))
      <|> (Syntax.Name <$> identifier `Parse.sepBy1` symbol ".")

association :: Parser (Syntax.Located Syntax.Association)
association = located (Syntax.Association <$> expression <*> (symbol "=>" *> expression))

integerLiteral :: Parser Syntax.Expression
integerLiteral = lexeme $ do
  sign <- Parse.option id (Parse.char '-' *> pure negate)
  digits <- Parse.many1 (Parse.oneOf "0123456789")
  Parse.notFollowedBy identifierCharacter
  pure (Syntax.Integer (sign (read digits)))

-- | Deliberately small escape vocabulary, shared with the highlighting grammar.
stringLiteral :: Parser String
stringLiteral = lexeme (Parse.between (Parse.char '"') (Parse.char '"') (Parse.many character))
  where
    character = Parse.noneOf "\"\\\n\r" <|> escaped
    escaped = do
      _ <- Parse.char '\\'
      code <- Parse.oneOf "\"\\nrt"
      pure $ case code of
        'n' -> '\n'
        'r' -> '\r'
        't' -> '\t'
        other -> other

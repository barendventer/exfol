{-# LANGUAGE GADTs #-}

-- | A terminating parser for the first concrete syntax slice.
-- All repeated parsers consume at least one token; recursive expression parsing
-- descends past an operator, opening delimiter, or prefix. This module only
-- constructs syntax: successful parsing is not proof of a valid Exfol definition.
module Exfol.Parser (parseProgram, parseExpression, renderError) where

import Control.Applicative ((<|>))
import qualified Data.Char as Char
import qualified Numeric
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
reserved = ["import", "from", "reduce", "kinds", "true", "false", "new", "free", "empty", "then", "else", "if", "unless", "converse", "function", "injective", "functions", "injections", "this", "assert", "where", "let", "in"]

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
declaration = importDeclaration <|> assertion <|> emptyDeclaration <|> namedDeclaration
  where
    importDeclaration = do
      keyword "import"
      constructor <- Parse.option Syntax.Import (keyword "new" *> pure Syntax.GenerativeImport)
      name <- identifier
      keyword "from"
      constructor name <$> stringLiteral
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
      value <- Parse.optionMaybe (symbol "=" *> definition name)
      pure (Syntax.Empty name value)
    namedDeclaration = do
      name <- identifier
      (Syntax.Module name <$> between "{" "}" declarations)
        <|> (Syntax.Define name <$> (symbol "=" *> definition name))

-- A declaration clause binds its name to the initializer's result, not a
-- recursive initializer. Association clauses instead share the row's binders.
definition :: String -> Parser (Syntax.Located Syntax.Expression)
definition name = restricted (Just name)

-- Parenthesized constraints have no result-name binder.
restricted :: Maybe String -> Parser (Syntax.Located Syntax.Expression)
restricted name = do
  body <- expression
  clauses <- Parse.optionMaybe conditions
  pure $ case clauses of
    Nothing -> body
    Just xs -> Syntax.Located (Syntax.location body) (Syntax.Restricted name body xs)

conditions :: Parser [Syntax.Located Syntax.Condition]
conditions = keyword "where" *> (located condition `Parse.sepBy1` symbol ",")
  where
    condition = Parse.try (do
      keyword "outside"
      (relation,argument) <- between "(" ")" $ do
        relation <- expression
        _ <- symbol ","
        argument <- expression
        pure (relation,argument)
      pure (Syntax.Outside relation argument)) <|> do
        left <- expression
        operator <- (symbol "!=" *> pure Syntax.Different)
          <|> (symbol "=" *> pure Syntax.Equal)
          <|> (keyword "in" *> pure Syntax.Member)
        operator left <$> expression

between :: String -> String -> Parser a -> Parser a
between open close = Parse.between (symbol open) (symbol close)

expression :: Parser (Syntax.Located Syntax.Expression)
expression = located localBinding <|> chain composition "else" Syntax.Else
  where
    localBinding = do
      keyword "let"
      name <- identifier
      _ <- symbol "="
      initializer <- definition name
      keyword "in"
      Syntax.Let name initializer <$> expression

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
prefix = located uniqueRelation <|> located prefixed <|> application
  where
    uniqueRelation = do
      property <- (keyword "function" *> pure Syntax.Functional) <|> (keyword "injective" *> pure Syntax.Injective)
      Syntax.UniqueRelation property <$> prefix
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
atom = between "(" ")" (restricted Nothing) <|> located value
  where
    value = (keyword "reduce" *> (Syntax.Reduce <$> between "(" ")" expression))
      <|> (keyword "functions" *> pure (Syntax.PropertyDomain Syntax.Functional))
      <|> (keyword "injections" *> pure (Syntax.PropertyDomain Syntax.Injective))
      <|> (keyword "kinds" *> (Syntax.KindDomain <$> between "[" "]" (kind `Parse.sepBy` symbol ",")))
      <|> Parse.try (keyword "tag" *> (Syntax.TagLiteral <$> stringLiteral))
      <|> (keyword "true" *> pure (Syntax.Boolean True))
      <|> (keyword "false" *> pure (Syntax.Boolean False))
      <|> (keyword "new" *> pure Syntax.Fresh)
      <|> (keyword "free" *> pure Syntax.Free)
      <|> (Syntax.Enclosing <$> (symbol "^" *> between "(" ")" expression))
      <|> (Syntax.Parameter <$> (Parse.char '?' *> identifier))
      <|> (Syntax.Text <$> stringLiteral)
      <|> integerLiteral
      <|> (Syntax.Tuple <$> between "[" "]" (expression `Parse.sepBy` symbol ","))
      <|> (Syntax.Relation <$> between "{" "}" (association `Parse.sepEndBy` symbol ";"))
      <|> (Syntax.Name <$> identifier `Parse.sepBy1` symbol ".")

kind :: Parser Syntax.ValueKind
kind = (keyword "boolean" *> pure Syntax.BooleanKind)
  <|> (keyword "integer" *> pure Syntax.IntegerKind)
  <|> (keyword "text" *> pure Syntax.TextKind)
  <|> (keyword "tag" *> pure Syntax.TagKind)
  <|> (keyword "tuple" *> pure Syntax.TupleKind)
  <|> (keyword "relation" *> pure Syntax.RelationKind)

association :: Parser (Syntax.Located Syntax.Association)
association = located $ do
  input <- expression
  _ <- symbol "=>"
  output <- expression
  clauses <- Parse.optionMaybe conditions
  pure $ case clauses of
    Nothing -> Syntax.Association input output
    Just xs -> Syntax.ConstrainedAssociation input output xs

integerLiteral :: Parser Syntax.Expression
integerLiteral = lexeme $ do
  sign <- Parse.option id (Parse.char '-' *> pure negate)
  digits <- Parse.many1 (Parse.oneOf "0123456789")
  Parse.notFollowedBy identifierCharacter
  pure (Syntax.Integer (sign (read digits)))

-- | Source escapes, including bounded Unicode code points for arbitrary text.
stringLiteral :: Parser String
stringLiteral = lexeme (Parse.between (Parse.char '"') (Parse.char '"') (Parse.many character))
  where
    character = Parse.noneOf "\"\\\n\r" <|> escaped
    escaped = do
      _ <- Parse.char '\\'
      unicode <|> simple
    unicode = do
      _ <- Parse.char 'u'
      digits <- Parse.between (Parse.char '{') (Parse.char '}') (Parse.many1 Parse.hexDigit)
      case Numeric.readHex digits of
        [(number, "")] | length digits <= 6 && number >= 0 && number <= 0x10ffff -> pure (Char.chr number)
        _ -> fail "Unicode escape is outside the character range"
    simple = do
      code <- Parse.oneOf "\"\\nrt"
      pure $ case code of
        'n' -> '\n'
        'r' -> '\r'
        't' -> '\t'
        other -> other

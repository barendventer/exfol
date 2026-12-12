-- | Independent parser for the family grammar. Every recursive cycle consumes
-- a delimiter, prefix or operator; every repetition consumes a token. Parsing
-- terminates on finite input. Scope, quote staging and import validity belong
-- to elaboration, not this syntactic pass.
module Exfol.Next.Parser (parseExpression, parseProgram) where

import Control.Applicative ((<|>))
import qualified Data.Char as Char
import qualified Exfol.Next.Syntax as Syntax
import qualified Numeric
import qualified Text.Parsec as Parse
import qualified Text.Parsec.String as ParseString

type Parser = ParseString.Parser

parseExpression :: FilePath -> String -> Either Parse.ParseError Syntax.Expression
parseExpression = Parse.parse (space *> expression <* Parse.eof)

parseProgram :: FilePath -> String -> Either Parse.ParseError Syntax.Program
parseProgram = Parse.parse (space *> (Syntax.Program <$> declarations) <* Parse.eof)

space :: Parser ()
space = Parse.skipMany (Parse.skipMany1 (Parse.satisfy Char.isSpace) <|> comment)
  where comment = Parse.char '#' *> Parse.skipMany (Parse.noneOf "\n")

lexeme :: Parser a -> Parser a
lexeme parser = parser <* space

symbol :: String -> Parser String
symbol = lexeme . Parse.string

initial :: Parser Char
initial = Parse.oneOf (['a'..'z'] ++ ['A'..'Z'] ++ "_")

continuation :: Parser Char
continuation = initial <|> Parse.oneOf ['0'..'9']

keyword :: String -> Parser ()
keyword word = lexeme (Parse.try (Parse.string word *> Parse.notFollowedBy continuation))

identifier :: Parser String
identifier = lexeme $ Parse.try $ do
  name <- (:) <$> initial <*> Parse.many continuation
  if name `elem` ["namespace", "module", "import", "fresh", "new", "free", "not", "let", "in", "this", "collect", "from"]
    then Parse.unexpected ("reserved word " ++ name)
    else pure name

qualifiedDot :: Parser ()
qualifiedDot = lexeme (Parse.try (Parse.char '.' *> Parse.notFollowedBy (Parse.char '.')))

expression :: Parser Syntax.Expression
expression = Parse.chainl1 association (Syntax.Guard <$ symbol ":")

association :: Parser Syntax.Expression
association = do
  input <- complement
  Parse.option input (Syntax.Associate input <$> (symbol "=>" *> association))

complement :: Parser Syntax.Expression
complement = (keyword "not" *> (Syntax.Not <$> complement))
  <|> importExpression <|> application

application :: Parser Syntax.Expression
application = Parse.chainl1 selection (pure Syntax.Apply)

selection :: Parser Syntax.Expression
selection = (Syntax.Select <$> (Parse.try (Parse.string "...") *> selection)) <|> atom

atom :: Parser Syntax.Expression
atom = (keyword "new" *> pure Syntax.New)
  <|> (keyword "free" *> pure Syntax.Free)
  <|> (Syntax.Introduce <$> (Parse.char '?' *> identifier))
  <|> (Syntax.Name <$> Parse.sepBy1 identifier qualifiedDot)
  <|> (Syntax.Number <$> number)
  <|> (Syntax.Text <$> stringLiteral)
  <|> choice <|> parenthesized <|> completeProduct
  <|> moduleExpression
  <|> letExpression
  <|> collectExpression
  <|> quoted "'" Syntax.Quote
  <|> quoted "$" Syntax.Embed
  <|> quoted "~" Syntax.Splice

quoted :: String -> (Syntax.Expression -> Syntax.Expression) -> Parser Syntax.Expression
quoted prefix constructor = constructor <$> (symbol prefix *> between "(" ")" expression)

between :: String -> String -> Parser a -> Parser a
between left right = Parse.between (symbol left) (symbol right)

choice :: Parser Syntax.Expression
choice = Syntax.Choice <$> between "{" "}" (Parse.sepEndBy expression (symbol ";"))

-- | The reserved delimiter ends the arbitrary head expression. Unlike ordinary
-- cloud members, every constraint clause requires its terminating semicolon.
collectExpression :: Parser Syntax.Expression
collectExpression = do
  keyword "collect"
  headExpression <- expression
  keyword "from"
  conditions <- between "{" "}" (Parse.many (expression <* symbol ";"))
  pure (Syntax.Collect headExpression conditions)

completeProduct :: Parser Syntax.Expression
completeProduct = Syntax.Complete <$> between "[" "]" (Parse.sepEndBy expression (symbol ","))

parenthesized :: Parser Syntax.Expression
parenthesized = between "(" ")" (annotatedExpression <|> ordinary)
  where
    annotatedExpression :: Parser Syntax.Expression
    annotatedExpression = Syntax.Annotated <$> Parse.many1 annotation <*> expression
    ordinary :: Parser Syntax.Expression
    ordinary = parenthesizedContents

parenthesizedContents :: Parser Syntax.Expression
parenthesizedContents = do
  first <- Parse.optionMaybe expression
  case first of
    Nothing -> pure (Syntax.Array [])
    Just value -> Parse.option value $ do
      _ <- symbol ","
      rest <- Parse.sepEndBy expression (symbol ",")
      pure (Syntax.Array (value : rest))

number :: Parser Integer
number = lexeme $ do
  sign <- Parse.option id (Parse.char '-' *> pure negate)
  digits <- Parse.many1 (Parse.oneOf ['0'..'9'])
  pure (sign (read digits))

stringLiteral :: Parser String
stringLiteral = lexeme (Parse.between (Parse.char '"') (Parse.char '"') (Parse.many character))
  where
    character :: Parser Char
    character = (Parse.char '\\' *> escaped) <|> Parse.satisfy valid
    valid :: Char -> Bool
    valid c = c `notElem` "\"\\\r\n" && scalar (Char.ord c)
    scalar :: Int -> Bool
    scalar n = n <= 0x10ffff && (n < 0xd800 || n > 0xdfff)
    escaped :: Parser Char
    escaped = (Parse.char '"' *> pure '"') <|> (Parse.char '\\' *> pure '\\')
      <|> (Parse.char 'n' *> pure '\n') <|> (Parse.char 'r' *> pure '\r')
      <|> (Parse.char 't' *> pure '\t') <|> unicode
    unicode :: Parser Char
    unicode = do
      _ <- Parse.string "u{"
      digits <- Parse.many1 Parse.hexDigit
      _ <- Parse.char '}'
      case Numeric.readHex digits of
        [(value, "")] | length digits <= 6 && scalar value -> pure (Char.chr value)
        _ -> fail "expected one to six hexadecimal digits denoting a Unicode scalar"

declarations :: Parser [Syntax.Declaration]
declarations = Parse.many declaration

declaration :: Parser Syntax.Declaration
declaration = (Syntax.AnnotatedDeclaration <$> Parse.many1 annotation <*> bareDeclaration)
  <|> bareDeclaration

annotation :: Parser Syntax.Annotation
annotation = do
  _ <- Parse.char '@'
  name <- Parse.sepBy1 identifier qualifiedDot
  arguments <- Parse.option [] (between "(" ")" (Parse.sepBy expression (symbol ",")))
  pure (Syntax.Annotation name arguments)

bareDeclaration :: Parser Syntax.Declaration
bareDeclaration = (keyword "namespace" *> (Syntax.Namespace <$> identifier <*> body))
  <|> (Syntax.Spread <$> (Parse.try (Parse.string "...") *> selection) <* symbol ";")
  <|> (Syntax.Bind <$> identifier <*> (symbol "=" *> expression) <* symbol ";")

body :: Parser [Syntax.Declaration]
body = between "{" "}" declarations

moduleExpression :: Parser Syntax.Expression
moduleExpression = keyword "module" *> (Syntax.Module <$> identifier <*> body)

importExpression :: Parser Syntax.Expression
importExpression = do
  keyword "import"
  fresh <- Parse.option False (keyword "fresh" *> pure True)
  target <- (Syntax.Name <$> Parse.sepBy1 identifier qualifiedDot)
    <|> between "(" ")" expression
  arguments <- Parse.many selection
  pure (Syntax.Import fresh (foldl Syntax.Apply target arguments))

-- | The body extends through the full expression; delimiters bound nested bodies.
letExpression :: Parser Syntax.Expression
letExpression = keyword "let" *> (Syntax.Let <$> body <*> (keyword "in" *> expression))

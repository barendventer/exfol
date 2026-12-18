-- | Independent parser for the family grammar. Every recursive cycle consumes
-- a delimiter, prefix or operator; every repetition consumes a token. Parsing
-- terminates on finite input. Scope, quote staging and import validity belong
-- to elaboration, not this syntactic pass.
module Exfol.Next.Parser
  ( parseExpression, parseProgram, SourceRange (..), parseProgramRanges
  , enclosingExpressionRange, bindingExpressionRange, selectedRangeIsEvaluationContext
  , SelectionContext (..), ContextFrame (..), selectionContextAt
  ) where

import Control.Applicative ((<|>))
import qualified Data.Char as Char
import qualified Data.List as List
import qualified Exfol.Next.Syntax as Syntax
import qualified Numeric
import qualified Text.Parsec as Parse

-- | Half-open offsets in Unicode characters, matching GTK text-buffer offsets.
data SourceRange = SourceRange { rangeStart :: Int, rangeEnd :: Int }
  deriving (Eq, Ord, Show)

-- Binding metadata is instrumentation only; ordinary parsing retains none.
data BindingRange = BindingRange SourceRange SourceRange SourceRange
-- | Lexical scopes surrounding an expression, ordered from outer to inner.
-- Declaration frames contain only the preceding, nonrecursive declarations.
-- CollectScope marks joint comprehension scope for consumers that must reject
-- contextual actions until they can retain its introductions and constraints.
data ContextFrame = Declarations [Syntax.Declaration]
  | AssociationInput Syntax.Expression
  | ModuleScope String
  | CollectScope
  | PreparationScope Syntax.Expression
  deriving (Eq, Show)

data SelectionContext = SelectionContext
  { contextExpression :: Syntax.Expression
  , contextFrames :: [ContextFrame]
  } deriving (Eq, Show)

data RangeState = RangeState Int Int [SourceRange] [SourceRange] Int [BindingRange]
  [ContextFrame] [(SourceRange, SelectionContext)] | NoRanges
type Parser = Parse.Parsec String RangeState

runParser :: Parser a -> FilePath -> String -> Either Parse.ParseError a
runParser parser = Parse.runParser parser NoRanges

runRangeParser :: Parser a -> FilePath -> String -> Either Parse.ParseError a
runRangeParser parser path source = Parse.runParser parser (RangeState (length source) 0 [] [] 0 [] [] []) path source

parseExpression :: FilePath -> String -> Either Parse.ParseError Syntax.Expression
parseExpression = runParser (space *> expression <* Parse.eof)

parseProgram :: FilePath -> String -> Either Parse.ParseError Syntax.Program
parseProgram = runParser (space *> (Syntax.Program <$> declarations) <* Parse.eof)

-- | Parse the authoritative grammar once and return expression-node ranges.
-- Parentheses are selectable even when they do not add an AST constructor.
parseProgramRanges :: FilePath -> String -> Either Parse.ParseError [SourceRange]
parseProgramRanges = runRangeParser $ do
  _ <- space *> declarations <* Parse.eof
  state <- Parse.getState
  pure (case state of NoRanges -> []; RangeState _ _ ranges _ _ _ _ _ -> List.nub ranges)

-- | Choose the smallest strictly enclosing expression. A collapsed selection
-- chooses the smallest node containing the cursor; its right endpoint is outside.
-- This describes syntax only, not an expression's elaborated lexical context.
enclosingExpressionRange :: FilePath -> String -> Int -> Int -> Either Parse.ParseError (Maybe SourceRange)
enclosingExpressionRange path source start end = do
  ranges <- parseProgramRanges path source
  let contains (SourceRange left right) = start >= 0 && end >= start
        && left <= start && end <= right
        && (if start == end then start < right else left < start || end < right)
      ordered = List.sortOn (\r -> (rangeEnd r - rangeStart r, rangeStart r)) (filter contains ranges)
  pure (case ordered of [] -> Nothing; first : _ -> Just first)

-- | Certify an exact syntactic node in an ordinary evaluation position.
-- Quoted/staged syntax, annotation arguments and association inputs are excluded.
selectedRangeIsEvaluationContext :: FilePath -> String -> Int -> Int -> Either Parse.ParseError Bool
selectedRangeIsEvaluationContext path source start end = runRangeParser parser path source
  where
    parser = do
      _ <- space *> declarations <* Parse.eof
      state <- Parse.getState
      let selected = SourceRange start end
      pure (case state of
        NoRanges -> False
        RangeState _ _ ranges blocked _ _ _ _ -> selected `elem` ranges && selected `notElem` blocked)

blockedContext :: Parser a -> Parser a
blockedContext parser = do
  Parse.modifyState $ mapRangeState (\total end ranges blocked depth -> RangeState total end ranges blocked (depth + 1) [] [] [])
  result <- parser
  Parse.modifyState $ mapRangeState (\total end ranges blocked depth -> RangeState total end ranges blocked (depth - 1) [] [] [])
  pure result

blockWithin :: Int -> Int -> Parser ()
blockWithin start end = Parse.modifyState $ mapRangeState $ \total lastEnd ranges blocked depth ->
  RangeState total lastEnd ranges
    (filter (\r -> start <= rangeStart r && rangeEnd r <= end) ranges ++ blocked) depth [] [] []

-- Ordinary evaluation parses share the grammar but never compute offsets or
-- retain instrumentation lists.
mapRangeState :: (Int -> Int -> [SourceRange] -> [SourceRange] -> Int -> RangeState) -> RangeState -> RangeState
mapRangeState _ NoRanges = NoRanges
mapRangeState transform (RangeState total end ranges blocked depth bindings frames contexts) =
  case transform total end ranges blocked depth of
    RangeState nextTotal nextEnd nextRanges nextBlocked nextDepth _ _ _ ->
      RangeState nextTotal nextEnd nextRanges nextBlocked nextDepth bindings frames contexts
    NoRanges -> NoRanges

-- Remaining-input lengths give exact character offsets, including tabs and
-- non-BMP characters. This deliberately simple implementation can take quadratic
-- time in source length for range APIs only; ordinary evaluation parses bypass
-- this work. No substring is reparsed and parsing always terminates.
offset :: Parser Int
offset = do
  state <- Parse.getState
  case state of
    NoRanges -> pure 0
    RangeState total _ _ _ _ _ _ _ -> do
      remaining <- Parse.getInput
      pure (total - length remaining)

recordRange :: Int -> Parser ()
recordRange start = Parse.modifyState $ mapRangeState $ \total end ranges blocked depth ->
  let range = SourceRange start end
  in RangeState total end (range : ranges) (if depth > 0 then range : blocked else blocked) depth [] [] []

ranged :: Parser Syntax.Expression -> Parser Syntax.Expression
ranged parser = do
  start <- offset
  result <- parser
  recordRange start
  recordContext start result
  pure result

-- Every intermediate left-associated application/guard is an expression node.
chainExpressions :: Parser Syntax.Expression -> Parser (Syntax.Expression -> Syntax.Expression -> Syntax.Expression) -> Parser Syntax.Expression
chainExpressions operand operator = do
  start <- offset
  first <- operand
  let rest left = (do
        combine <- operator
        right <- operand
        recordRange start
        recordContext start (combine left right)
        rest (combine left right)) <|> pure left
  rest first

-- | Look up an exact selectable expression with its parser-derived scopes.
-- Quotation, annotation and association-pattern ranges are never certified.
selectionContextAt :: FilePath -> String -> Int -> Int -> Either Parse.ParseError (Maybe SelectionContext)
selectionContextAt path source start end = runRangeParser parser path source
  where
    parser = do
      _ <- space *> declarations <* Parse.eof
      state <- Parse.getState
      pure (case state of
        NoRanges -> Nothing
        RangeState _ _ _ blocked _ _ _ contexts
          | SourceRange start end `elem` blocked -> Nothing
          | otherwise -> lookup (SourceRange start end) contexts)

withFrame :: ContextFrame -> Parser a -> Parser a
withFrame frame parser = do
  Parse.modifyState $ \state -> case state of
    NoRanges -> NoRanges
    RangeState total end ranges blocked depth bindings frames contexts ->
      RangeState total end ranges blocked depth bindings (frames ++ [frame]) contexts
  result <- parser
  Parse.modifyState $ \state -> case state of
    NoRanges -> NoRanges
    RangeState total end ranges blocked depth bindings frames contexts ->
      RangeState total end ranges blocked depth bindings (init frames) contexts
  pure result

recordContext :: Int -> Syntax.Expression -> Parser ()
recordContext start expressionValue = Parse.modifyState $ \state -> case state of
  NoRanges -> NoRanges
  RangeState total end ranges blocked depth bindings frames contexts ->
    RangeState total end ranges blocked depth bindings frames
      ((SourceRange start end, SelectionContext expressionValue frames) : contexts)

space :: Parser ()
space = Parse.skipMany (Parse.skipMany1 (Parse.satisfy Char.isSpace) <|> comment)
  where comment = Parse.char '#' *> Parse.skipMany (Parse.noneOf "\n")

lexeme :: Parser a -> Parser a
lexeme parser = do
  result <- parser
  end <- offset
  Parse.modifyState $ mapRangeState (\total _ ranges blocked depth -> RangeState total end ranges blocked depth [] [] [])
  space
  pure result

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
expression = chainExpressions association (Syntax.Guard <$ symbol ":")

association :: Parser Syntax.Expression
association = ranged $ do
  start <- offset
  input <- complement
  state <- Parse.getState
  let end = case state of NoRanges -> 0; RangeState _ value _ _ _ _ _ _ -> value
  Parse.option input $ do
    _ <- symbol "=>"
    blockWithin start end
    Syntax.Associate input <$> withFrame (AssociationInput input) association

complement :: Parser Syntax.Expression
complement = ranged $ (keyword "not" *> (Syntax.Not <$> complement))
  <|> importExpression <|> application

application :: Parser Syntax.Expression
application = chainExpressions selection (pure Syntax.Apply)

selection :: Parser Syntax.Expression
selection = ranged $ (Syntax.Select <$> (Parse.try (Parse.string "...") *> selection)) <|> atom

atom :: Parser Syntax.Expression
atom = ranged $ (keyword "new" *> pure Syntax.New)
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
quoted prefix constructor = constructor <$> (symbol prefix *> between "(" ")" (blockedContext expression))

between :: String -> String -> Parser a -> Parser a
between left right = Parse.between (symbol left) (symbol right)

choice :: Parser Syntax.Expression
choice = Syntax.Choice <$> between "{" "}" (Parse.sepEndBy expression (symbol ";"))

-- | The reserved delimiter ends the arbitrary head expression. Unlike ordinary
-- cloud members, every constraint clause requires its terminating semicolon.
collectExpression :: Parser Syntax.Expression
collectExpression = do
  keyword "collect"
  withFrame CollectScope $ do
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
    annotatedExpression = Syntax.Annotated <$> Parse.many1 annotation <*> blockedContext expression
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
declarations = loop []
  where
    loop preceding = (do
      next <- withFrame (Declarations (reverse preceding)) declaration
      rest <- loop (next : preceding)
      pure (next : rest)) <|> pure []

declaration :: Parser Syntax.Declaration
declaration = do
  start <- offset
  result <- (Syntax.AnnotatedDeclaration <$> Parse.many1 annotation <*> bareDeclaration)
    <|> bareDeclaration
  end <- tokenEnd
  Parse.modifyState $ \state -> case state of
    NoRanges -> NoRanges
    RangeState total lastEnd ranges blocked depth bindings frames contexts ->
      let extend (BindingRange name declarationRange rhs)
            | rangeEnd declarationRange == end = BindingRange name (SourceRange start end) rhs
            | otherwise = BindingRange name declarationRange rhs
      in RangeState total lastEnd ranges blocked depth (map extend bindings) frames contexts
  pure result

annotation :: Parser Syntax.Annotation
annotation = blockedContext $ do
  _ <- Parse.char '@'
  name <- Parse.sepBy1 identifier qualifiedDot
  arguments <- Parse.option [] (between "(" ")" (Parse.sepBy expression (symbol ",")))
  pure (Syntax.Annotation name arguments)

bareDeclaration :: Parser Syntax.Declaration
bareDeclaration = (keyword "namespace" *> scopedNamespace)
  <|> (Syntax.Spread <$> (Parse.try (Parse.string "...") *> selection) <* symbol ";")
  <|> bindingDeclaration

body :: Parser [Syntax.Declaration]
body = between "{" "}" declarations

moduleExpression :: Parser Syntax.Expression
moduleExpression = do
  keyword "module"
  name <- identifier
  Syntax.Module name <$> withFrame (ModuleScope name) body

scopedNamespace :: Parser Syntax.Declaration
scopedNamespace = do
  name <- identifier
  Syntax.Namespace name <$> withFrame (ModuleScope name) body

importExpression :: Parser Syntax.Expression
importExpression = do
  keyword "import"
  fresh <- Parse.option False (keyword "fresh" *> pure True)
  start <- offset
  target <- ranged ((Syntax.Name <$> Parse.sepBy1 identifier qualifiedDot)
    <|> between "(" ")" expression)
  let arguments left = (do
        right <- selection
        recordRange start
        recordContext start (Syntax.Apply left right)
        arguments (Syntax.Apply left right)) <|> pure left
  Syntax.Import fresh <$> arguments target

-- | The body extends through the full expression; delimiters bound nested bodies.
letExpression :: Parser Syntax.Expression
letExpression = do
  keyword "let"
  bindings <- body
  keyword "in"
  Syntax.Let bindings <$> withFrame (Declarations bindings) preparedExpression

-- | A let body prepares its expression-local introductions together before
-- evaluation. Child selections must retain that scope, including introductions
-- in sibling fields. The body itself is prepared by its normal query entry.
preparedExpression :: Parser Syntax.Expression
preparedExpression = do
  start <- offset
  before <- Parse.getState
  result <- expression
  end <- tokenEnd
  Parse.modifyState $ \state -> case (before,state) of
    (RangeState _ _ _ _ _ _ prefix _, RangeState total lastEnd ranges blocked depth bindings frames contexts) ->
      let attach (range,context)
            | rangeStart range >= start && rangeEnd range <= end
              && range /= SourceRange start end
              && prefix `List.isPrefixOf` contextFrames context =
                (range,context { contextFrames = take (length prefix) (contextFrames context)
                  ++ [PreparationScope result] ++ drop (length prefix) (contextFrames context) })
            | otherwise = (range,context)
      in RangeState total lastEnd ranges blocked depth bindings frames (map attach contexts)
    _ -> state
  pure result

-- | Resolve a declaration-name cursor/selection or an exact whole declaration
-- to its full RHS. Never infer lexical scope from the selected name. Nested
-- metadata is retained even in staged/pattern syntax; evaluation certification
-- remains a separate mandatory check on the returned RHS.
bindingExpressionRange :: FilePath -> String -> Int -> Int -> Either Parse.ParseError (Maybe SourceRange)
bindingExpressionRange path source start end = runRangeParser parser path source
  where
    parser = do
      _ <- space *> declarations <* Parse.eof
      state <- Parse.getState
      let matches (BindingRange name declarationRange _) =
            start >= 0 && end >= start &&
            (if start == end then rangeStart name <= start && start < rangeEnd name
             else SourceRange start end == name || SourceRange start end == declarationRange)
          size (BindingRange _ declarationRange _) = rangeEnd declarationRange - rangeStart declarationRange
      pure (case state of
        NoRanges -> Nothing
        RangeState _ _ _ _ _ bindings _ _ -> case List.sortOn size (filter matches bindings) of
          BindingRange _ _ rhs : _ -> Just rhs
          [] -> Nothing)

bindingDeclaration :: Parser Syntax.Declaration
bindingDeclaration = do
  start <- offset
  name <- identifier
  nameEnd <- tokenEnd
  _ <- symbol "="
  rhsStart <- offset
  rhs <- expression
  rhsEnd <- tokenEnd
  _ <- symbol ";"
  end <- tokenEnd
  Parse.modifyState $ \state -> case state of
    NoRanges -> NoRanges
    RangeState total lastEnd ranges blocked depth bindings frames contexts ->
      RangeState total lastEnd ranges blocked depth
        (BindingRange (SourceRange start nameEnd) (SourceRange start end) (SourceRange rhsStart rhsEnd) : bindings) frames contexts
  pure (Syntax.Bind name rhs)

tokenEnd :: Parser Int
tokenEnd = do
  state <- Parse.getState
  pure (case state of NoRanges -> 0; RangeState _ end _ _ _ _ _ _ -> end)

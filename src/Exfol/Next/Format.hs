{-# LANGUAGE GADTs #-}

-- | Layout for generated syntax. This formatter retains the explicit grouping
-- of 'Syntax.renderExpression'; it changes whitespace only and does not evaluate
-- expressions. Source comments are not represented by the syntax tree.
module Exfol.Next.Format (formatExpression) where

import qualified Data.List as List
import qualified Exfol.Next.Syntax as Syntax

-- | Format an expression at a target width of 88 columns and two-space nesting.
-- Indivisible tokens (notably strings and names) may exceed that width.
formatExpression :: Syntax.Expression -> String
formatExpression = layout 88 . expression

data Doc where
  Token :: String -> Doc
  Break :: String -> Doc
  Join :: [Doc] -> Doc
  Nest :: Doc -> Doc
  Group :: Doc -> Doc

flat :: Doc -> String
flat document = case document of
  Token value -> value
  Break value -> value
  Join values -> concatMap flat values
  Nest value -> flat value
  Group value -> flat value

-- Every recursive call consumes a finite document node. Flattening for a group
-- is inspected only up to the remaining line width before choosing its layout.
layout :: Int -> Doc -> String
layout width document = snd (go 0 0 document)
  where
    go :: Int -> Int -> Doc -> (Int, String)
    go indent column value = case value of
      Token token -> (column + length token, token)
      Break _ -> (indent, '\n' : replicate indent ' ')
      Nest child -> go (indent + 2) column child
      Group child ->
        let rendered = flat child
        in if length (take (max 0 (width - column) + 1) rendered) <= width - column
          then (column + length rendered, rendered)
          else go indent column child
      Join children ->
        let (next, fragments) = List.mapAccumL (go indent) column children
        in (next, concat fragments)

text :: String -> Doc
text = Token

space :: Doc
space = Break " "

surround :: String -> String -> [Doc] -> Doc
surround left right values = Group (Join
  [text left, Nest (Join [Break "", Join values]), Break "", text right])

separated :: String -> [Doc] -> [Doc]
separated punctuation = List.intersperse (Join [text punctuation, space])

parens :: [Doc] -> Doc
parens = surround "(" ")"

expression :: Syntax.Expression -> Doc
expression value = case value of
  Syntax.Name _ -> atom
  Syntax.Introduce _ -> atom
  Syntax.Number _ -> atom
  Syntax.Text _ -> atom
  Syntax.New -> atom
  Syntax.Free -> atom
  Syntax.Choice members -> surround "{" "}" (separated ";" (map expression members))
  Syntax.Array [] -> text "()"
  Syntax.Array [member] -> parens [expression member, text ","]
  Syntax.Array members -> parens (separated "," (map expression members))
  Syntax.Complete members -> surround "[" "]" (separated "," (map expression members))
  Syntax.Collect headExpression conditions -> parens
    [text "collect ", expression headExpression, space, text "from ",
     surround "{" "}" (List.intersperse space
       (map (\condition -> Join [expression condition, text ";"]) conditions))]
  Syntax.Apply function argument -> binary function "" argument
  Syntax.Associate input output -> binary input "=> " output
  Syntax.Guard result condition -> binary result ": " condition
  Syntax.Not condition -> parens [text "not ", expression condition]
  Syntax.Select child -> prefix "..." child
  Syntax.Quote child -> prefix "'" child
  Syntax.Embed child -> prefix "$" child
  Syntax.Splice child -> prefix "~" child
  Syntax.Let declarations result -> parens
    [text "let ", declarationsDoc declarations, space, text "in ", expression result]
  Syntax.Module name declarations -> Group (Join
    [text ("module " ++ name ++ " "), declarationsDoc declarations])
  Syntax.Import fresh target -> parens
    [text (if fresh then "import fresh " else "import "), parens [expression target]]
  Syntax.Annotated annotations child -> parens (annotationsDoc annotations ++ [expression child])
  where
    atom :: Doc
    atom = text (Syntax.renderExpression value)
    binary :: Syntax.Expression -> String -> Syntax.Expression -> Doc
    binary left operator right = parens [expression left, space, text operator, expression right]
    prefix :: String -> Syntax.Expression -> Doc
    prefix operator child = Join [text operator, parens [expression child]]

declarationsDoc :: [Syntax.Declaration] -> Doc
declarationsDoc declarations = surround "{" "}" (List.intersperse space (map declaration declarations))

declaration :: Syntax.Declaration -> Doc
declaration value = case value of
  Syntax.Bind name child -> Group (Join [text (name ++ " ="), Nest (Join [space, expression child]), text ";"])
  Syntax.Namespace name children -> Group (Join [text ("namespace " ++ name ++ " "), declarationsDoc children])
  Syntax.Spread child -> Join [text "...", parens [expression child], text ";"]
  Syntax.AnnotatedDeclaration annotations child -> Group (Join (annotationsDoc annotations ++ [declaration child]))

annotationsDoc :: [Syntax.Annotation] -> [Doc]
annotationsDoc = concatMap annotation
  where
    annotation :: Syntax.Annotation -> [Doc]
    annotation (Syntax.Annotation name arguments) =
      [Join [text ("@" ++ List.intercalate "." name),
        parens (separated "," (map expression arguments))], space]

{-# LANGUAGE GADTs #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Surface syntax for the language-family iteration. These trees are syntax,
-- not evaluated values: in particular, a 'Choice' retains source alternatives
-- until elaboration establishes their set semantics. Names are resolved later.
module Exfol.Next.Syntax
  ( Expression (..), Declaration (..), Annotation (..), Program (..)
  , renderExpression, renderProgram
  ) where

import qualified Data.List as List

-- | Introduction and reference are deliberately different constructors.
-- 'Complete' retains field computations until hygienic elaboration can share
-- them between array construction and its implicit definedness constraint.
data Expression where
  Name :: [String] -> Expression
  Introduce :: String -> Expression
  Number :: Integer -> Expression
  Text :: String -> Expression
  New :: Expression
  Free :: Expression
  Choice :: [Expression] -> Expression
  Array :: [Expression] -> Expression
  Complete :: [Expression] -> Expression
  -- | Project all satisfying local assignments. Body introductions belong to
  -- this scope; elaboration resolves the head after the sequential clauses.
  Collect :: Expression -> [Expression] -> Expression
  Apply :: Expression -> Expression -> Expression
  Associate :: Expression -> Expression -> Expression
  Guard :: Expression -> Expression -> Expression
  Not :: Expression -> Expression
  Select :: Expression -> Expression
  Quote :: Expression -> Expression
  Embed :: Expression -> Expression
  Splice :: Expression -> Expression
  -- | Sequential nonrecursive declarations sharing the enclosing refinement context.
  Let :: [Declaration] -> Expression -> Expression
  Module :: String -> [Declaration] -> Expression
  Import :: Bool -> Expression -> Expression
  Annotated :: [Annotation] -> Expression -> Expression

deriving instance Eq Expression
deriving instance Show Expression

data Declaration where
  Bind :: String -> Expression -> Declaration
  Namespace :: String -> [Declaration] -> Declaration
  Spread :: Expression -> Declaration
  AnnotatedDeclaration :: [Annotation] -> Declaration -> Declaration

deriving instance Eq Declaration
deriving instance Show Declaration

-- | Inert tooling metadata. Arguments are syntax in the annotated lexical scope;
-- they must never be evaluated as part of the annotated program's value.
data Annotation where
  Annotation :: [String] -> [Expression] -> Annotation

deriving instance Eq Annotation
deriving instance Show Annotation

newtype Program = Program [Declaration] deriving (Eq, Show)

-- | Render unambiguous source. Extra grouping avoids depending on a consumer's
-- precedence table. A second parse/render must be textually stable. This is a
-- syntax round trip, not yet the value reconstruction invariant of the evaluator.
--
-- >>> renderExpression (Associate (Introduce "x") (Name ["x"]))
-- "(?x => x)"
renderExpression :: Expression -> String
renderExpression expression = case expression of
  Name parts -> List.intercalate "." parts
  Introduce name -> '?' : name
  Number value -> show value
  Text value -> '"' : concatMap escape value ++ "\""
  New -> "new"
  Free -> "free"
  Choice members -> "{" ++ List.intercalate "; " (map renderExpression members) ++ "}"
  Array [] -> "()"
  Array [member] -> "(" ++ renderExpression member ++ ",)"
  Array members -> "(" ++ List.intercalate ", " (map renderExpression members) ++ ")"
  Complete members -> "[" ++ List.intercalate ", " (map renderExpression members) ++ "]"
  Collect headExpression conditions -> parens
    ("collect " ++ renderExpression headExpression ++ " from { "
      ++ concatMap (\condition -> renderExpression condition ++ "; ") conditions ++ "}")
  Apply function argument -> parens (renderExpression function ++ " " ++ renderExpression argument)
  Associate input output -> parens (renderExpression input ++ " => " ++ renderExpression output)
  Guard value condition -> parens (renderExpression value ++ " : " ++ renderExpression condition)
  Not condition -> parens ("not " ++ renderExpression condition)
  Select value -> "..." ++ parens (renderExpression value)
  Quote value -> "'" ++ parens (renderExpression value)
  Embed value -> "$" ++ parens (renderExpression value)
  Splice value -> "~" ++ parens (renderExpression value)
  Let declarations value -> parens ("let { " ++ renderDeclarations declarations ++ "} in " ++ renderExpression value)
  Module name declarations -> "module " ++ name ++ " { " ++ renderDeclarations declarations ++ "}"
  Import fresh target -> parens ("import " ++ (if fresh then "fresh " else "") ++ parens (renderExpression target))
  Annotated annotations value -> parens (renderAnnotations annotations ++ renderExpression value)
  where
    parens :: String -> String
    parens value = "(" ++ value ++ ")"
    escape :: Char -> String
    escape character = case character of
      '"' -> "\\\""
      '\\' -> "\\\\"
      '\n' -> "\\n"
      '\r' -> "\\r"
      '\t' -> "\\t"
      _ -> [character]

renderDeclarations :: [Declaration] -> String
renderDeclarations = concatMap renderDeclaration
  where
    renderDeclaration :: Declaration -> String
    renderDeclaration declaration = case declaration of
      Bind name value -> name ++ " = " ++ renderExpression value ++ "; "
      Namespace name declarations -> "namespace " ++ name ++ " { " ++ renderDeclarations declarations ++ "} "
      Spread value -> "...(" ++ renderExpression value ++ "); "
      AnnotatedDeclaration annotations value -> renderAnnotations annotations ++ renderDeclaration value

renderAnnotations :: [Annotation] -> String
renderAnnotations = concatMap renderAnnotation
  where
    renderAnnotation :: Annotation -> String
    renderAnnotation (Annotation name arguments) =
      "@" ++ List.intercalate "." name ++ "(" ++ List.intercalate ", " (map renderExpression arguments) ++ ") "

renderProgram :: Program -> String
renderProgram (Program declarations) = renderDeclarations declarations ++ "\n"

{-# LANGUAGE GADTs #-}

-- | Surface syntax only: no name resolution, allocation, or constraint solving.
-- Keeping this tree separate from Core avoids inventing binder IDs in the parser.
-- Derived equality here is syntax equality, not extensional/alpha equality.
module Exfol.Syntax
  ( Position (..), Span (..), Located (..), Program (..)
  , Declaration (..), Expression (..), Association (..), Condition (..), ValueKind (..), RelationProperty (..), Unary (..), Binary (..)
  ) where

-- | Closed runtime value categories. Variables range over these categories;
-- they are not an additional kind. Enum order defines canonical kind-set source.
data ValueKind = BooleanKind | IntegerKind | TextKind | TagKind | TupleKind | RelationKind
  deriving (Eq, Ord, Enum, Bounded, Show)

-- | Uniqueness properties of relations, independent of outer value kinds.
data RelationProperty = Functional | Injective
  deriving (Eq, Ord, Show)

-- | One-based source line and column.
data Position where
  Position :: { line :: Int, column :: Int } -> Position
  deriving (Eq, Show)

-- | Half-open source range. Composite ranges can include inter-token whitespace.
data Span where
  Span :: { file :: FilePath, start :: Position, end :: Position } -> Span
  deriving (Eq, Show)

-- | A syntax node with its source range.
data Located a where
  Located :: { location :: Span, contents :: a } -> Located a
  deriving (Eq, Show)

-- | An ordered file of declarations; order is retained for later resolution.
newtype Program = Program [Located Declaration]
  deriving (Eq, Show)

-- | Definitions, checked assertions, and nested namespaces.
data Declaration where
  GenerativeImport :: String -> FilePath -> Declaration
  Import :: String -> FilePath -> Declaration
  Define :: String -> Located Expression -> Declaration
  Empty :: String -> Maybe (Located Expression) -> Declaration
  Module :: String -> [Located Declaration] -> Declaration
  AssertEqual :: Located Expression -> Located Expression -> Declaration
  -- | Require proved absence of outputs, distinct from a returned empty relation.
  AssertEmpty :: Located Expression -> Declaration
  deriving (Eq, Show)

-- | Unresolved surface forms, with named parameters rather than logical IDs.
data Expression where
  Boolean :: Bool -> Expression
  Integer :: Integer -> Expression
  Text :: String -> Expression
  Name :: [String] -> Expression
  Parameter :: String -> Expression
  -- | Resolve a structural expression in the enclosing association scope.
  Enclosing :: Located Expression -> Expression
  -- | Anonymous logical variable; each occurrence is independent.
  PropertyDomain :: RelationProperty -> Expression
  UniqueRelation :: RelationProperty -> Located Expression -> Expression
  KindDomain :: [ValueKind] -> Expression
  Free :: Expression
  -- | Restore an existing nominal identity, without allocating a new one.
  TagLiteral :: String -> Expression
  -- | The result name is visible only in the attached constraint clause.
  -- | A lexical supporting value binding; the name is absent from its initializer.
  Let :: String -> Located Expression -> Located Expression -> Expression
  Restricted :: Maybe String -> Located Expression -> [Located Condition] -> Expression
  Fresh :: Expression
  Tuple :: [Located Expression] -> Expression
  Relation :: [Located Association] -> Expression
  Reduce :: Located Expression -> Expression
  Apply :: Located Expression -> Located Expression -> Expression
  Unary :: Unary -> Located Expression -> Expression
  Binary :: Binary -> Located Expression -> Located Expression -> Expression
  deriving (Eq, Show)

-- | An input/output syntax pair; binding and constraints are resolved later.
data Association where
  Association :: Located Expression -> Located Expression -> Association
  ConstrainedAssociation :: Located Expression -> Located Expression -> [Located Condition] -> Association
  deriving (Eq, Show)

-- | Finite conjunctions of structural equations, disequalities and positive or
-- negative domain requirements. Membership retains the original subject value.
-- Equality here refines variables; it is not the representation assertion operator.
data Condition where
  Equal :: Located Expression -> Located Expression -> Condition
  Different :: Located Expression -> Located Expression -> Condition
  Member :: Located Expression -> Located Expression -> Condition
  Outside :: Located Expression -> Located Expression -> Condition
  deriving (Eq, Show)

-- | Prefix domain tests and relation reversal.
data Unary = If | Unless | Converse
  deriving (Eq, Show)

-- | Left-associative relation constructors; Then binds tighter than Else.
data Binary = Then | Else
  deriving (Eq, Ord, Show)

{-# LANGUAGE GADTs #-}

-- | Versioned, immutable module interfaces. One source expression reconstructs
-- all exports jointly, preserving captures and cross-export constraints. The
-- format is deliberately a prototype interchange format, not a stable ABI.
module Exfol.ModuleArtifact
  ( ModuleArtifact, exportNames, exportSource, moduleInputs
  , encodeModule, decodeModule, sealDescription, withModuleInputs, ownedTagIds, withOwnedTags ) where

import qualified Data.Set as Set
import qualified Data.UUID.Types as UUID
import qualified Data.List as List
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Text.Read as Read

-- Constructors stay private: names and expression syntax are checked together.
-- Semantic validation occurs when the expression is instantiated by the evaluator.
data ModuleArtifact where
  ModuleArtifact :: String -> [[String]] -> String -> Maybe (Set.Set UUID.UUID) -> ModuleArtifact
  deriving (Eq, Show)

exportNames :: ModuleArtifact -> [[String]]
exportNames (ModuleArtifact _ names _ _) = names

exportSource :: ModuleArtifact -> String
exportSource (ModuleArtifact _ _ source _) = source

-- | Exact source/dependency inputs for cache reuse. This is not a trusted proof
-- or a cryptographic fingerprint; consumers compare the entire string.
moduleInputs :: ModuleArtifact -> String
moduleInputs (ModuleArtifact inputs _ _ _) = inputs

withModuleInputs :: String -> ModuleArtifact -> ModuleArtifact
withModuleInputs inputs (ModuleArtifact _ names source owned) = ModuleArtifact inputs names source owned

-- | Nothing means legacy/unknown provenance, not an empty owned set. Ordinary
-- import can use such artifacts; generative import must request recompilation.
ownedTagIds :: ModuleArtifact -> Maybe [UUID.UUID]
ownedTagIds (ModuleArtifact _ _ _ owned) = Set.toAscList <$> owned

withOwnedTags :: [UUID.UUID] -> ModuleArtifact -> ModuleArtifact
withOwnedTags tags (ModuleArtifact inputs names source _) =
  ModuleArtifact inputs names source (Just (Set.fromList tags))

sealDescription :: [[String]] -> String -> Either String ModuleArtifact
sealDescription names source = do
  if length names == length (List.nub names) then Right () else Left "Duplicate module export"
  if any (\name -> any (\other -> name /= other && name `List.isPrefixOf` other) names) names
    then Left "Module export conflicts with a namespace" else Right ()
  mapM_ validName names
  _ <- either (Left . Parser.renderError) Right (Parser.parseExpression "<module-artifact>" source)
  pure (ModuleArtifact "" names source Nothing)
  where
    validName [] = Left "Empty module export name"
    validName parts = mapM_ validPart parts
    validPart part = case Parser.parseProgram "<module-export>" (part ++ "=0") of
      Right (Syntax.Program [Syntax.Located _ (Syntax.Define name _)]) | name == part -> Right ()
      _ -> Left ("Invalid module export component: " ++ show part)

-- | A small round-trip example:
--
-- >>> let Right artifact = sealDescription [["answer"]] "[42]"
-- >>> fmap exportNames (decodeModule (encodeModule artifact))
-- Right [["answer"]]
-- >>> fmap ownedTagIds (decodeModule (encodeModule (withOwnedTags [] artifact)))
-- Right (Just [])
--
-- Encoding preserves nominal literals, not calls to @new@. Copying an artifact
-- copies a description; importing it instantiates fresh logical binders.
encodeModule :: ModuleArtifact -> String
encodeModule (ModuleArtifact inputs names source owned) =
  show (2 :: Int, inputs, names, source, map UUID.toString . Set.toAscList <$> owned) ++ "\n"

decodeModule :: String -> Either String ModuleArtifact
decodeModule text = case Read.readMaybe text :: Maybe (Int,String,[[String]],String,Maybe [String]) of
  Just (2,inputs,names,source,owned) -> do
    tags <- traverse (traverse parseTag) owned
    artifact <- withModuleInputs inputs <$> sealDescription names source
    pure (maybe artifact (`withOwnedTags` artifact) tags)
  Just (version,_,_,_,_) -> unsupported version
  Nothing -> case Read.readMaybe text :: Maybe (Int,String,[[String]],String) of
    Just (1,inputs,names,source) -> withModuleInputs inputs <$> sealDescription names source
    Just (version,_,_,_) -> unsupported version
    Nothing -> Left "Malformed module artifact"
  where
    parseTag textId = maybe (Left "Invalid module-owned tag identity") Right (UUID.fromString textId)
    unsupported version = Left ("Unsupported module artifact version: " ++ show version)

{-# LANGUAGE GADTs #-}

-- | Versioned, immutable module interfaces. One source expression reconstructs
-- all exports jointly, preserving captures and cross-export constraints. The
-- format is deliberately a prototype interchange format, not a stable ABI.
module Exfol.ModuleArtifact
  ( ModuleArtifact, exportNames, exportSource, moduleInputs
  , encodeModule, decodeModule, sealDescription, withModuleInputs ) where

import qualified Data.List as List
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Text.Read as Read

-- Constructors stay private: names and expression syntax are checked together.
-- Semantic validation occurs when the expression is instantiated by the evaluator.
data ModuleArtifact where
  ModuleArtifact :: String -> [[String]] -> String -> ModuleArtifact
  deriving (Eq, Show)

exportNames :: ModuleArtifact -> [[String]]
exportNames (ModuleArtifact _ names _) = names

exportSource :: ModuleArtifact -> String
exportSource (ModuleArtifact _ _ source) = source

-- | Exact source/dependency inputs for cache reuse. This is not a trusted proof
-- or a cryptographic fingerprint; consumers compare the entire string.
moduleInputs :: ModuleArtifact -> String
moduleInputs (ModuleArtifact inputs _ _) = inputs

withModuleInputs :: String -> ModuleArtifact -> ModuleArtifact
withModuleInputs inputs (ModuleArtifact _ names source) = ModuleArtifact inputs names source

sealDescription :: [[String]] -> String -> Either String ModuleArtifact
sealDescription names source = do
  if length names == length (List.nub names) then Right () else Left "Duplicate module export"
  if any (\name -> any (\other -> name /= other && name `List.isPrefixOf` other) names) names
    then Left "Module export conflicts with a namespace" else Right ()
  mapM_ validName names
  _ <- either (Left . Parser.renderError) Right (Parser.parseExpression "<module-artifact>" source)
  pure (ModuleArtifact "" names source)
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
--
-- Encoding preserves nominal literals, not calls to @new@. Copying an artifact
-- copies a description; importing it instantiates fresh logical binders.
encodeModule :: ModuleArtifact -> String
encodeModule (ModuleArtifact inputs names source) = show (1 :: Int, inputs, names, source) ++ "\n"

decodeModule :: String -> Either String ModuleArtifact
decodeModule text = case Read.readMaybe text of
  Just (1,inputs,names,source) -> withModuleInputs inputs <$> sealDescription names source
  Just (version,_,_,_) -> Left ("Unsupported module artifact version: " ++ show (version :: Int))
  Nothing -> Left "Malformed module artifact"

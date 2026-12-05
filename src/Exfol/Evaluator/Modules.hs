{-# LANGUAGE GADTs #-}

-- | Import one sealed joint expression, never one expression per export. Its
-- lexical binders allocate fresh logical IDs in the destination session; nominal
-- literals register existing identities. No source effect provider is available.
module Exfol.Evaluator.Modules (instantiate) where

import qualified Exfol.Core as Core
import qualified Data.UUID.Types as UUID
import qualified Exfol.Evaluator.Nominal as Nominal
import Exfol.Evaluator.Types
import qualified Exfol.Evaluator.Context as Context
import qualified Exfol.Evaluator.Guard as Guard
import qualified Exfol.Evaluator.Expression as Expression
import qualified Exfol.Evaluator.Runtime as Runtime
import qualified Exfol.ModuleArtifact as Artifact
import qualified Exfol.Fresh.Source as Fresh
import qualified Exfol.Parser as Parser
import qualified Exfol.Syntax as Syntax
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.List as List

instantiate :: Monad m => Bool -> Fresh.Source m -> [String] -> Syntax.Located a -> String -> Artifact.ModuleArtifact
            -> Environment -> Runtime.Evaluation m Environment
instantiate generative source scope node alias artifact (Environment bindings declared issued supply ambient owned) = do
  let names = Artifact.exportNames artifact
      prefix = scope ++ [alias]
      keys = map (prefix ++) names
      allNames = Set.fromList (prefix : concatMap (drop 1 . List.inits) keys)
  if any (`Set.member` declared) (Set.toList (Set.filter (prefix `List.isPrefixOf`) allNames))
    then Runtime.failure node ("Duplicate import namespace: " ++ List.intercalate "." prefix)
    else pure ()
  expression <- either (Runtime.failure node . Parser.renderError) pure
    (Parser.parseExpression "<module-artifact>" (Artifact.exportSource artifact))
  let isolated = Environment Map.empty Set.empty issued supply [Context.noRefinements] owned
  decoded <- Expression.expressionAlternativesIn PreserveResiduals Fresh.unavailable [] isolated expression
  -- Decode first with effects disabled so every original referenced tag is
  -- registered before allocating replacements. Never rename ambient/importer data.
  instantiated <- if generative then do
    tags <- maybe (Runtime.failure node "Generative import requires ownership metadata; recompile the module") pure
      (Artifact.ownedTagIds artifact)
    mapM_ (Runtime.restoreTag node . UUID.toString) tags
    replacements <- Map.fromList <$> traverse (\(old,index) -> do
      replacement <- Runtime.freshImportedValue source [index] node
      case replacement of
        Tag fresh -> pure (Core.TagId old,fresh)
        _ -> Runtime.constraintFailure "Nominal allocation did not produce a tag") (zip tags [0..])
    let rename (Ready value) = Ready (Nominal.renameValue replacements value)
        rename (Constrained value constraints) = Constrained (Nominal.renameValue replacements value)
          (Nominal.renameRefinements replacements constraints)
        rename pending@(Pending _ _) = pending -- rejected by unpack, never executed
    pure (map rename decoded)
    else pure decoded
  branches <- concat <$> sequence [Context.attachContext context branch | context <- ambient, branch <- instantiated]
  if null branches then Runtime.failure node "Module artifact has no satisfying export assignment" else pure ()
  -- A joint tuple alternative is one choice shared by all its exports. Even
  -- wholly concrete alternatives need a hidden discriminator; distributing them
  -- into bindings without it would manufacture a Cartesian product on later use.
  correlated <- if length branches < 2 then pure branches else do
    ids <- Runtime.allocateVariables 1
    case ids of
      [choice] -> concat <$> sequence
        [Context.attachContext (Refinements (Map.singleton choice (Integer index)) [] [] []) branch
        | (index,branch) <- zip [0..] branches]
      _ -> Runtime.constraintFailure "Module choice allocation failed"
  rows <- traverse unpack correlated
  let entries = zip keys (List.transpose
        [map (rebuild constraints) values | (constraints,values) <- rows])
      contexts = List.nub [case branch of
        Constrained _ constraints -> constraints
        _ -> Context.noRefinements | branch <- correlated]
  -- Required exports remain required under importer refinement. Explicitly empty
  -- exports are already checked by the exporter and retain their acknowledgement.
  mapM_ (\(key,values) -> if all emptyValue values then pure ()
      else Runtime.rememberCheckpoint (BindingCheckpoint (Syntax.Located (Syntax.location node) (Syntax.Tuple [])) key)) entries
  pure (Environment (Map.union (Map.fromList entries) bindings) (Set.union declared allNames) issued supply contexts owned)
  where
    unpack branch = case branch of
      Ready (Tuple values) -> check Nothing values
      Constrained (Tuple values) constraints -> check (Just constraints) values
      Pending _ _ -> Runtime.failure node "Module artifact contains unproved export work"
      _ -> Runtime.failure node "Module artifact must reconstruct a tuple of exports"
    check constraints values
      | length values == length (Artifact.exportNames artifact) = do
          mapM_ checkValue values
          pure (constraints,values)
      | otherwise = Runtime.failure node "Module artifact export arity mismatch"
    rebuild Nothing = Ready
    rebuild (Just constraints) = (`Constrained` constraints)
    checkValue (RelationValue relation) | Guard.existence relation == Nothing =
      Runtime.failure node "Module export has unproved relation nonemptiness"
    checkValue _ = pure ()
    emptyValue (Ready (RelationValue (TableRelation (Table False rows)))) = Map.null rows
    emptyValue (Constrained (RelationValue (TableRelation (Table False rows))) _) = Map.null rows
    emptyValue _ = False

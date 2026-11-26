{-# LANGUAGE GADTs #-}
module Main (main) where

import qualified Data.Set as Set
import qualified Exfol.Core as Core
import qualified System.Exit as Exit

check :: String -> Bool -> IO ()
check label passed =
  if passed then putStrLn ("PASS: " ++ label)
  else putStrLn ("FAIL: " ++ label) >> Exit.exitFailure

main :: IO ()
main = do
  check "identity binds the same variable on both sides" $
    case Core.associations Core.identity of
      [Core.Association bound (Core.Variable x) (Core.Variable y) (Core.AllOf [])] ->
        x == y && bound == Set.singleton x
      _ -> False
  let variable = Core.VariableId 0
      space = Core.SolutionSpace (Set.singleton variable) Core.inconsistent
      semantic = Core.SemanticContext space
      plain = Core.ConstraintContext semantic (Core.Provenance [])
      explained = Core.ConstraintContext semantic
        (Core.Provenance [Core.Conflict "contradiction" [] Nothing])
      bottom context = Core.isExplicitlyInconsistent
        (Core.refinements (Core.solutionSpace (Core.semanticContext context)))
  check "provenance cannot revive an explicitly empty solution space" $
    bottom plain && bottom explained
  check "equality to an empty relation is not explicit bottom" $
    not (Core.isExplicitlyInconsistent
      (Core.Equal (Core.Variable variable) (Core.RelationValue Core.emptyRelation)))
  let successfulEmpty = Core.Matches [Core.RelationValue Core.emptyRelation]
        (Core.SolutionSpace Set.empty Core.unconstrained)
  check "a returned empty relation is representable as success" $
    case successfulEmpty of
      Core.Matches [Core.RelationValue relation] _ -> null (Core.associations relation)
      _ -> False

-- | Simultaneous injective renaming of selected nominal identities. Local
-- variable binders and session IDs are untouched. No lookup or reduction runs;
-- the traversal descends finite stored values, including nested rule atoms.
module Exfol.Evaluator.Nominal (renameValue, renameRefinements) where

import Exfol.Evaluator.Types
import qualified Exfol.Core as Core
import qualified Exfol.Evaluator.Value as Values
import qualified Exfol.Evaluator.Guard as Guards
import qualified Exfol.Evaluator.Table as Table
import qualified Exfol.Pattern as Pattern
import qualified Data.Map.Strict as Map

renameValue :: Map.Map Core.TagId Core.TagId -> Value -> Value
renameValue replacements = value
  where
    value (Tag tag) = Tag (Map.findWithDefault tag tag replacements)
    value (Tuple items) = Tuple (map value items)
    value (RelationValue r) = RelationValue (relation r)
    value other = other
    term = Values.normalizeTerm . Pattern.mapAtoms value
    relation (TableRelation (Table diagonal rows)) = TableRelation (Table.canonical diagonal
      (Map.fromListWith (++) [(value key,map value outputs) | (key,outputs) <- Map.toList rows]))
    relation (Rules rows) = Values.fromRules [Pattern.rule (term a) (term b) | row <- rows,let (a,b) = Pattern.sides row]
    relation (Guarded rows) = Guards.construct
      [GuardedRule (term a) (term b) [(relation target,term argument) | (target,argument) <- guards]
      | GuardedRule a b guards <- rows]
    relation other = other

renameRefinements :: Map.Map Core.TagId Core.TagId -> Refinements -> Refinements
renameRefinements replacements (Refinements bindings exclusions kinds properties) =
  Refinements (Map.map rename bindings) (Values.unique [(rename a,rename b) | (a,b) <- exclusions])
    (Values.unique [(rename subject,allowed) | (subject,allowed) <- kinds])
    (Values.unique [(rename subject,property) | (subject,property) <- properties])
  where rename = renameValue replacements

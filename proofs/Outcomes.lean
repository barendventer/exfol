import Std

/-!
A deliberately small, denotational model of the island example, not an Exfol
interpreter. The permitted rules are: finite table unfolding; successful
application requires a matching row; grounded `not` complements definedness;
cloud construction unions branch returns; `collect` existentially projects ALL
joint body assignments; extensionality of cloud contents; congruence of the RHS
of ONE association. These are the rules used below, not an Exfol proof search.

An arbitrary opaque value category prevents an accidental three-value universe.
Lists supply finite presentations; only membership is observed (duplicates and
order have no meaning). The theorem quantifies over every such presentation.
Unknown inputs/computations are outside the grounded model and remain suspended.
Non-cloud guard errors in the implementation are not modeled as logical failure.
-/
namespace Outcomes

inductive Value (Opaque : Type) where
  | wolf | goat | cabbage | opaque (value : Opaque)
  deriving DecidableEq

open Value
abbrev Cloud (Opaque : Type) := List (Value Opaque)
abbrev Contents (Opaque : Type) := Value Opaque → Prop

def permitted (x : Value Opaque) : Prop :=
  x = wolf ∨ x = goat ∨ x = cabbage

def domainGuard (island : Cloud Opaque) : Prop :=
  ∀ x, x ∈ island → permitted x

-- Two-row application graph: the prey is the input, predator the output.
def eatenBy (prey predator : Value Opaque) : Prop :=
  (prey = goat ∧ predator = wolf) ∨
  (prey = cabbage ∧ predator = goat)

-- Original cloud constructor: three independently guarded branch expressions.
def originalBody (island : Cloud Opaque) : Contents Opaque := fun x =>
  (x = goat ∧ goat ∈ island ∧ wolf ∉ island) ∨
  (x = cabbage ∧ cabbage ∈ island ∧ goat ∉ island) ∨
  (x = wolf ∧ wolf ∈ island)

-- Comprehension: x is a body-local witness; head x projects that same witness.
-- The inner application distributes over candidate predators from the island.
def collectedBody (island : Cloud Opaque) : Contents Opaque := fun result =>
  ∃ candidate, candidate ∈ island ∧
    (¬ ∃ predator, predator ∈ island ∧ eatenBy candidate predator) ∧
    result = candidate

-- Finite normal form, obtained by expanding only the guarded candidate domain.
def normalBody (island : Cloud Opaque) : Contents Opaque := fun x =>
  (x = wolf ∧ wolf ∈ island) ∨
  (x = goat ∧ goat ∈ island ∧ wolf ∉ island) ∨
  (x = cabbage ∧ cabbage ∈ island ∧ goat ∉ island)

-- Unfolding the two-row table proves exhaustive definedness, including absence.
theorem goat_predator (island : Cloud Opaque) :
    (∃ predator, predator ∈ island ∧ eatenBy goat predator) ↔ wolf ∈ island := by
  constructor
  · rintro ⟨p, hp, h⟩
    rcases h with ⟨_, rfl⟩ | ⟨h, _⟩
    · exact hp
    · cases h
  · intro h
    exact ⟨wolf, h, Or.inl ⟨rfl, rfl⟩⟩

theorem cabbage_predator (island : Cloud Opaque) :
    (∃ predator, predator ∈ island ∧ eatenBy cabbage predator) ↔ goat ∈ island := by
  constructor
  · rintro ⟨p, hp, h⟩
    rcases h with ⟨h, _⟩ | ⟨_, rfl⟩
    · cases h
    · exact hp
  · intro h
    exact ⟨goat, h, Or.inr ⟨rfl, rfl⟩⟩

theorem wolf_no_predator (island : Cloud Opaque) :
    ¬ ∃ predator, predator ∈ island ∧ eatenBy wolf predator := by
  rintro ⟨p, _, h⟩
  rcases h with ⟨h, _⟩ | ⟨h, _⟩ <;> cases h

-- This is a universal symbolic derivation, not eight pointwise experiments.
theorem collect_normalizes (island : Cloud Opaque) (guard : domainGuard island)
    (x : Value Opaque) : collectedBody island x ↔ normalBody island x := by
  constructor
  · rintro ⟨candidate, member, absent, rfl⟩
    rcases guard candidate member with rfl | rfl | rfl
    · exact Or.inl ⟨rfl, member⟩
    · exact Or.inr (Or.inl ⟨rfl, member, fun h => absent ((goat_predator island).mpr h)⟩)
    · exact Or.inr (Or.inr ⟨rfl, member, fun h => absent ((cabbage_predator island).mpr h)⟩)
  · intro h
    rcases h with ⟨rfl, member⟩ | ⟨rfl, member, absent⟩ | ⟨rfl, member, absent⟩
    · exact ⟨wolf, member, wolf_no_predator island, rfl⟩
    · exact ⟨goat, member, fun h => absent ((goat_predator island).mp h), rfl⟩
    · exact ⟨cabbage, member, fun h => absent ((cabbage_predator island).mp h), rfl⟩

theorem original_normalizes (island : Cloud Opaque) (x : Value Opaque) :
    originalBody island x ↔ normalBody island x := by
  constructor
  · intro h
    rcases h with h | h | h
    · exact Or.inr (Or.inl h)
    · exact Or.inr (Or.inr h)
    · exact Or.inl h
  · intro h
    rcases h with h | h | h
    · exact Or.inr (Or.inr h)
    · exact Or.inl h
    · exact Or.inr (Or.inl h)

-- Extensionality is permitted for CLOUD CONTENTS, not arbitrary callable data.
theorem guarded_cloud_equality (island : Cloud Opaque) (guard : domainGuard island) :
    originalBody island = collectedBody island := by
  funext x
  apply propext
  exact (original_normalizes island x).trans (collect_normalizes island guard x).symm

-- Retain one guarded association, including its input guard. This model does
-- not flatten it to a cloud of application-graph rows.
structure GuardedAssociation (Opaque : Type) where
  guard : Cloud Opaque → Prop
  rhs : (island : Cloud Opaque) → guard island → Contents Opaque

def originalAssociation : GuardedAssociation Opaque :=
  ⟨domainGuard, fun island _ => originalBody island⟩
def simpleAssociation : GuardedAssociation Opaque :=
  ⟨domainGuard, fun island _ => collectedBody island⟩
def normalAssociation : GuardedAssociation Opaque :=
  ⟨domainGuard, fun island _ => normalBody island⟩

theorem same_guarded_association :
    @originalAssociation Opaque = simpleAssociation := by
  unfold originalAssociation simpleAssociation
  congr 1
  funext island guard
  exact guarded_cloud_equality island guard

-- Set presentation invariance, without quotienting source syntax or rule bodies.
theorem original_presentation_invariant (a b : Cloud Opaque)
    (same : ∀ x, x ∈ a ↔ x ∈ b) : originalBody a = originalBody b := by
  funext x
  apply propext
  simp only [originalBody, same]

-- A minimal observable distinction: precipitation selects cloud members only.
-- This is a fragment of values, not a purported complete universe of Exfol data.
inductive Container (α : Type) where
  | bareAssociation (row : α)
  | cloud (rows : List α)

def precipitates (v : Container α) (row : α) : Prop :=
  match v with
  | .bareAssociation _ => False
  | .cloud rows => row ∈ rows

theorem wrapping_is_observable (row : α) :
    precipitates (.cloud [row]) row ∧
    ¬ precipitates (.bareAssociation row) row := by
  constructor
  · exact List.mem_cons_self
  · intro h
    exact h

-- Literal SOURCE trees are separate from the proved denotation-level rewrite.
inductive BodySyntax where | threeBranches | comprehension | expandedNormal
  deriving DecidableEq
example : BodySyntax.threeBranches ≠ BodySyntax.comprehension := by
  intro h
  cases h

end Outcomes

# Dependency-scoped refinement

## Accepted semantics

An inconsistent variable contributes no outputs where it is used. Inconsistency
eliminates dependent contributions, not every value in the containing module.
Sharing a module is not itself a dependency. This is distinct from returning the
successful empty relation value `{}`.

For `{ x => y; z => w }`, an impossible `w` eliminates the second association;
the first survives unless it actually depends on the same contradiction.
Partial indexed relations retain independent fields. Complete products require
all their fields to succeed and therefore disappear if a required field cannot.

Aliases, captures, transitive dependencies and joint constraints must retain
their correlations. This correction must not approximate a joint solution space
as independent domains or replace it with one satisfying assignment.

Alternative support matters: if a declaration can succeed through either `x` or
an independent `y`, making `x` impossible must not erase the `y` alternative.
This differs from a joint match requiring both `x` and `y` to exist. Likewise,
building a partial relation after a successful refinement must not turn that
refinement into an existence requirement for its independent rows. Facts used
while deriving a result are not automatically dependencies of every contribution.

Module sealing exports the surviving relation and its correlated constraints.
An eliminated export is absent: it is not a fresh unknown or an empty relation
value. Parameter specialization can remove dependent exports while preserving
independent ones. Whole-context freshening and isolation between import instances
still apply. This supports subtracting sum branches by making their payload
domains empty, without introducing a separate `Void` value.

Explicit checks can report or reject a failed requirement. Such diagnostics are
separate from the semantics of unrelated definitions and cannot justify erasing
them.

## Implementation and remaining boundary

The Next evaluator retains declaration requirements separately from the local
`Required` worlds used inside guards and calls. Each declaration requirement has
direct logical dependencies and a finite set of joint alternatives. Overlapping
requirements are not merged into an unconditional connected component: doing so
would make independent alternatives depend on each other's existence.

Demanding a value follows the relevant requirements separately for each
alternative. A failed requirement removes that contribution. Saved clouds and
rows are specialized at their contribution boundaries; captured values are
specialized before closure environments are reduced for reconstruction. Thus a
later contradiction can prune earlier saved data without replaying its source.
Observation joins surviving contexts without replacing them with a witness.

Declaration order does not make a previously narrowed partial relation's
independent rows depend on the narrowed variable. Conditions which actually
justify a ground output's existence remain attached to it.

Closed surviving module exports are pruned before sealing. Whole-context sealing
and freshening of surviving logical exports remain a separate unsupported module
parity gate. Query-local variable introductions also remain planned. The original
prototype's global-context behavior is not the target for Next parity.

### Termination

Following a requirement consumes that record from the pending finite collection
on that branch. Context admission uses the existing finite structural unifier and
occurs check. Saved-value specialization traverses finite values and captured
environments; it neither re-executes declarations nor schedules a fixed-point
iteration. Branch counts can grow, but the added traversal terminates. Existing
bootstrap budget and continuation limitations still apply.

## Required acceptance coverage

- Contradictory refinements of `x` eliminate uses of `x` and its aliases, while
  an independent `seven = 7` remains available.
- With that contradiction, `(x, seven)` retains only its index-1 association,
  `[x, seven]` has no outputs, and `{ 0 => x; 1 => seven }` retains `{ 1 => 7 }.
- An independent guarded identity survives; contributions that actually depend
  on `x` disappear. Nested captures and transitive dependencies behave likewise.
- Joint alternatives retain correlations. No crossed witnesses are invented,
  and an unrelated variable is not erased by another variable's contradiction.
- A disjunctive declaration retains a surviving independent alternative after
  another alternative's variable becomes impossible. A genuinely joint match
  still propagates elimination through its required variables.
- Parameterized module specialization prunes dependent exports only. Importers
  see surviving exports and absence of eliminated ones; separate imports remain
  isolated. Include a sum-family example with an empty payload domain.
- Surviving constrained values and stopped work retain reusable source, shared
  scope, restrictions and nominal identities. The second round trip is canonical,
  and final checks do not replay resolved effects.
- Cover the shared API, process-boundary CLI, and actual WebAssembly evaluator.
  Missing required behavior is an acceptance gap, not an expected refusal.

Audit propagation and every context consumer before implementing the correction.
Dependency accounting must include aliases, captured variables, constraints and
existence requirements. Supply a finite termination argument; do not introduce
whole-program analysis or an unbounded fixed-point search. Keep proven absence,
unresolved work and checking failures distinct.

## Regression coverage

`test/NextConstraints.hs` covers independent constants, aliases, partial and
complete products, saved construction before and after narrowing, disjunctive
support, true joint requirements, captures, source reconstruction and closed
module exports. The CLI fixture is `test/next-constraints/dependency-scope.exfol`.
`test/NextResiduals.hs` requires an independent guarded identity to survive an
unrelated contradiction. `test/NextNominalIO.hs` checks independent allocation
after contradiction; browser tests exercise the shared WebAssembly evaluator.

These tests do not complete the logical module import/freshening acceptance
requirements above. General logical export refusal is still an acceptance gap.

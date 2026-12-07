# Structural stopped work and module resumption

## Ownership

Baseline is committed `0e02b7e`. Runtime owns `src/Exfol/Next/`; coordinator owns
tests, fixtures, examples, documentation and frontend protocol presentation.
Independent conformance review is read-only. No commit or publication is assigned.
Runtime/tooling changes use the shared Haskell semantics, not browser substitutes.
The active qualified-pending-capture correction is owned by `qualified_runtime`
for `src/Exfol/Next/Evaluation.hs` and native build execution. The coordinator
owns its regression in `test/NextModules.hs` and documentation. Acceptance requires
reusable source, canonical second reconstruction, both incompatible refinement
worlds after resumption, and the bounded module/residual/nominal/constraint suites.
The coordinator supplies independent conformance review of that worker's change
and retains tests, fixtures, documentation and frontend ownership.
`test_resource_limits` supplied the tooling changes; the coordinator independently
reviewed and ran their containment smoke checks. Earlier semantic expansion is
subject to bounded regression validation.

## Resource regression and containment

The kernel killed native `next-constraint` with 26,425,600 KiB anonymous resident
memory. The fifth module test run never completed the constraint suite. Its last
reported successful constraint example was the captured-variable occurs check;
the following unused-capture example was reproduced under containment, exhausting
a 128 MiB GHC heap in approximately 1.4 seconds. The corrected case passes in
0.001 seconds under the same cap. Semantic substitution no longer recursively
rewrites immutable completion snapshots; demand resolves only the selected cached
values in the current scope. This prevents a closure substituted for a cached
variable from repeatedly acquiring and traversing its own operational cache.
Whole-context freshening still remaps snapshots and their IDs together.

The coordinator independently reviewed this boundary: completion snapshots remain
operational metadata, all three cache demand paths resolve selected values, and
the change does not turn stopped work or resource failure into success or absence.
Cache pruning was excluded because nested capture liveness needs separate proof.
The launcher runs suites serially with hard memory/time limits. Its smoke checks
verify the actual cgroup settings and timeout cleanup. A reduction budget is not
a heap bound; graceful budget checkpoints remain separate work. Allocation and
reconstruction acceptance results are listed below; full parity is still separate.

## Required behavior

- Save construction around pending association keys/results, cloud members,
  partial indexed relations, complete products, guard conditions and complement.
  Unknown existence is neither success nor failure.
- `{7; f(1)}` is one cloud with unfinished membership. It is not the successful
  value `{7}`. Precipitating it can expose known `7` alongside pending `f(1)`.
- Retain every successful, constrained and stopped alternative. Several pending
  alternatives may share variables and restrictions; reconstruct them together
  in one scope, not independently freshened scopes.
- Demand of an association at an incompatible known key can eliminate that
  contribution without demanding its pending output. An unresolved guard cannot
  justify a fallback which requires failure.
- Later refinements can resume affected saved work, yielding success, absence or
  smaller stopped work. Do not replay cached allocations or external effects.
  Reconstruction and its second round trip preserve meaning and canonical form.
- A module may export stopped work and its shared variables. An importer can
  refine those variables and resume the saved computation. Sealing closes the
  module context, and importing freshens the whole variable/work context together.
  Separate imports must not share logical variables; ordinary nominal tags retain
  identity. Eliminated exports remain absent and independent exports survive.

The last requirement depends on stored stopped bindings and whole-context logical
module sealing/freshening. Keep the distinction between structural inspection
progress and completion of importer-driven resumption explicit.

## Module acceptance and storage boundary

The required example is a module exporting `target=free`, `result=target(1)` and
an independent `seven=7`. An importer which restricts its instance of `target` to
`{1=>9}` must observe `result` as `9`; restricting it to `{}` removes `result`
without removing `seven`. Two imports must be independently refinable while
ordinary imports retain the identity of established nominal tags.

The current value-only export store cannot represent this requirement. A pending
export needs a finite internal outcome/work record, its dependency support and a
closed shared logical context. Import must copy that context once for the whole
store, using the same freshening map for exported values, saved work, captures and
restrictions. Export lookup then specializes cached work in the importing
instance. It must not turn pending work into a successful language value, freshen
each export independently, or rerun completed allocations. Unknown export
existence stays pending; proved absence removes only the affected contribution.

## Verification

Require Hspec API and CLI regressions, canonical reconstruction checks, actual
WebAssembly protocol tests, injected allocation-count checks and independent
review. Required gaps are not tests expecting refusal. Extend the finite saved
work representation with a termination argument; do not use an unbounded retry
loop or re-evaluate original source to simulate resumption.

Module acceptance is exercised through the shared probe, an actual process
fixture (`test/next-modules/stopped-export.exfol`) and the WebAssembly suite.
Additional cases cover exported closure captures, independently absent/pending
imports and established nominal identity without repeating allocation. These are
required feature tests; failures while the module store is being implemented do
not count as completed support.

A resumed allocating binding must retain execution identity through direct reads,
captured closures and saved aliases, regardless of dependency evaluation order.
Private declaration-occurrence IDs and completion caches must freshen together
at imports; diagnostic spans and structural expression equality are not execution
identities. Cache results must retain complete alternative sets and their branch
contexts. Reconstruction of an unfinished module must preserve the same sharing
through ordinary local bindings, rather than inline a future allocation twice.
Injected allocator tests cover live execution and reconstructed module source.

Bounded native validation passes all 799 Next cases, 582 prelude reference cases,
89 original reconstruction cases and 91 doctests. The nominal suite has 58 cases,
the module suite 44, the residual suite 41 and the constraint suite 61. No GHC
warnings were reported. The rebuilt actual WebAssembly engine passes all 410
browser tests under the same process resource wrapper. No publication is assigned.

The passing tests cover probe isolation, distinct source occurrences, earlier
captures across repeated export keys, tuple/cloud/association construction,
unrestricted ignored arguments, incompatible refinement worlds and unrelated
caller assignments. Regressions also cover newly completed allocation leaves in
mixed stopped work, private generated-reference hygiene, independent imports and
actual calls, failed guards, and the ordinary module-reader closure used by source
reconstruction. Repeated-key captures preserve both allocation count and canonical
second reconstruction.

The fix uses per-probe operational memo records without exposing them as language
values or unconditionally reusing a result from another logical world. Applicability
includes original dependency support and semantic saved-work structure; cached
outputs exclude unrelated caller facts before the current context is reattached.
Independent conformance review passes the final allocation/reconstruction boundary.
Private lazy allocation occurrences separate nominal identity from world-specific
result completion. Source sharing retains their enclosing guard; hoisting a naked
`new` would allocate too early. Memo projection retains unconditional ground
refinements and removes unrelated caller facts from saved contexts.
These are required acceptance cases, not expected failures. Containment smoke
checks pass, including descendant cleanup after timeout.

## Qualified pending captures

A stopped module can capture qualified references to another stopped module:

```exfol
Template=module Pending{target=free;result=target(1);};
M=module Cases{
  gate=free;
  choices=...{
    Template.result:(gate(0):({{1=>9}=>{}})(Template.target));
    Template.result:(gate(0):({{1=>16}=>{}})(Template.target))
  };
};
```

Inspecting `M` produces reusable source. Its second reconstruction is canonical,
and refining the reconstructed gate preserves both the `9` and `16` worlds.
Projection consumes a finite qualified path and descends strict saved-work
children. Known module members preserve their own occurrence identities and
scoped contexts; unknown structures remain ordinary saved applications.

Reader-thunk registration is independent of traversal order. Generated rule,
`Core.Share` and saved `Shared` binders exclude existing helper names; helpers
discovered later exclude already selected locals. This prevents source sharing
from introducing capture. Nominal regressions verify zero allocation during both
reconstructions and one shared allocation after refinement, including through
complete-product readers. Independent conformance review covers these paths.

## Remaining observations

A guard with a known successful alternative and an unfinished alternative can
still stop instead of proving existence. For example, after refining `target` to
`{1=>9}`, a guard using `...{target(1);other(1)}` may await `other`. The ambient
checkpoint regression closes `other` explicitly and verifies both caller worlds;
it does not establish this stronger existential coverage. This is a solver
acceptance gap, not evidence of absence or permission to discard pending results.

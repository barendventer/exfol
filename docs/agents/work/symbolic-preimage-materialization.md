# Finite symbolic preimages and prelude materialization

Status: complete for this finite structural fragment. The broader next-version
parity sprint remains open; no commit or publication is assigned.

## Assignment

- Runtime role: `guard_runtime`, following `docs/agents/roles/runtime.md`.
- Writable path: `src/Exfol/Next/Evaluation.hs` only, one writer. Preserve all
  existing dirty scope, guard, reconstruction and policy work. A snapshot before
  this increment is `/tmp/exfol-before-symbolic-preimages.hs` for independent review.
- Coordinator owns tests, fixtures, documentation, browser tests and every build.
- Independent conformance: `guard_review`, read-only actual-diff review.
- No application algorithms, library-name dispatch, new primitives, syntax,
  staging, commits or publishing. No unbounded execution or speculative allocation.

## Capability and acceptance

The actual imported Exfol `then` definition composes `?x => (x,x)` with
`{(3,3)=>9}` correctly by lookup, but construction retains an application-bearing
rule rather than the finite `{3=>9}` table. Derive finite preimages from ordinary
supported structural relations so this materializes, without recognizing builder
names. Preserve closure, logical correlations and literal representation equality.

Require positive and negative regressions: repeated fields, crossed fields,
multivalued finite selectors, relation-valued structure, captures, source round
trips, imports and an ordinary converse where applicable. A projection such as
`(?x,?y)=>x` has an infinite preimage and must not become a finite witness table.
An unbounded remainder or unsupported inverse must not be silently dropped.
Allocation-bearing functions must not run speculatively. Invalid operands remain
distinct from unknowns and returned empty clouds.

Runtime supplies its termination argument and support boundary. All evaluator
runs use the pinned Nix environment and `scripts/test-bounded`; coordinator runs
focused native tests, full Next/prelude/reference checks and actual WebAssembly
checks as appropriate. Required cases remain active failures until implemented.

## Coordinator regression inventory

Six process fixtures exercise the actual imported and direct prelude definitions:
repeated tuple fields, incompatible repeated fields, several candidate keys, a
captured constant, relation-valued candidates, and cloud duplicate collapse. Each
checks materialized output and reconstruction. Separate API regressions preserve
unbounded projection, constant and mixed finite/infinite preimages through lookup
and canonical reconstruction. Allocation regressions cover direct and captured
allocators during composition-domain discovery. Browser checks cover repeated and
incompatible fields and preservation of an unbounded constant preimage.

## Implementation and review

The optional inverse proof builds first-order structural templates and matches every
finite downstream key. Bidirectional set inclusion preserves duplicate collapse.
It returns a finite overapproximation of candidate inputs; ordinary application of
the original rule filters candidates afterward. If a surviving input still has an
unbound formal, or any branch/comparison is unsupported, the whole bound is
unknown. It never returns only the convenient solved part of that bound.

Proof-local substitution identifiers stay in empty private environments and only
closed inputs may escape. The proof never evaluates expressions. Stable-expression
checks exclude unresolved allocation/context before template discovery. Finite
syntax descent and finite set correspondence search terminate; shared evaluator
ticks also bound combinatorial search, without reporting budget exhaustion as
absence.

Independent actual-diff review by `guard_review` passed after two corrections:
nested guards are rejected because a failed cloud member changes output shape;
only whole-output filters may be ignored for a candidate overapproximation.
Output binders are rejected rather than confused with input formals or their
shadowed names. Regressions preserve the nested-guard/sparse-tuple cases by lookup
and reconstruction. Nested binders, computed upstream outputs, arbitrary
precipitation and uncertain higher-order comparisons remain symbolic gaps.

Focused pinned-Nix checks passed: 599 prelude examples and 69 nominal/I/O examples.
The full Next run passed 851 examples. The original reconstruction suite passed
89 examples, and all 93 doctests passed. The actual WebAssembly build passed all
419 browser tests, including three new structural-preimage checks. All native
evaluator executions used `scripts/test-bounded` in
the pinned Nix environment. No GHC warnings were emitted; Nix reported its existing
`nixfmt-rfc-style` alias deprecation.

Commands actually run (serially):

- `./scripts/dev shell --command cabal test next-prelude-tests next-nominal-io-tests -j1 --keep-going --offline --test-show-details=direct --test-wrapper=/home/kaidelong/source/repos/exfol/scripts/test-bounded`
- `./scripts/dev next-test --keep-going`
- `./scripts/dev shell --command cabal test round-trip-tests documentation -j1 --keep-going --offline --test-show-details=direct --test-wrapper=/home/kaidelong/source/repos/exfol/scripts/test-bounded`
- `./scripts/dev shell --command ./scripts/dev playground-build`
- `git diff --check`

The browser build regenerated its engine snapshot through the build script. No
copied evaluator source was edited independently. Full parity still requires
broader symbolic/inverse solving, canonical higher-order comparisons, generative
imports/separate compilation and remaining stopped-work/budget support described
in the roadmap; these fragment tests do not claim those features.

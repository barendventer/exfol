# Query-local variables parity increment

## Ownership and baseline

The runtime owner changed `src/Exfol/Next/Evaluation.hs`. The coordinator owns
tests, fixtures, examples and documentation. Independent conformance review was
read-only and checked the actual diff and adversarial CLI observations. Existing
uncommitted dependency-scoped refinement and design records were preserved.
No commit or publication was assigned.

## Delivered behavior

The shared value and inspection query APIs resolve query-owned `?name`
introductions before hygienic array lowering, allocate once per query and retain
one identity across references, alternatives, guards and escaping captures.
Scope covers the submitted expression, including references preceding the
introduction. Duplicate introductions and visible-name collisions are rejected.
Explicit association/module scopes and quotation stages remain separate.
Annotation arguments are inert; annotation wrappers do not move guard scope.

Source environments remain immutable. Reconstruction uses source bindings as its
extraction scope, rather than assuming query names are already available. Both
successful constrained values and stopped calls emit explicit reusable scope.

Termination follows finite surface traversal and a finite number of allocations,
then the existing lowering/evaluation rules. No source replay, external effects,
fixed-point search or browser-specific solver was added.

## Evidence and remaining boundaries

The native regression suites passed 729 cases; the prelude passed 582 and doctests
passed 91. The actual WebAssembly rebuild passed 391 tests. Native API, process
CLI and browser tests include `cond(false, ?x, ?y)`. Source reconstruction tests
cover sharing, independent variables, returned captures and canonical stopped
expressions. Independent scope review passed after fixing annotation-transparent
whole-association guard classification. No GHC warnings were emitted.

The partial-evaluation catalog now includes direct query introductions. The
playground was rebuilt locally. General quotation evaluation, surviving logical
module export sealing/freshening, mixed/stopped structural continuations and
budget checkpoints remain separate parity gaps.

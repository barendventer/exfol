# Unknown-callable narrowing and guard ownership

## Requirement and owners

For `f=free;foo=f 5;`, f retains a callable obligation even while lookup is
stopped. Its result foo may still be an atom. Incompatible refinements refute
only dependent contributions; independent bindings/branches survive. Stopped work
remains refinable and reusable, never an unadorned compiler-error substitute.

Coordinator owns tests, documentation, builds and integration. The guard-ownership source audit was authored by ownership_design and independently
reviewed by ownership_conformance. Runtime activation is not authorized from joined
contexts alone; its producer/consumer contract remains the next design gate. Reviewed completed slices may be committed and
pushed; incomplete milestones must remain clearly identified. One source writer;
source stays frozen throughout each root validation run.

## Current representation

ContextualValue retains value-local joint conditions. CallInspection transports
separately owned required-matching/callable-safety worlds; empty required worlds
can mean refuted logical obligations, not only impossible operand kinds.
MatchAttempt retains successful and refuted equations without treating closed,
structurally inapplicable cloud correspondences as global contradictions.

Guards localize their child requirements. Neutral wrappers must preserve that
ownership. Independently required matching may constrain shared parameters even
when the same equation was already assumed locally. Public boundaries reify
semantic contexts; private intermediate matching state does not become language
syntax. The old source-AST Guard ownership exception has been removed.

## Reviewed allocation sub-slice

Higher-order expressions returning already constructed nonallocating callables no
longer trigger a false allocation refusal merely because their original syntax is
conservative. Analyze actual callable values, including allocations while matching
inputs as well as running outputs. Construct operands once and retain their joint
contexts; do not replay new for each required logical world.

The central inspectApplication entry checks aggregate known arguments before any
branch splitting, including mixed/stopped applications. Unknown callees with
multiple contextual arguments remain one saved aggregate application until refined;
known nonallocating alternatives can contribute preview results. Combine previews
through ordinary alternative composition, retaining their demanded worlds and
unfinished work without constraining the independent pending alternative.

Termination: operands and callable values are finite; analysis follows nonrecursive
captures through existing budgeted analyses. Complete application explores a finite
Cartesian product under the same work budget. Saving the aggregate does not
recursively resume it; unchanged work remains stopped. No new AST ownership
special cases, host application algorithm, resource increases or semantic syntax.

Independent static review approves this bounded slice after input-allocation,
mixed-argument, resumed-callee and preview-metadata corrections. Scope does not
include approval of the full guard/cloud ownership milestone.

## Evidence

Broad frozen run `.agent-logs/guard-call-boundary-mnozretl/output.log`:

- Core/parser: 657/657.
- Callable acceptance: 31/31.
- Constraints: 85/89; cloud-membership intersection recovered.
- Nominal: 83/91, including four new UUID-counter regressions.
- Probe: 81/82; modules: 57/69; residual: 39/49.

No compiler warnings or resource exhaustion. Failing cases outside recovered
membership match the preceding committed incomplete ownership baseline; broader
parity remains unapproved. Final frozen validation after the metadata-preserving alternative-combination
correction: `.agent-logs/guard-call-final-xgm4e_fe/output.log`, callable31/31,
constraints85/89, nominal83/91. The four constraint and eight nominal failure
names match the preceding snapshot; no new warnings or resource exhaustion. New tests
also cover successful cloud correspondences in both orders, let/identity wrappers,
joint reconstruction, crossed-world sentinels and captured output-exclusion aliases.

## Callee applicability acceptance boundary

Independent review rejected the attempted callee-applicability implementation
following bounded validation in
`.agent-logs/callee-applicability-_me48qdu/output.log`. Captured output exclusions
were repaired, but the existing curried-wrapper locality test regressed: applying
`((?v=>?ignored=>v) (99:not(f 5))) 0` incorrectly removed the independent
`f=(5=>7)` alternative. The runtime delta was removed, not committed.

A callee may carry a local condition captured from an earlier argument. Taking a
snapshot before admitting the current argument therefore does not identify which
conditions are independently required. Ownership must survive closure construction,
cloud membership, capture and reconstruction explicitly; do not infer it from the
operand currently carrying the context. Keep the existing opposing locality test.

Three independently reviewed acceptance tests now exercise dormant versus required
callee guards, fixed nonmatching inputs, guarded callable cloud members and an
independent unguarded sibling. The guarded-member test extracts a joint `(x,r)`
before requiring the call, then checks exclusion after reconstruction and stable
second reconstruction. Required unsupported cases remain ordinary failing tests.

Latest unchanged-runtime baseline after splitting masked assertions:
`.agent-logs/ownership-split-baseline-f023eojy/output.log`: callable 31/31;
constraints 90/97. Dormant guards, fixed nonmatching inputs, allowed member outputs,
independent unguarded sibling survival and canonical second reconstruction pass.
Joint reconstructed guard activation is a separately exposed failure, rather than
being masked by the original member-activation failure. No compiler warnings or
resource exhaustion. Independent conformance review approves the test split;
no runtime change is included in this slice.

## Remaining ownership work and broader beta reduction

Seven constraint acceptance failures remain: two disjunctive required-declaration
cases, callee guard activation, selected-member guard activation, reconstructed
member activation, a captured output-exclusion alias case and the CLI
output-exclusion case. Required
worlds disappear through cloud construction/precipitation, and captured negative
conditions need correct activation at required uses. Do not promote all member
guards globally: a guarded cloud element can fail without refuting its siblings.

The independently reviewed [source audit](guard-ownership-audit.md) maps the
current loss points in admission, attachment, capture and cloud construction.
A general finite per-member ownership representation may be needed. It must
separate member admissibility from independently required facts, survive names,
applications and nested clouds, and reify using ordinary scoped source. An
immediate Select(Choice) syntax fusion is not a solution. Audit admission,
freshening, captures, logical traversal, equality and reconstruction together.
Inspection/source round trips and resolved allocation sharing remain invariants.

The broader capture-safe construction beta-reduction acceptance in NextPrelude
remains failing and needs explicit preservation of formal-binder ownership across
reductions. A separate bounded literal-only construction slice can advance without
changing binder ownership or guard activation; see [construction beta](construction-beta.md).
Neither the allocation repair nor scheduler/checkpoint planning completes broader
beta support. Keep the existing nominal/module/residual/probe failures visible and
rerun their slices after each semantic change.

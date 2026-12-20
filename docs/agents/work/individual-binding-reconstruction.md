# Scope-relative individual-binding reconstruction

## Assignment and baseline

Active runtime writer: `branch_runtime`, only `src/Exfol/Next/Evaluation.hs`.
Coordinator owns tests, documentation, builds, integration and commits.
`branch_review` independently reviews source/evidence. One writer per file;
freeze source during checks. Baseline is committed/pushed `877272e`.

Read the extraction-scope contract in `docs/inspection-round-trip.md` and the
immediate reconstruction requirement in `docs/roadmap.md`. No new syntax or
language semantics is proposed. Match/collect/as-pattern work is separate.

## Required observations

- With joint possibilities `(x,y)=(1,10)` or `(2,20)`, reconstructing `x` alone
  must preserve refinement through the existing `y` and its aliases.
- A finite guarded value must retain its gate restriction when reconstructed;
  later gate refutation removes that result but not an independent constant.
- Materializing a singleton does not detach an intentionally module-scoped
  logical variable: a copied result must still respect its later refutation.
- Unrelated ambient refinement worlds must not become dependencies of an
  independent reconstructed constant.
- Ordinary probe scope may reference existing logical bindings. An initializer
  replacement must not refer recursively to its own binding. Association-local
  introductions may disappear when their full meaning and sharing are preserved.
- Closed artifact reconstruction and scope-relative extraction have different
  freshness obligations; preserve the appropriate boundary rather than exclude
  the queried name by syntax or silently request a detached snapshot.

These are ordinary required tests in `test/NextConstraints.hs`, not pending or
expected unsupported errors. Cover semantic refinement/refutation before source
shape, then repeated reconstruction, captures and module import freshness.

## Implemented slice and support boundary

`projectInScope` retains solved support for exact existing logical identities at
ordinary inspection boundaries. The derived registry accepts raw singleton
logical leaves and unique string-key module paths, not pending previews or
conditional aliases. Closed projection is unchanged. Selection actions continue
to use preceding-scope frames, excluding the initializer being replaced.

Observation now uses the existing per-contribution `refineStored` traversal, so
refuting a cloud member does not remove independent siblings. Immutable evaluated
work and completed occurrence-cache values enter their saved contexts before
specialization through `attach`. Complement evaluation derives dependency IDs
from its original operand even when an intermediate condition has no outputs;
these IDs select caller requirements and do not certify positive equations.

The pure `Probe.probeSnapshot` API explicitly requests detached reconstruction of
the current solution space, sharing ordinary evaluation/classification and closed
projection. It is not an inline replacement API. Existing tests which deliberately
restore artifacts into an empty lexical scope now request that snapshot;
ordinary probe tests retain the extraction-scope contract. Ground observations
require original success and reusable source, then observe through shared closed
reconstruction, never by stripping constraints in host code.

All seven individual extraction cases passed the focused run
`.agent-logs/scoped-support-constraints-x_kjmc2h/output.log`. The updated constraint
suite subsequently passed 135/143 with only the eight previously recorded
negative/disjunctive/residual acceptance gaps, in
`.agent-logs/scoped-support-semantic-3tilhgh9/output.log`. Final frozen native validation is
`.agent-logs/scoped-support-native-lr72z_jx/output.log`, with the final module
assertion correction checked in
`.agent-logs/scoped-support-modules-0jarurgq/output.log` and strengthened nominal
checks in `.agent-logs/scoped-support-nominal-iu59on5h/output.log`.

| Suite | Passing / total |
| --- | --- |
| Core | 657 / 657 |
| Callable acceptance | 31 / 31 |
| Constraints | 135 / 143 |
| Modules | 57 / 69 |
| Nominal I/O | 91 / 97 |
| Residuals | 39 / 49 |
| Probe | 81 / 82 |
| Prelude | 639 / 644 |
| Editor actions | 22 / 22 |
| Selection context | 8 / 8 |

Combined: 1760/1802 passing, 42 remaining required failures. No GHC warnings or
resource exhaustion. Failure-name comparison matters: two nominal packet-count
assertions initially obscured two newly passing deferred-allocation checks.
Bounded `.agent-logs/scoped-nominal-identities-t10zr6ei/output.log` confirmed that
three guarded packets consume just one nominal identity. The strengthened tests
check remaining allocator identities and each permitted/refuted guard domain,
not packet counts. Anonymous returned nominals still require extraction-scope
bindings for source reconstruction; this slice does not remove that limitation.
Independent review approved the source/API/test seams and required this direct
allocation evidence before integration.

## Remaining coverage and next work

- Complement refusal currently saves its computed operand. Dependency IDs supplied
  only by the original operand could be lost on later resumption; this is
  unverified, not repaired by the successful-complement change above. Add targeted
  stopped-complement reconstruction/resumption acceptance before extending it.
- Hidden shared captures without public raw logical paths need further scoped
  reconstruction acceptance. Do not claim universal individual extraction from
  the seven public-identity cases.
- Existing selected-callee negative guards and converse output exclusions still
  fail to refine callers; disjunctive narrowing, reusable budget residuals and
  guard-origin comparison residuals remain required gaps.

The baseline eight-suite evidence is
`.agent-logs/whole-rule-final-native-hbx3lorg/output.log`: 1721/1767 checks passed,
46 required failures, no GHC warnings or resource exhaustion. No publication or
installed editor rebuild is part of this slice.

# Unknown-callable narrowing and guard ownership

## Status and owners

The committed leaf-equation repair is implemented. The current positive guard
ownership change is an uncommitted candidate under validation; do not infer
completion of the whole parity milestone. Runtime writer: `branch_runtime`,
only `src/Exfol/Next/Evaluation.hs`. Coordinator owns tests, documentation,
builds and integration. `branch_review` independently reviews the actual delta.
Source is frozen during validation; existing dirty work is preserved.

Strict application, nominal occurrence identity, mandatory termination and hard
resource limits are unchanged. Required missing functionality remains failing
acceptance, never an expected refusal or pending test.

## Current candidate representation

`MatchAttempt` retains its successful scope, independent requirement worlds,
exact positive equations and completion flag. The equation producer accepts only
successful original logical/inert leaf matches through `isolatedLeafMatchWorlds`.
For matching x with y under ambient x=3,y=3, the independent fact is x=y, not
x=3,y=3. Existing negative and compound call worlds remain uncertified.

Two private value envelopes distinguish roles:

- `ProducedEvidence facts value` retains exact facts on the contribution that
  produced them before alternatives are combined. It is not an ambient scope
  snapshot. Pending output work reconstructs the same producer through ordinary
  finite association application, retaining already evaluated leaves.
- `OwnedGuard facts value` records certified positive conditions of an explicitly
  guarded contribution. Consuming a value as a condition can use its own positive
  guard evidence too; passing a guarded argument cannot promote its owner onto
  an enclosing closure. Captures and member alternatives retain their placement.

Admission checks equations with the existing occurs-checked unifier. Pure context
extraction does not manufacture substitutions from equation pairs. Logical ID
collection, freshening, capture traversal, normalization, source reconstruction
and allocation checks traverse the envelopes with their payloads. Matching strips
an operational view while parameter binding and attachment retain the envelope.
Only applicable finite callee matching activates that callee's owner; fixed
mismatches and independent cloud members remain unaffected.

Reconstruction uses existing syntax. Produced equations become ordinary
`(left => body) right`; owned conditions become `body : ((left => {}) right)`.
This regenerates the two roles without private ownership IDs or a prelude.
Shared variables and nominal identities follow the existing whole-context source
and import machinery. Multi-equation rendering preserves canonical ordering.
Public projection specializes facts against the outer solved scope it removes,
without rewriting original internal references or discharging child/capture scope.

Strict fallbacks preserve existing envelopes and reject pending work as before.
Allocation-sensitive alternatives execute a shared action once, then specialize
immutable results. They do not replay nominal allocation to transport evidence.

## Late completion and support

A pending declaration can discover an applicable guarded callee only after another
binding is refined. `refreshNamed` retains exact top-level produced facts when
that declaration completes. Its dependency support includes the original pending
occurrence and fact variables: a new x=3 fact depending on callee h must not become
an independent frozen assignment to x. Evidence-free successful siblings retain
a neutral alternative; empty completion does not invent success. Same-key prior
requirement worlds are conjoined, not replaced. An expanded support key may differ
from the initial declaration key; earlier records remain present.

This path does not certify arbitrary legacy call worlds. It uses only exact
producer equations from the returned contributions. Tests require later callee
refutation to remove the dependent result and variables while preserving an
unrelated binding.

## Termination and reconstruction boundaries

All added equation folds, alternative products and value/work traversals are
finite and use the existing mandatory budget. There is no new scheduler, retry
loop or allowance increase. Matching occurrences and evaluated nominal leaves
retain identity. Work crossing a boundary remains ordinary scoped expressions;
proven-refuted contributions need not retain their owners, while surviving
unresolved dependencies must remain reconstructible.

The rejected aggregate support-localization patch is saved in
`.agent-logs/rejected-support-localization.patch`. Its repeated reification grew
negative-lookup source guards without improving acceptance. It is not part of the
candidate; see the contributor-efficiency record for the maintenance lesson.

## Validated positive-envelope slice

Independent source/evidence review accepted the bounded positive-envelope slice.
`.agent-logs/positive-owner-final-native-8krjazpc/output.log` records the complete
native run after the late-completion support correction:

| Suite | Passed / total |
| --- | --- |
| Core/parser | 657/657 |
| Callable acceptance | 31/31 |
| Constraints | 119/128 |
| Nominal/I/O | 87/95 |
| Modules | 57/69 |
| Residual | 39/49 |
| Probe | 81/82 |
| Prelude | 639/644 |

No GHC warnings or resource exhaustion were reported. Ten of eleven positive
transport cases pass, including late guarded-target completion/refutation,
multiple-equation reconstruction and independent module imports. Whole-rule
stopped-output activation remains failing. Two standalone reconstruction tests
are required gaps; six other constraint failures are inherited. Other suite
failure names are unchanged from the recorded baseline. Browser/editor bundles
were not rebuilt. Subsequent whole-rule changes require new validation.

## Remaining acceptance and next slices

- Preserve whole-association guard origin for parameterized rules. Existing
  `guardedAssociation` rewrites an outer rule guard into an output guard, losing
  the distinction needed for early activation with stopped output. Do not promote
  arbitrary output guards to callee guards or change when formal parameters bind.
- Six inherited constraint gaps remain: two disjunctive declarations, negative
  selected-member activation, reconstructed-member activation, captured output
  exclusions and CLI output exclusion. Negative evidence is not certified by the
  new positive producer.
- Mixed-condition coverage and independently required work inside condition-local
  let/share need their own exact evidence path. Returned-contribution evidence
  alone does not certify every finite condition computation.
- Individual-binding reconstruction must preserve extraction-scope correlation
  and all restrictions or shared identity needed for later refutation. An explicit
  dependency on the old binding is unnecessary when its extension already preserves
  the same shared solution space; eliminated association-local introductions need
  not be retained. Detached projection is not the default inline replacement. See the immediate requirement in `docs/roadmap.md`;
  its acceptance tests are separate from the completed positive-guard cases.
- The original nested-binder beta case still needs formal-owner scope preserved
  across reduction; see `construction-beta.md`. Ordinary name substitution is
  insufficient.

Finish actual native boundary validation and independent review before committing
this candidate. Keep unresolved tests visible and report delivered slices
separately from the remaining parity milestone.

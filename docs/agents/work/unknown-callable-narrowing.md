# Unknown-callable narrowing and guard ownership

## Status and owners

The leaf-equation repair and bounded positive guard-evidence slice are implemented;
the latter was independently reviewed, committed and pushed as `dc49e1f`. Do not
infer completion of the whole parity milestone. The whole-rule correction now
retains guard origin across stopped output and has independent integration approval. Runtime writer: `branch_runtime`,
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

The subsequent [negative selected-member repair](selected-negative-callee-guards.md)
extends these exact requirements with signed raw-leaf disequalities from a
certified unconditional comparison. It does not negate generic necessary facts
or certify ambient resolved restrictions. Negative member activation and its
reconstruction now pass; arbitrary inverse output exclusions remain gaps.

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

## Whole-association guard origin correction

The independently reviewed follow-on retains a checked `RuleGuard` annotation over a `Rule`.
Its positive count identifies the leading lowered output guards that originated
around the whole association; condition syntax and captures remain in the one
existing rule output. Construction validates the direct Rule payload and guard
prefix bounds. Input matching precedes those conditions. Successful exact guard
equations establish applicability even when output work stops; ordinary uncounted
output guards retain their contribution-local meaning.

Reconstruction hoists exactly the counted prefix using the same formal/capture
renaming as the rule body. Finite literal-key normalization retains the origin
marker for closed keys; it does not erase the semantic distinction with ordinary
output guards. Unsupported literal normalization remains incomplete reasoning,
not evidence of extensional inequality.

Condition/output checkpoint frames use ordinary guarded constant-key applications,
not re-execution of the original parameter pattern. One guarded binding occurrence
shares pending output work across alternative proofs; admitted alternatives are
semantic guarded work, not an unserializable Required-only environment. Future
nominal occurrences remain deferred and share their original occurrence identity.
Each counted descent removes one guard; all traversals remain finite and use the
existing reduction allowance. No scheduler or budget increase is introduced.

Final native validation is
`.agent-logs/whole-rule-final-native-hbx3lorg/output.log`:

| Suite | Passed / total |
| --- | --- |
| Core/parser | 657/657 |
| Callable acceptance | 31/31 |
| Constraints | 128/138 |
| Nominal/I/O | 89/97 |
| Modules | 57/69 |
| Residual | 39/49 |
| Probe | 81/82 |
| Prelude | 639/644 |

Across eight suites, 1,721/1,767 checks pass, with no GHC warnings or detected
resource exhaustion. The original whole-rule stopped-output activation gap is
resolved. All other pre-existing failure names are unchanged (the inline-support
test was renamed for the clarified shared-solution-space contract). Two added
required acceptance cases remain failing: budget reconstruction and nontrivial
guard-origin comparison residuals. They are not expected errors or completed work.

Nineteen of twenty-one positive guard-group checks pass: scope, joint source,
explicit stopped-output resumption, closed-key lookup, neutral-guard comparisons
and nested parameter timing. Nominal checks prove no construction-time allocation
and one output allocation across alternative guard proofs. A concrete payload may
remain a successful constrained result when unresolved required-callable support
survives; tests exclude incompatible values and resume compatible refinements.

Broad validation caught and repaired twelve island regressions from evaluating
conditions before nested parameters existed, then one reconstruction regression
from renaming the child body separately from its condition. Runtime and printer
now preserve the same child-callable construction boundary. Guard-origin metadata
alone cannot refute equality: identical canonical trees compare equal, syntactic
successful empty-cloud guards can be removed without execution, and other
marker-bearing differences decline the comparison rather than prove inequality.
The remaining comparison acceptance requires that decline to carry reusable work,
not the current opaque refusal.

Budget-stop probes reach the shared driver's unavailable-source fallback before
ordinary residual reconstruction. The added condition/output frames are
source-reviewed, but this does not establish end-to-end reusable quota support.
No browser/editor rebuild was performed. Independent final review accepted this
bounded source/test/documentation snapshot for integration, not full guard-ownership
completion. The reviewer inspected evidence but did not run independent builds.

## Remaining acceptance and next slices

- Complete end-to-end budget-stop reconstruction of whole-rule applicability.
  Explicit stopped outputs now retain guard origin in the candidate; shared driver
  unsupported source frames still block reusable quota checkpoints. Do not confuse
  in-process resumption with the required source reconstruction.
- Nontrivial guard-origin comparison must reify its unfinished equation rather
  than emit an opaque unsupported-comparison error. Neutral-guard equality and
  preservation against metadata-only false inequality are implemented separately.
- Six inherited constraint gaps remain: two disjunctive declarations, negative
  selected-member activation, reconstructed-member activation, captured output
  exclusions and CLI output exclusion. Broader negative evidence is not certified by the
  positive producer; the bounded direct-comparison negative repair is linked above.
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

Next repair individual-binding reconstruction and the reusable budget/comparison
residual boundaries. Keep unresolved tests visible and report delivered slices
separately from the remaining parity milestone.

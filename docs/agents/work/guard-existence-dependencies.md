# Constraint-operand existence dependencies

Reviewed bounded repair on base `65ff66c`. Runtime owner: `guard_resume_runtime`,
`src/Exfol/Next/Evaluation.hs` only. Coordinator owns tests/docs/builds;
`guard_resume_review` independently reviewed the actual final diff. Current strict
application and callable-cloud semantics remain until the separate any/all redesign.

## Delivered behavior

`gate=free;guarded=7:gate;wrapped=7:{gate};` retains the guarded contribution's
existence dependency on the original gate. Later contradictions remove `guarded`,
not `wrapped` or independent definitions. Existing tests now pass directly and
after joint reconstruction. Added controls cover aliases, captures, cloud members,
association input/output scopes, ordinary extraction, independent module imports,
condition resolution and declaration ordering.

The finite `Existence` requirement extends the existing contribution evidence.
Admission does not choose a payload. Scope transformations retain raw identity;
ordinary source emits a guard, and concrete projection discharges it only in the
same joint world that supplies its supporting context. Caller-inherited necessary
callee obligations can prove that callee exists while its lookup stays stopped.
Answer-local obligations and unrelated variables cannot supply that proof.

All new work is finite traversal/admission through existing bounded APIs; no
new mutable map, syntax, recursive retry, source replay, allocation or budget
increase. Generic checkpoint specialization is unchanged. The attempted
private-refinement fallback was removed because it could not reconstruct its
full meaning in ordinary source.

## Final validation

`.agent-logs/guard-existence-integration-1rrdygbh/output.log`:

| Suite | Passing / total |
| --- | --- |
| Frontend | 657 / 657 |
| Callable acceptance | 32 / 32 |
| Constraints | 192 / 202 |
| Nominal/I/O | 92 / 98 |
| Modules | 57 / 69 |
| Residuals | 45 / 55 |
| Probe | 81 / 82 |
| Prelude | 639 / 644 |
| Code actions | 22 / 22 |
| Selection context | 8 / 8 |

Total: 1825/1869 passing, 44 required acceptance gaps; zero GHC warnings or
resource exhaustion. Failure-name comparison against
`.agent-logs/negative-callee-final-57vtut6e/output.log` confirms the original two
named-gate failures resolved, with no pre-existing failure added. Three new
required tests expose complement absence/reconstruction gaps. Existing twenty
paired input/output value-structure cases still pass. Validation is native;
no editor/Wasm rebuild or publication is claimed for this repair.

## Negative support and source fidelity (earlier baseline)

Active continuation on clean `763ecce`: runtime writer `negative_support_runtime`
owns only `Evaluation.hs`; `negative_support_review` independently reviews.
Coordinator owns tests/docs and bounded validation. Added controls distinguish the
same ID's strict and conditional occurrences, reconstructed strict support,
aliases/escaping closures, empty precipitation versus cloud existence, and nested
caller requirements. Baseline characterization precedes the implementation.

Baseline `.agent-logs/negative-support-baseline-nkog3z0r/output.log` passes
195/207 constraint cases: seven inherited gaps and five negative-support cases.
The new same-ID strict controls (direct and reconstructed) and nested caller-floor
control pass; alias/capture and emptied precipitation expose the same absence
failure. No GHC warnings or resource exhaustion.

Representation under review: record evaluated strict operand availability as a
distinct finite requirement at the application boundary. Conditional `Existence`
continues to reconstruct as a guard; strict prerequisites must reconstruct as
ordinary ignored-argument applications. Do not overload a reflexive equality:
normal equality simplification could erase availability. Do not infer an
independent strict prerequisite from a logical payload under a conditional owner.

Saved negation must distinguish conditional-result support from independently
required strict argument availability. Flat support refutation does not establish
absence of every alternative; one ID can occur in both roles. Caller inconsistency
must not become truth, surviving alternatives must remain, and a successful
complement must not revive the refuted operand.

Required failing cases: complement after a guarded condition is refuted, the same
case with independent/refuted-binding observations, and standalone reconstructed
negation source. These currently return no outputs where the required answer is
`{}`; they are not completed by the positive existence repair. No-revival checks
after the missing answer remain necessary even though the test stops at its first
failed assertion. Do not claim they have already demonstrated later observations.

Preserve the producer/consumer support distinction before extending resumption.
Private empty `Refinement` records are not ordinary source; neither a successful
logical variable nor `{}` encodes missing contribution worlds. Do not subtract
flat IDs, invent a negative value, choose witnesses or use diagnostic-only state
as semantics to make the examples pass.

## Interrupted prototype before resumption

The interrupted prototype used runtime writer `guard_runtime_v2` and reviewer
`guard_review_v2`; those are historical handoffs, not current ownership. Prior review approved only
the supporting cached-producer refactor, not the semantic complement repair.

The supporting refactor retains producer evidence separately from computed
executable snapshots. Reviewed checkpoint corrections cover alternatives, rows,
precipitation, sharing and shared guard fallbacks. Evidence:
`.agent-logs/negative-pair-corrected-1kss3twn/output.log` restores the residual
baseline (45/55); nominal/I/O is 93/100 including one new required complement gap.
No GHC warnings or resource exhaustion in that run.

Later strict-operand prototypes remain unapproved. Explicit role evidence fixes
some target cases but exposes source-wrapper stability, caller-root/correlation,
invoked-body and refutation-dependency gaps. Attaching Work-valued strict evidence
to ordinary constraint worlds was rejected: it changed positive semantics and
initially recursively reapplied directed refinements. Bounded runners caught heap
exhaustion without changing hard limits. Removing the re-entry fixed exhaustion
but left widespread positive regressions. Logs:

- `.agent-logs/negative-normalized-h5umw966/output.log`: constraints 194/210,
  residuals 43/55, nominal/I/O 92/100, callable acceptance 31/32; no warnings or
  resource exhaustion.
- `.agent-logs/negative-body-evidence-g0rqvkuw/output.log`: all four focused suites
  exhausted their bounded heaps before meaningful completion.
- `.agent-logs/negative-admission-smoke-run-33tplyv6/output.log`: the inference
  smoke terminates but incorrectly returns a constrained value instead of `5`.
- `.agent-logs/negative-intrinsic-one77_p7/output.log`: constraints 86/210,
  residuals 17/55, nominal/I/O 79/100, callable acceptance 15/32; no exhaustion.

Current implementation direction: remove strict evidence from semantic Values,
admission and literal equality. Transport typed producer metadata alongside
unchanged Inspection outcomes through executed call bodies. Ordinary consumers
project existing outcomes; complement explicitly consumes role evidence. Retain
scope and disjunctive alternatives without replaying producers. Re-establish
positive behavior before further complement/source validation. Separate-metadata validation now compiles without warnings and passes the guarded
inference smoke: `.agent-logs/negative-metadata-smoke-v9cwnsni/output.log` (1/1).
Focused baseline `.agent-logs/negative-metadata-baseline-xvmcz26b/output.log`
returns to the pre-tag prototype counts: constraints 194/210, residuals 43/55,
nominal/I/O 92/100, callable acceptance 31/32, with no warnings or exhaustion.
This removes the widespread positive contamination but does not resolve the
remaining pre-tag strict/source blockers. Full Work equality in generic metadata
merging is being removed; exact preservation and explicit scoped constructor/call
merges replace it. Invoked-body evidence consumption and source normalization
remain unvalidated. No prototype commit/publication is claimed.

The added invoked-body regression brings constraints to 210 cases. Acceptance
still requires strict/conditional same-ID controls, aliases/captures, cloud versus
precipitation, source stability, root-floor preservation, allocation counts and
no replay. Required gaps stay failing; tests must not accept unsupported output
or update snapshots to hide semantic changes.

## Resumption checkpoint — draft repair, issue #6

Current task and acceptance are tracked in [issue #6](https://github.com/barendventer/exfol/issues/6).
Orchestration and priority order belong to the issue tracker.

The repair keeps an evaluated negative checkpoint when a declaration currently
has no outputs but later refinement can refute its conditional witness. Caching
that observation as permanent emptiness prevented resumption. Cached operands
are refined through their explicit existence owners after independently required
caller operands are checked. Arbitrary equation payloads are not refined into
absence. Complete tuple sharing and invocation metadata retain separate roles.

A local zero-result argument is not, by itself, a contradictory caller world.
Conditional argument support and refuted captured logical identities still
survive; known local failure can be complemented. Readback availability checks
use existing lexical projection to eliminate unused local argument aliases while
retaining public identities, visible captures and directed refinement boundaries.
This does not change relational equality. Completed allocations are not replayed.

Added a regression for complementing explicit zero-result arguments. The existing
negative-source controls now label their failing phase without dumping evaluator
internals. No temporary tracing remains in the evaluator.

Bounded validation: `.agent-logs/guard-resume-integration-hqjgzr_b/output.log`.

| Suite | Passing / total |
| --- | --- |
| next-selection-context-tests | 8 / 8 |
| next-tests | 657 / 657 |
| next-residual-tests | 44 / 55 |
| next-probe-tests | 81 / 82 |
| next-prelude-tests | 639 / 644 |
| next-nominal-io-tests | 94 / 100 |
| next-modules-tests | 57 / 69 |
| next-feedback-tests | 63 / 74 |
| next-constraints-tests | 201 / 213 |
| next-code-actions-tests | 22 / 22 |
| next-callable-acceptance-tests | 31 / 32 |

Total: 1897/1956 passing; 59 required acceptance failures remain. Zero GHC
warnings or detected resource exhaustion; existing heap, aggregate memory and
wall limits are unchanged. Across the four-suite interrupted baseline, nine
previously failing cases now pass and the new local-absence regression passes,
with no new failing test names. The other seven suites' failure names match the
committed CI baseline. This is native validation; no editor/WASM publication is
claimed. The complete patch is a draft and must not merge on this evidence alone.

Remaining guard-specific blockers include negation of a complete tuple with a
refuted conditional field, retention of the public condition after already-ground
extraction, the local pending-context readback, and complex negative-lookup source
stability. Broader correlation/module/checkpoint failures remain explicitly red.
The interrupted producer-metadata refactor has not acquired independent review;
its earlier review approved only the supporting cached-producer changes.

The draft is [PR #7](https://github.com/barendventer/exfol/pull/7), not merged.
Comparison with committed-master CI also identifies inherited prototype
regressions in local pending-context readback, complex negative-lookup stability,
already-ground condition support, and three singleton/shared-correlation cases.
They predate this resumption but still block integration; the new complete-tuple
conditional-field case is a required unimplemented acceptance as well.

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

## Next: negative support and source fidelity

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

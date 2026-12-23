# Selected negative callee guards

Baseline `0575e30`, clean. Runtime writer `branch_runtime` owns only
`src/Exfol/Next/Evaluation.hs`; coordinator owns tests/docs/builds/integration;
`branch_review` independently reviews without edits/builds. Preserve source
freeze during validation. Do not introduce syntax, semantics, new budget policy
or application-specific host logic.

## Bounded objective

Existing required cases in `test/NextConstraints.hs` lose negative guard
applicability after selecting a guarded cloud member, after joint reconstruction,
and through an output-exclusion alias. Start with selected-member transport;
keep any broader inverse-exclusion gap explicit. A dormant guarded value does
not constrain independent bindings. An applicable required call activates only
its selected callee's restrictions. Fixed mismatches and unguarded alternatives
must not acquire them. Argument availability remains contribution-local.

## Evidence and acceptance

Baseline ten-suite evidence is linked from
[hidden capture reconstruction](hidden-shared-capture-reconstruction.md):
1775/1817 pass, 42 required failures. Exact failure names, not only counts, are the
regression baseline. Existing allowed-value, unguarded-sibling and canonical-source
controls remain in force. Add focused controls for dormant/mismatch guards,
discovery order, wrappers, later refutation and independent bindings as applicable.

First trace exact producer/consumer loss before adding state. Reject ambient
aggregate call worlds as independent facts without a proof. Any new retained
semantic evidence must reconstruct through ordinary scoped source and preserve
correlations, nominal occurrence identity and finite analyzer termination.

Focused pre-fix evidence:
`.agent-logs/negative-callee-baseline-hh8injj9/output.log`, 146/157 passing.
The eight inherited constraint failures remain; three new controls expose the
same loss through aliases, identity and a mismatching unguarded sibling. Dormant,
fixed-mismatch and ignored-argument locality controls pass before the repair.
No GHC warnings or resource exhaustion. Runtime diagnosis is in progress.

## Diagnosis under review

The explicit guard consumer retains positive raw-leaf evidence but complement
results currently retain only availability restrictions. Selecting a callee
therefore loses the separate negative applicability evidence. A proposed signed
evidence extension must not certify resolved restrictions as independent facts:
under an ambient `y = 3`, complementing `eq x y` can produce `x != 3`, whose
validity depends on that branch. Preserve raw dependencies and producer support
or restrict certification to a fragment with an exact independence argument.
Independent review identified this requirement before implementation. No proposed
representation is accepted solely because the motivating literal exclusion works.

The first producer proposal was rejected before source edits: necessary positive
facts are not a complete truth condition, so negating them is not generally sound.
The bounded implementation now targets exact direct leaf-comparison certificates,
separate from generic propagated necessary facts. Certification must establish
unconditional operands/callee and preserve original raw endpoints; conditional or
compound complement cases remain uncertified rather than receiving ambient-derived
facts. Independent review is checking that exactness boundary before integration.

## First frozen draft validation

`.agent-logs/negative-callee-focused-ybv_ag68/output.log`: constraints153/161,
nominal92/98, residual45/55, code actions22/22, zero GHC warnings or resource
exhaustion. Direct selected negative guards, aliases/identity wrappers and both
raw-variable comparisons pass. The original reconstructed activation gap remains,
and canonical dormant-member source regressed. That draft is not accepted.

Review found two required corrections: a raw logical output is contingent, so it
cannot certify unconditional comparison success; and reconstruction must not
bury an explicit owner behind redundant availability restrictions. Remove only
restrictions entailed by that owner's exact fact, preserving all other context.
Do not convert arbitrary restrictions into independent evidence.

## Corrected draft and user-requested variance coverage

The source now rejects logical outputs as unconditional comparison witnesses and
omits only restrictions identical to the same outer signed owner when rendering.
Other member/capture owners and ambient restrictions are untouched. The final
record uses runtime owner `negative_runtime_finish` and independent reviewer
`negative_review_finish`; the earlier workers are no longer active.

`.agent-logs/negative-callee-final-57vtut6e/output.log` covers ten suites:
1807/1850 passing. Two old selected negative-member activation failures resolve,
including reconstructed activation; canonical dormant-member source passes again.
No pre-existing failure names were added. Three newly exposed required gaps are
curried negative equality (the equivalent direct leaf test passes) and two named
free-constraint existence/refutation cases, including joint reconstruction.
All twenty paired input/output cases across ten structures pass, including
separate-call freshness, later returned-variable refutation and canonical source.
No resource exhaustion occurred. A local name-shadowing warning was subsequently
fixed; a focused final run additionally checks logical-output certificate safety.

The remaining required failures are not expected errors. Prioritize named free
constraint existence dependency next; keep broader inverse exclusions and budget/
comparison residual gaps separate. No editor/browser rebuild or publication is
part of this slice.

Independent review accepts the bounded semantic/code boundary subject to final
checks. A nonblocking maintenance concern is duplicated direct/resumed negation
framing; a future shared helper should preserve the exact same occurrence and
allocation boundaries. The observed main work cost was proving a sound negative
certificate boundary and correcting reconstructed ownership, rather than adding
application-specific behavior.

## Final validation

`.agent-logs/negative-callee-safety-final-fnjoxwai/output.log` passes 176/185
constraint checks and 22/22 code actions, with zero GHC warnings or resource
exhaustion. The logical-output certificate safety regression passes. Combined
with the unchanged broad suites above, final evidence is 1808/1851 passing,
43 required acceptance gaps: 40 inherited, plus the three newly recorded cases.
No pre-existing acceptance failure was introduced; two are resolved. Source was
unchanged semantically after the broad run (local helper rename only).

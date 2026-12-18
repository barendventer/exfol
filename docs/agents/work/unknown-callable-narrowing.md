# Unknown-callable narrowing acceptance

User requirement: unknown callable use must retain information learned from the
application, even when the call cannot yet be completed. An incompatible atomic
refinement must establish absence where the core can prove it, not merely produce
another suspension or an unadorned refusal. Preserve independent contributions.

The callee/result distinction matters: in `foo = free 5`, `foo` is the result,
which may be an atom. The named acceptance form is `f = free; foo = f 5;`.
The callee `f` must retain the callable obligation; `eq f 5` is incompatible,
whereas `eq foo 5` is possible (witness `f = 5 => 5`).

Coordinator owns `test/NextCallableAcceptance.hs`, its `.exfol` fixture, Cabal/dev
wiring, this record and all bounded builds. Runtime worker owns
`src/Exfol/Next/Evaluation.hs`; independent conformance review is read-only.
Preserve preexisting dirty work; no commits/publication are assigned.

The active revision retains an existing callee as a semantic constrained value,
separately from the pending call. Its finite declaration context reconstructs as
ordinary nonrecursive `let` source. A stopped callee observation is insufficient:
existence is known even though application completion is not. Expanded acceptance
and nominal regression validation are in progress; this milestone is not complete.

## Validation and remaining blockers

Current focused evidence: 26 of 29 examples pass under unchanged resource
limits (`.agent-logs/callable-final-efwn7xxz/output.log`). The atomic-cloud case now
passes. Remaining failures cover local guards through `let`, identity application
and precipitation. Negation of an existing constrained callee now correctly
proves absence by consulting ambient refinement worlds without assuming
value-local conditions. Negative
lookup reconstruction and refinement now pass: proof coverage treats an
unsupported negation as unknown proof and retains the original stopped work. The new partial-tuple isolation regression passes.
No GHC warnings or resource exhaustion were detected.

The targeted nominal source-round-trip regression passes (1 example,
`.agent-logs/nominal-roundtrip-arzgsyia/output.log`). With both complement fixes, the full nominal suite passes 82 of 87 examples
(`.agent-logs/nominal-complement-7dlfqh11/output.log`).
Allocation reuse failures remain distinct from source formatting failures.
Earlier heap amplification was fixed by retaining bare operand leaves rather
than recursively embedding prior contextual wrappers. Do not raise limits to
hide recurrence.

Broader frozen-snapshot checks: core 657/657
(`.agent-logs/callable-core-id8l7jxh/output.log`), probes 82/82 and residuals
42/49 (`.agent-logs/callable-core-probe-tt91z9qu/output.log`), modules 57/69
(`.agent-logs/callable-other-regressions-_ckyuuu2/output.log`), constraints
85/85 (`.agent-logs/callable-constraints-0678nywd/output.log`). The old alias
disequality test assumed a guard globally required its target; it now tests the
accepted local policy in four ways: untouched alias survives, requiring the
restricted value rejects it, aliasing that value rejects it, and reconstruction
retains its exclusion. Independent review agreed this is a superseded expectation,
not grounds to restore global guard propagation.

Module failures include semantic mandatory-field loss, strict pending-work
refusals, lost required imported disequality, independent-result contamination
and source instability. Residual failures likewise remain required gaps. No
expectations were weakened for these failures; broad parity is not established.

Required next work:

- Replace the `Core.Guard` surface-syntax exception in `bindDeclarations` with
  semantic local-context ownership that survives `let`, application and clouds.
  Keep independently required ambient facts even when equal local facts exist;
  equality-based subtraction from a combined map is unsound. A proposed direction
  is recording demanded matching obligations separately from inherited local
  contexts. Reusing the existing inspection demand channel is the reviewed
  implementation direction; the complete ownership change is not yet validated.
- Preserve the now-passing atomic-cloud regression: `{5}` is callable with no
  lookup outputs; probing its member must not refute the cloud's capability.
- Preserve reusable complement suspensions and canonical source without duplicate
  context guards. Pending work must not become a global unsupported exception.
- Rerun focused acceptance, nominal regressions and broader Next suites, then
  independent conformance review and editor integration. Do not claim completion
  from focused tests alone.

Active owners: coordinator acting as runtime owner (Evaluation.hs),
read-only reviewer `guard_semantics_review`, coordinator for tests/Probe/docs and all
shared builds. Prior workers stopped at usage limits. Runtime changes remain
uncommitted; the current working tree needs fresh validation. Coordinator also changed Probe's two consumers to the shared
`inspectionOutcome` view; public APIs must reify contexts before returning it.
The view's `Nothing` case is an internal-error diagnostic, never logical absence.

Required checks cover reusable suspension, callee atomic exclusion, dependent
elimination/independent survival, atomic result possibility, compatible resumption
in either order, shared-context reconstruction and the CLI absence outcome.
Required gaps fail normally: none are marked pending or turned into expected
refusals. Run `./scripts/dev next-callable-test`; keep this acceptance result
separate from passing regression suites.

## Current representation and implementation gaps

`ContextualValue` retains finite reusable application contexts on existing values;
`CallInspection` carries alternative callable-safety worlds separately from output
existence. Admission, freshening, structural matching and source reconstruction
must preserve these contexts. Public boundaries reify them before exposing the
exhaustive `inspectionOutcome` view. They are internal representations, not new
language primitives.

Remaining defects are detailed above: local guarded contexts are inferred as
ambient requirements after neutral wrappers, complement can globally refuse
instead of retaining work, and reconstructed contexts accumulate duplicates.
The current scoped constructor is not a general unknown-relation synthesis
implementation. Structural relation comparison and general synthesis remain
separate roadmap gaps; this milestone must not weaken their contracts.

## Governing invariant

[Refinable suspended work](../../principles.md) is a general solver requirement,
not an import-only feature. The pending call must remain connected to local shared
constraints. Rescheduling supported affected work after refinement must preserve
termination and dependency-local pruning; unchanged work need not be retried.
The acceptance requirements remain implementation obligations, not a limitation
of that invariant. The resumed milestone must preserve local/conditional branch
semantics, shared identities, resumption and reconstructible semantic restrictions;
a diagnostic-only or internal-only kind restriction is insufficient.

## Active implementation boundary

Runtime implementation is assigned to the coordinator, with independent
read-only `guard_semantics_review`. Coordinator owns focused/broader tests and
all shared builds. The expanded acceptance slice covers callee-only extraction,
second canonical reconstruction, discarded guards, mixed cloud callees,
empty/nonmatching callable refinements, multiple pending calls and captured
interfaces in addition to the original cases.

A pending use establishes callee capability; it must not demand that the call has
an output. An empty or nonmatching callable may survive while its result binding
vanishes. Encoding the context as an existential output guard would be too strong.
The implementation is being revised to retain a finite scoped declaration context
with the known operand, reified with ordinary nonrecursive local declarations.
No surface primitive or new language kind is authorized. Captured relation
interfaces must remain available while their captured values retain restrictions.
Source freeze is required before each coordinator test invocation.

Established call success is stronger than suspended use: it proves membership at
the actual input and excludes an empty/nonmatching callee in that successful
world. The finite two-candidate domain regression distinguishes this proof from
capability information retained during suspension.

## Ownership refactor seam

Independent runtime/review audit localized the remaining ownership gap: ordinary
`resolve` and captured-value lookup can erase the caller logical identity before
matching; post-match scope differences cannot recover an independently required
equation. The next bounded API change must retain an original semantic term beside
its resolved matching view, beginning before application operand resolution and
through captured-name lookup. Record demanded equations before unification and
return their worlds only on successful matching branches. Keep ordinary resolution
unchanged. Do not use source names or diagnostic spans as logical identity.

Reuse existing inspection metadata to transport demanded worlds and existing
value wrappers for local conditions. Binding promotion must consume the former,
not infer ambient obligations from the latter. Guard localizes its child demands;
neutral wrappers preserve ownership. This refactor remains unimplemented; a
post-scope or syntax-specific shortcut is not accepted completion.

## Latest review disposition

Independent static review supports the complement/proof fallback and finite
ancestor-context normalization, but does not approve milestone conformance.
A trial normalizer wrapper at independent `sourceWork` definitions did not improve
the nominal result (82/87, `.agent-logs/callable-source-zb8ccl49/output.log`) and
was removed rather than retaining an unproven extra traversal/API. Remaining
canonical failures need a concrete source-scope diagnosis. Cache fingerprint
changes remain unimplemented and their alleged allocation impact unverified.

## Maintenance and validation cost

Measured focused runs with a changed evaluator took about 60–68 seconds including
compilation; the 29-example test body itself took under a tenth of a second.
Unchanged-snapshot suites took roughly 3–9 seconds. The main implementation cost
is auditing ownership across resolution, matching, captures and inspection
composition in the large evaluator module. The next refactor should isolate the
demand-aware matching seam with focused contracts before adding more surface-form
exceptions. Summary-first logs avoided loading hundreds of passing test lines;
full evidence remains available through exact run paths.

## Current resumed slice

Coordinator owns runtime, tests and builds; independent review remains required.
The explicit MatchAttempt boundary now retains successful and refuted required
matching obligations, distinguishing them from value-local guard conditions.
This is incomplete work, not an approved milestone. Latest bounded evidence:
`.agent-logs/guard-match-result-m9lbs1c0/output.log`: callable acceptance 31/31,
constraints 81/85; no compiler warnings or resource exhaustion. Remaining failures:
cloud membership intersection, disjunctive required declarations, preservation of
independent disjuncts, and CLI inline converse exclusions. The earlier broader
prototype also regressed probe/nominal/residual suites; those must be rerun after
the remaining constraint failures are fixed. No complete-suite claim is made.

The user confirmed solver/evaluator interleaving is permitted provided boundaries
carry semantic conditions, demanded obligations and reified stopped work, rather
than original AST ownership heuristics or private engine state. Source must remain
frozen during coordinator builds. The current user task is completing the separate
randomized-property harness before reviewing new upstream contributions.

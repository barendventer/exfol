# Inline converse exclusions

User decision: express output exclusions with ordinary inline converse and negated
existence, for clouds and bare associations. No new primitive or prelude dependency.
Use existing lexical scopes for helper variables; no global names are required.

Owners: coordinator owns `test/NextExclusions.hs`, Cabal/dev wiring, documentation
and bounded validation; runtime worker owns `src/Exfol/Next/Evaluation.hs` only.
Independent conformance review follows the frozen runtime patch. Preserve all
preexisting dirty changes; do not commit or publish.

Acceptance: concrete output exclusion, variable-key associations, captured output
refinement, preservation of unrelated bindings, discovery-order invariance, joint
exclusions and reconstruction. Unknown relation synthesis remains a separate gap;
negation must preserve unresolved existence rather than accept a convenient witness.

Implemented: inverse Row matching uses the shared unifier instead of closed
literal comparison, and inverse Rule results retain their matched joint context.
Missing input formals acquire ordinary fresh logical identities representing the
full remaining domain. Constraints involving those new existential identities
remain suspended until sound projection is available; no witness is chosen.
No new syntax, primitive, namespace or standard-library binding was introduced.

Validation: 13 exclusion cases, 85 constraint cases (including an actual CLI fixture),
82 probe cases, 49 residual cases and 657 Next regressions pass: 886 total.
Reconstruction retains exclusions and stable second source; tuple tests preserve
joint restrictions. Guarded existential positive/negative probes both return reusable
stopped work, covered as a boundary invariant rather than completed projection.
Independent static conformance review passes; the reviewer’s stale comment findings
were corrected. No new GHC warnings. Logs: `/tmp/exfol-exclusion-verified.log`,
`/tmp/exfol-exclusion-broader.log`, `/tmp/exfol-exclusion-boundary.log`.

An existing constraint process expectation omitted the binding-refuted summary from
the earlier diagnostic-policy work. It now checks the shared detailed report and
explicitly verifies summary presence; this changes no runtime diagnostic policy.

Termination: formal allocation traverses a finite name set; context checks traverse
finite acyclic constructed values. Matching/admission/unification and recursive
preimages use the existing shared budget. No external effects or domain enumeration.

Remaining gaps: general existential projection, inverse local-declaration bodies,
and propagation into arbitrary unknown relation remainders. These still suspend;
refusal-boundary tests do not complete those capabilities. Installed editor updated
(`/tmp/exfol-exclusion-install.log`); actual installed-engine probes confirm output 9
is excluded while output 8 remains available in the checked-in fixture.

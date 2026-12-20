# Stopped-complement dependency preservation

## Assignment

Baseline: committed/pushed `b10de8c`; clean working tree before this task.
Runtime writer `branch_runtime` owns only `src/Exfol/Next/Evaluation.hs`.
Coordinator owns tests, documentation, bounded validation and integration.
`branch_review` independently investigates and reviews, without edits/builds.

## Objective and stop condition

Determine whether complement refusal can discard original operand dependencies
when saving only its computed operand. Demonstrate a reachable failure before
changing representation. If demonstrated, repair the general saved-work boundary
and preserve those dependencies through resumption and source reconstruction.
No syntax, new primitive, negation semantics or speculative state family is
requested. A disproved risk should be recorded with evidence rather than patched.

A stopped complement is unfinished evaluation of `not expression`, not merely a
successful constrained free variable. Refusal is neither success nor failure.
Refinement may resume it; its saved source must retain the relevant correlations
and already resolved allocations without replay. Never promote positive callee
requirements out of negation or attach unrelated ambient conditions.

## Evidence required

- A minimal Exfol source/query and subsequent refinement exposing a concrete gap,
  or a precise producer/consumer argument that rules out the suspected loss.
- Direct and reconstructed results after both successful and failing refinements;
  same-scope and detached snapshot boundaries must remain distinguished.
- Equivalent discovery orders, independent branch survival, stable reconstruction
  and resolved nominal allocation checks where relevant.
- A finite/budgeted termination argument, actual bounded checks, independent
  correctness and maintenance review before commit/push.

## Baseline and current status

The previous slice's evidence is in
[individual binding reconstruction](individual-binding-reconstruction.md).
Ten native suites pass 1760/1802 checks, with 42 recorded required failures.
The support-loss bug is demonstrated by the bounded observation
`.agent-logs/complement-cycles-c0i80g04/output.log`:

```text
x=free;g=free;eq=?v=>v=>{};
// probe: not ((?ignored=>g 0) x)
```

The original source stops, but prints `not (g 0)` without `x`. Appending
`a=eq x 3;b=eq x 5;` removes the original contribution, while the reconstructed
contribution stays stopped. A local pending-binding variant reaches the complete
operand/unsupported-complement fallback and exhibits the same loss. Pre-refining
`x` to a singleton retains solved support and does not exhibit this defect.

Six new residual acceptance examples check ordinary scope-relative source,
refutation in both discovery orders, aliases, local-context complement refusal,
compatible refinement, independent variable refutation and callee resumption.
The pre-fix run `.agent-logs/complement-regression-baseline-be97idcr/output.log`
reports 41/54 passing: ten existing failures plus three demonstrated support-loss
cases. Existing callee-resumption and independent-context controls pass.

A nominal acceptance case also requires an allocation in a discarded argument to
occur once before the stop, never replay during reconstruction/resumption, and
remain spent when its support or callee is subsequently refuted. The focused run
`.agent-logs/complement-support-focused-6itzqjcy/output.log` verifies the first
five residual cases and nominal case: residuals 44/54, nominal 92/98, callable
31/31, with only their prior required failures. One partial-list test warning was
removed, and a sixth residual case now checks two independent discarded inputs
and repeated canonical reconstruction.

## Saved-work repair

`retainComplementSupport` computes only original IDs missing from the computed
operand. It retains their availability with ordinary strict ignored-argument
applications around one shared computed-work occurrence. Both incomplete-operand
and unsupported-complement fallbacks use this representation. The applications
are inside the saved complement; neither the original operand nor its resolved
allocations are replayed. No new value/Work constructor, syntax or positive
caller equation is introduced. Existing scope and occurrence-cache machinery
handles the generated local references.

Construction traverses finite support/Work data and adds one application per
missing ID. It does not run the captured operand. Resumption consumes the normal
mandatory reduction allowance; repeated source reconstruction must stabilize and
cannot accumulate fresh support wrappers. The two-ID regression tests both
independent refutations and three canonical source observations in both the
original scope and a detached snapshot. Its first run exposed alternating
wrapper order: syntax traversal discovers inner arguments first. Missing IDs are
now sorted in identity order before construction. These pure existence checks
can be reordered without replay or changed conjunction meaning; the computed
operand is still shared once.

## Final validation and review

Frozen final evidence:
`.agent-logs/complement-support-final-szn1u3yt/output.log`.

| Suite | Passing / total |
| --- | --- |
| Core | 657 / 657 |
| Callable acceptance | 31 / 31 |
| Constraints | 135 / 143 |
| Modules | 57 / 69 |
| Nominal I/O | 92 / 98 |
| Residuals | 45 / 55 |
| Probe | 81 / 82 |
| Prelude | 639 / 644 |
| Editor actions | 22 / 22 |
| Selection context | 8 / 8 |

Combined: 1767/1809 passing. All seven new examples pass. The 42 remaining
required failures have exactly the same names as baseline `b10de8c`; test suite
commands therefore still exit nonzero. No GHC warnings or resource exhaustion.
Independent review approved correctness, generated-ID reservation, shared-work
admission, termination, maintenance and the actual final test/failure evidence.

This repairs the demonstrated loss of discarded argument availability in stopped
complement source and resumption, not arbitrary quantified negation. Hidden
shared captures without public raw logical paths remain the next reconstruction
coverage task. General negative-callee/output-exclusion and existing residual
acceptance gaps remain unchanged. No browser publication or installed-editor
rebuild is included in this slice.

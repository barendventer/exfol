# Contributor efficiency

Status: implemented; native/probe validation, WebAssembly compilation and
independent static review pass.

Owner: coordinator. Scope: workflow/assignment guidance, current-state records,
and extraction of evaluator-independent feedback types. No solver semantics,
new syntax, commit or publication. Independent boundary review remains required.

## Delivered changes

- Fresh workers without history by default; focused repository entry points and
  file-based assignments instead of repeated transcripts.
- One current record per capability, linked from `docs/agents/current.md`.
- Single-slice acceptance/stop conditions, batched handoffs, incremental actual-diff
  review, one validation owner and stable focused/integration checkpoints.
- Confirmed design gaps stop dependent speculation without blocking independent
  work. Correctness, independent review and required checks remain mandatory.
- `Exfol.Next.Feedback` holds existing options and diagnostic types unchanged.
  Evaluation reexports them for compatibility; tooling reads the small contract.
  Native/browser module manifests include the extraction. No engine snapshot is
  edited manually.

## Baseline and validation

Pre-task evaluator/probe/feedback record snapshots are under
`/tmp/exfol-efficiency-baseline/`. The larger dirty baseline remains intact.
The extracted declarations were compared byte-for-byte against that snapshot.
Native compilation and all 65 probe regressions pass under pinned Nix and the
bounded Cabal test harness. Logs: `/tmp/exfol-efficiency-build.log` and
`/tmp/exfol-efficiency-probe-cabal.log`. A preexisting evaluator name-shadowing
warning remains outside this extraction. Independent static review passes; its
sole finding (lost acceptance criteria during compaction) was corrected and
rechecked. WebAssembly compilation also passes using the pinned browser toolchain
(`/tmp/exfol-efficiency-wasm-build.log`); this is not a claim that the unfinished
solver-feedback browser acceptance suite passes. Do not count solver-feedback
acceptance failures as completed.

Retain this evidence for unchanged code. No commit or publication occurred.
Further runtime extraction should isolate stable contracts before attempting the
cyclic Value/Work/Environment/state cluster. See `docs/evaluator-architecture.md`.

## Current work-cost profile

Qualitative observations, not measured token accounting:

- Large inherited histories duplicate context retrieval across workers. Fresh
  file-based handoffs and narrow writable scopes now reduce that cost.
- Scope, sharing and reconstruction invariants require substantial investigation
  and independent review. Small explicit contracts and minimal counterexamples
  are preferable to repeated broad evaluator reads.
- Repeated builds and broad suites consume validation effort; one validation
  owner batches focused checks before broad acceptance runs. Existing logs above
  provide actual checks rather than inferred success.
- The approved local-declaration slice required updates across explicit syntax,
  scope, equality, reconstruction, annotation and test traversals. Independent
  review exposed capture, alpha-renaming, inverse refusal and import-authority
  defects before acceptance. Exhaustive GADT matches caught two omitted walkers;
  retain those compiler checks rather than suppressing warnings.
- Broad regression evidence is now separated from deliberately failing checkpoint
  acceptance. Cabal stops after a failed suite unless `--keep-going` is used;
  use that option for a single summary-first run covering known-gap suites.
- Frontend syntax and ordinary Let reconstruction do not discharge the original
  budget-checkpoint gaps. Implement compositional query frames as a bounded slice
  before declaration frames, using existing focused tests instead of repeatedly
  rerunning every broad suite during fixes.

- Guard-evidence investigation initially assumed original logical references were
  erased and proposed an additional operand channel. Tracing `refineContexts`,
  `attach`, captured references and the actual curried equality path disproved
  that assumption. Require a concrete failing path before adding parallel state;
  the resulting repair reuses the existing unifier and requirement transport.
  Its evidence is 15 focused tests plus one broader frozen validation in
  [callable narrowing](unknown-callable-narrowing.md). This is a qualitative
  maintenance finding, not measured token savings.
- A proposed support-localization precursor added repeated admission of aggregate
  call worlds without demonstrating a new observable capability. Bounded
  validation caught growing reconstructed guards in the negative-lookup round
  trip, while the existing acceptance gaps stayed unchanged. The patch was
  rejected. Require a concrete producer/consumer and an observable acceptance
  condition before introducing another intermediate representation; source-frame
  and empty-support review should finish before starting a shared build.

- A guard-fix feedback cycle stalled because follow-up implementation requests
  were sent as messages after the worker had completed. Messaging an idle/completed
  worker does not start another turn. Use an explicit follow-up task for resumed
  implementation and check status before waiting for progress. This was observed
  coordination delay, not a compiler/runtime performance issue or measured token
  saving.

Future handoffs should update these observations with concrete retry counts or
elapsed-time evidence when available, and report only material changes.

Guard-existence work exposed a costly boundary assumption: a flat dependency ID
does not say whether an operand is a strict prerequisite or a conditional result.
A generic negation bypass regressed ignored-argument cases; an independent review
also caught private refutation records missing from reconstructed source. Keep
those counterexamples with the capability request before extending checkpoint
specialization. The bounded repair reuses existing contribution requirements and
caller-inherited callee proofs; broader support polarity remains unresolved.

# Solver feedback and reusable checkpoints

Status: partial implementation. Latest edits are not fully validated or independently
approved. Declaration-source reconstruction awaits a user design decision.

## Objective and ownership

Retain reusable ordinary expressions when reasoning or cooperative budget limits
stop evaluation; expose bounded structured diagnostics through shared CLI/browser
APIs. Preserve failure versus uncertainty, joint constraints, scope, alternatives
and nominal identities. Never replay completed allocations or execute external I/O.
No new syntax, commit or publication has been authorized for this capability.

Acceptance retains all outcome distinctions: proved failure, returned empty
cloud, unrestricted/constrained success, stopped work and mixed alternatives.
Diagnostics and their limits must not affect semantic results. Resume must agree
with uninterrupted execution without replaying allocations; later refinement or
refutation must preserve independent alternatives, captures, joint contexts and
whole-context import refresh. Reconstructed source must preserve meaning and
its second round trip must be canonical. Hard host termination is not failure
and need not provide a checkpoint. Required gaps remain failing acceptance cases.

- Runtime owner: evaluator; general mechanisms only.
- Tooling owner: probe, CLI/browser adapters and presentation; shared semantics.
- Conformance owner: `test/NextFeedback.hs`, fixtures and independent delta review.
- Coordinator: integration, records and serialized pinned-Nix bounded validation.

Workers hit the account usage limit. Do not assume a failed worker's last edits
were compiled. Further assignments use the concise workflow/template, not the
conversation history. Baseline: `/tmp/exfol-before-feedback.hs` and
`/tmp/exfol-feedback-dirty-status`. Pre-efficiency snapshots also exist under
`/tmp/exfol-efficiency-baseline/`.

## Current interfaces and implementation

- `Exfol.Next.Feedback`: evaluator-independent options, reasons and diagnostic
  types, extracted unchanged during the efficiency task. Evaluation reexports
  them; native/browser manifests register the module.
- Probe `Options` defaults: 20,000,000 reductions, 32 diagnostics, eight frames,
  4,096 diagnostic traversal steps. Negative limits are invalid.
- `probeReport[With]` returns semantic result, typed diagnostics/truncation,
  failure classification and optional opaque checkpoint. `resumeReport[With]`
  resumes exact private instructions; completed allocations are not repeated.
- CLI `probe --limit N FILE EXPRESSION` and browser use the same API. Version-1
  JSON adds diagnostics, failure kind and checkpoint availability. Legacy probe
  wrappers remain. Opaque checkpoints are not transferable JSON resume tokens.
- Dedicated matching-allocation analysis and preflight retain some unsupported
  matches without speculative allocation. Explicit specialist quotas are
  independent of global invocation allowance.
- Current stop diagnostics are filtered against live work rather than reporting
  resolved temporary stops or unrelated module history. A bounded diagnostic key
  replaced derived Work equality; these latest edits still need validation.

## Last trustworthy evidence

`/tmp/exfol-feedback-stage6-broad.log`: 599 prelude cases, 95 reconstruction
cases and 93 doctests pass. Next suites pass except one strict-API diagnostic
regression and source-checkpoint acceptance. Self-parser parses its own source;
its suite takes 79.47s under unchanged 120s/768MiB-cgroup/256MiB-heap limits.
Its sole failure describes pending `main` as missing; source has a correction
that is not yet rerun.

Feedback acceptance at that snapshot: 26 cases, 19 pass and seven fail for
ordinary-source budget checkpoints. Stale-stop and unrelated-module-history
cases pass. Independent coverage is now 33 cases including why-not assertions;
these additional tests have not run. No actual Wasm validation of this capability
has completed. Earlier validated baseline had 437 Wasm cases.

## Open findings and next slice

1. Compile current edits, then focus on feedback/probe and the strict-main case.
   Check traversal-budget integration across runtime/tooling. Do not repeatedly
   run broad suites while only rediscovering recorded source gaps.
2. Complete query-stage compositional source frames, retaining outer application,
   row/cloud, guard, negation and normalization work. No original-query replay or
   latest-leaf-only representation. Declaration-stage source remains separate.
3. Implement actual why-not evidence: `proved_mismatch`, `absent_lookup`,
   `invalid_operand`. Keep proof events separate from live-stop diagnostics; hide
   dependency history while retaining caller-parameter explanations. Remaining
   inverse/guard/allocation obligations still need reusable representations.
4. Obtain independent actual-diff review; then run broad native and actual Wasm
   validation at a coherent integration point.

Confirmed design gap: `x=free; required=({3=>{}})(x); answer=x;` yields 3, but a
cloud-wrapped lambda translation leaves x unrestricted. Guarding the entire
continuation also wrongly discards independent rows after contradiction. A
synthetic module changes root import eligibility and sealing. Do not use these
encodings or assume future declarations are already in the extraction scope.
The user was asked whether to bring forward planned nonrecursive local
declarations or leave declaration-stage source support unfinished. Await that
answer; continue independent work without speculative new syntax.

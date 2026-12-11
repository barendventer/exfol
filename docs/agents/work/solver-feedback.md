# Solver feedback and reusable checkpoints

Status: proof-only diagnostics implemented and independently reviewed; local
nonrecursive declarations implemented and independently reviewed. Ordinary-source budget
checkpoints remain incomplete. No claim of full parity or boundary compliance for
opaque-only checkpoints.

## Objective and ownership

Return reusable suspensions at solver/evaluator boundaries, preserving scope,
shared constraints, alternatives, captures and resolved nominal identities.
Diagnostics stay nonsemantic, bounded and separate from success/absence/stopped
work. Do not replay completed allocations or execute program I/O during probes.

- Runtime owner: feedback_runtime_resume, Core.hs and Evaluation.hs; Feedback.hs
  proof-reason constructors. General mechanisms only; no application algorithms.
- Frontend owner: local_declaration_frontend, Syntax/Parser, parser tests and
  grammar/binder/reserved-word documentation; frontend slice frozen.
- Coordinator: focused tests, CLI/editor integration, documentation and serial
  pinned-Nix bounded validation. Preserve earlier dirty documentation work.
- Independent reviewer: feedback_proof_review; proof/editor and Let slices reviewed; restricted application checkpoint slice reviewed.
- User authorized commit, Git push and sandbox publication on 2026-12-11.
  Preserve the documented acceptance gaps; publication is not a parity claim.
  Do not infer test success from compilation alone.

## Current implementation

- Feedback options bound reductions, diagnostic entries/frames/traversal. Reports
  distinguish success, constrained success, no outputs, partial/stopped work,
  failures and opaque in-process checkpoints. Opaque continuations alone do not
  satisfy the reified boundary contract. Checkpoint availability is not completion.
- Live-stop evidence is filtered against current saved work. New proof events
  explain actual closed-key mismatch, empty lookup and invalid callable operand.
  They survive completion, but eager dependency history is cleared before query.
  Scoped suppression excludes internal member scanning and finite candidate
  discovery; caller-driven exported relation failures remain visible.
- Proof and stop collection are bounded separately, then jointly capped for
  presentation. Collection adds no semantic reductions, matching or allocations.
  Suppression restores policy on normal/fault exits and across cooperative pause.
- User approved D1: implement `let { declarations } in expression`. Syntax.Let
  retains sequential declarations and a body; Core.Let retains surface declarations
  and body for scope-aware preparation. No module sealing, refresh or import
  authority is granted. Focused tests cover shared refinements, escaping captures,
  private-name alpha equality, retained import authority and reusable inverse refusal.
- Allocation-free empty-program scalar/callable applications now retain private
  compositional source frames across preparation, operands, matching, beta bodies
  and normalization. A syntactic certificate excludes broader constructs until
  their corresponding frames exist. Exact opaque continuation resumption remains
  separate. Identity, nested calls and invalid scalar callees pass every budget
  cut from 0 through 100, with source/resume equivalence and canonical reconstruction.
- Desktop already renders diagnostics and reusable expressions from the shared
  probe. Added actual-process mismatch/stopped/local-declaration cases, synchronized
  let/in highlighting with CodeMirror, and aligned disclosure outer margins.

## Verified evidence

- Baseline /tmp/exfol-feedback-resume-baseline.log: feedback33 cases12 failures
  (seven budget-source checkpoints and five missing why-not cases).
- /tmp/exfol-feedback-proof-refined.log: only two of68 probe cases differed because
  they now correctly explain rejected caller alternatives. Expectations updated.
- /tmp/exfol-desktop-proof-diagnostics.log: real GTK/native proof presentation,
  stopped-source distinction, alignment, layout/preferences and real IO pass.
  This predates addition of the local-declaration desktop case.
- /tmp/exfol-feedback-let-stable.log: 49 feedback cases, only the seven known
  budget-source checkpoint failures. New proof, Let, capture, authority, alpha and
  inverse-refusal cases pass. Independent correctness/maintenance review passes.
- /tmp/exfol-feedback-let-regressions.log: constraints84, IO19, modules69,
  nominal87, probe71, residual49, core/parser531 and XML31 pass. Self-parser79
  has one outdated strict pending-work diagnostic expectation; correction and
  Exfol-written Let parser support are in progress. The test-only finiteFree
  traversal warning was corrected afterwards and needs recompilation.
- /tmp/exfol-let-round-trip.log: 95 first-order round-trip cases pass.
- /tmp/exfol-desktop-let-diagnostics.log: actual GTK/CLI checks pass, including
  Let, proof/stopped distinction, allocation, explicit IO and disclosure alignment.
- /tmp/exfol-let-parser-validation.log: 101 self-parser cases, one failure:
  own-source parsing exhausts the evaluator reduction allowance in 94.6s. New
  Let syntax tests pass. Exfol-level dispatch optimization is being retested with
  the unchanged allowance and host limits. No host parser workaround added.
- /tmp/exfol-query-checkpoint-validation.log: 51 feedback cases, six failures,
  all remaining broader checkpoint-source requirements. The completed-operand
  source acceptance now passes. Independent checkpoint and Exfol keyword-dispatch
  correctness/maintenance review passes. No new GHC warnings. Cabal stopped before
  the probe suite; the subsequent frozen regression run covers it.
- /tmp/exfol-let-parser-optimized.log: local-only prefix optimization still exceeds
  the own-source reduction allowance. A general finite keyword dispatch is now
  implemented in Exfol and reviewed; execution validation passes.
- /tmp/exfol-checkpoint-parser-regressions.log: probe71, core/parser531 and
  self-parser101 pass. Own-source parsing completes in the unchanged allowance;
  the full self-parser suite takes 87.7s under the same 120s/768MiB/256MiB limits.
  The application optimization uses finite keyword-prefix dispatch, not new host
  logic. No new GHC warnings.
- /tmp/exfol-checkpoint-wasm.log: actual Haskell Wasm compilation and frontend
  bundle succeed; build script regenerates the engine snapshot. After current
  input-error goldens and new regressions, /tmp/exfol-checkpoint-wasm-tests.log has
  444 cases:443 pass, one unchanged required empty-cloud budget-source failure.
  New Let, application source matrix and mismatch diagnostics pass. Independent
  tooling review passes; its nonvacuous stop-count suggestion was added and the
  focused actual-Wasm matrix rerun passes (/tmp/exfol-checkpoint-wasm-matrix.log).
- /tmp/exfol-checkpoint-flatpak.log: local installed Flatpak updated; bundled probe
  and explicit IO smoke checks pass. Installed GTK/probe smoke launch also passes
  (/tmp/exfol-checkpoint-installed-smoke.log). No public Site publish or Git commit.
  Existing editor windows need reopening to load the updated installation.

## Open findings and next slices

1. Preserve the verified Exfol-written Let parser and own-source acceptance.
   No application parsing logic or budget increases were added to the host.
2. Extend the tested scalar/application source frames to cloud/row, guard,
   negation and shared-variable contexts. Never replace the continuation
   with its latest leaf or replay the original query.
3. Use approved local declarations for declaration-stage source frames, retaining
   completed values/effects, shared contexts and unchanged root import eligibility.
   Syntax alone does not implement checkpoint reconstruction.
4. Extend independent review and focused native/Wasm acceptance with each next
   frame slice. Keep the deliberate beta-normalization acceptance failure distinct
   from regressions and the six native/one browser source-checkpoint gaps.
5. Editor and playground tooling already consume shared reports; keep diagnostics
   separate from reusable expressions. Host kills remain resource interruption,
   not absence.

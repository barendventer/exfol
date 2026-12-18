# Solver feedback and reusable checkpoints

Status: proof-only diagnostics implemented and independently reviewed; local
nonrecursive declarations implemented and independently reviewed. The allocation-free,
empty-program query checkpoint milestone is implemented and independently reviewed.
Declaration/module/nominal source checkpoints remain incomplete; opaque-only
checkpoints do not satisfy the reified boundary contract. Full parity is not claimed.

## Objective and ownership

Return reusable suspensions at solver/evaluator boundaries, preserving scope,
shared constraints, alternatives, captures and resolved nominal identities.
Diagnostics stay nonsemantic, bounded and separate from success/absence/stopped
work. Do not replay completed allocations or execute program I/O during probes.

- Runtime owner for the query-frame slice: checkpoint_runtime, then coordinator
  integration after the worker reached its usage limit;
  src/Exfol/Next/Evaluation.hs only; preserve the already verified inline
  materialization fix. General mechanisms only; no application algorithms.
- Frontend owner: local_declaration_frontend, Syntax/Parser, parser tests and
  grammar/binder/reserved-word documentation; frontend slice frozen.
- Coordinator: test/NextFeedback.hs, focused tests, CLI/editor integration, documentation and serial
  pinned-Nix bounded validation. Preserve earlier dirty documentation work.
- Independent reviewer: feedback_proof_review; proof/editor and Let slices reviewed; restricted application checkpoint slice reviewed.
  query_frames_review approved correctness and maintenance of the broader
  query-frame slice. Declaration/module/nominal source frames
  remain the subsequent slice, not part of this query-stage acceptance claim.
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
- Allocation-free empty-program queries retain private compositional source frames
  for scalar/callable application, cloud/row construction, indexed products,
  guards, negation, precipitation and query-local variables. Completed siblings,
  admitted scopes, alternatives and enclosing resumed work survive a budget stop.
  Proof/key probing retains its specialized lookup rather than exposing the probed
  key as a result. Pre-preparation source retains surface syntax so lowering does
  not move query introductions into generated binder scopes. Internal preparation
  may recreate private logical IDs before any query evaluation has run; completed
  query evaluation and observable allocation are not replayed.
- The certificate still excludes nonempty programs, declarations, modules/imports,
  explicit new/free, quotations and host operations. Exact opaque resumption is
  separate from reusable source. Every new native query case checks budget cuts
  0 through 100. Shared pending obligations additionally check later concrete
  refinements and stable reconstruction, without requiring identical intermediate
  normalization depth.
- Desktop already renders diagnostics and reusable expressions from the shared
  probe. Added actual-process mismatch/stopped/local-declaration cases, synchronized
  let/in highlighting with CodeMirror, and aligned disclosure outer margins.

## Verified evidence

- Current milestone: /tmp/exfol-query-frames-final-feedback.log has 74 cases,
  70 passing and four existing declaration/module/nominal source-checkpoint gaps.
  Two previously failing query-frame cases now pass, along with 23 new regressions.
  The semantic refinement fixture asserts one unknown, explicit answers/absence
  and nonvacuous checkpoints. Earlier sibling-loss checks remain strict.
- /tmp/exfol-query-frames-final-regressions.log: 1,005 cases pass across
  core/parser531, probe71, constraints84, residual49, IO19, nominal87, modules69
  and first-order round-trip95. No new GHC warnings.
- /tmp/exfol-query-frames-wasm.log: shared Haskell WebAssembly build and frontend
  bundle pass, engine snapshot regenerated; all 445 actual-engine tests pass.
  The prior empty-cloud budget-source failure is fixed. The structural matrix
  covers 12 queries and budgets 0 through 100, including progressed cuts,
  correlations, later capture refinement and canonical source checks.
- Independent query_frames_review approved correctness and maintenance. Native
  and Wasm validation were coordinator-run. No Git commit, remote push or public
  Site publication is implied by these local build results.
- Additional desktop check: /tmp/exfol-query-frames-desktop.log reached a layout
  assertion with zero-sized result widgets. The test now waits for actual
  mapping/allocation, retaining its timeout and growth/shrink assertions; the
  rerun /tmp/exfol-query-frames-desktop-ready.log timed out waiting for allocation.
  This is not a desktop validation pass. Shared protocol/source reconstruction is
  verified natively and in Wasm; real desktop layout remains a separate tooling
  investigation. No UI production code changed in this checkpoint slice.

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
2. Query-stage frames are complete for the certified slice above. Preserve the
   tested siblings, scoped constraints and alternatives during subsequent work.
3. Use approved local declarations for declaration-stage source frames, retaining
   completed values/effects, shared contexts and unchanged root import eligibility.
   Syntax alone does not implement checkpoint reconstruction.
4. Extend independent review and focused native/Wasm acceptance with each next
   frame slice. Keep beta-normalization and higher-order literal acceptance gaps
   separate from the four remaining native declaration-source failures.
   A canonical local-Let reifier for shared pending computations needs a separate
   slice: it must permit independent later initializers to run while retaining
   canonical second reconstruction, including resolved nominal fields and pending
   declaration references. The established cloud-packed callable reifier remains
   in use. More reduction progress must not weaken canonical reconstruction.
5. Editor and playground tooling already consume shared reports; keep diagnostics
   separate from reusable expressions. Host kills remain resource interruption,
   not absence.

## Accepted next module-checkpoint scope

The next declaration/module checkpoint work also includes sequential fair work
quanta, per-module-instance allowances and durable intermediate build artifacts.
Finish shared-context/guard ownership correctness first. Deliver cooperative
source reconstruction, then scheduler/allowance tests and restartable snapshots;
do not equate opaque in-process checkpoints with persistence. Keep hard invocation
limits independent of module requests. Explicit import/export fuel syntax and
parallelism remain deferred until the scheduler/allowance experiments are reviewed.
See [the current design and acceptance contract](../../build-scheduling.md).

## Maintenance and work cost

The largest cost in this slice was finding child traversals that could replace
the active source leaf without retaining their enclosing operation. One private
finite alternative-frame combinator now handles call products, branch scopes and
resumed alternatives. Proof/preview traversals retain a whole specialized Work
snapshot. Scope and sibling-loss budget matrices make these mistakes reproducible.
Native optimized rebuilds of the large Evaluation module dominated iteration
time; no architecture rewrite or performance optimization was undertaken without
measurement. Keep future frame extensions and declaration reconstruction reviewed
as a bounded slice, with canonical reification tested independently of progress.

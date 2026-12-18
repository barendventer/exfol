# Bounded evaluator profiling

## Priority and purpose

User-prioritized on 2026-12-11 under tools/refactoring that improve development
efficiency. This is the next development-enabling task in the parity sprint.
Avoid more speculative parser rewrites until measurements identify the work.
The first shared counter/CLI milestone is implemented and independently reviewed. Native GHC function-profile builds, source attribution and editor
panels remain later slices. See the evidence below and [profiling](../../profiling.md)
for the actual command and support boundary.

## Delivery order

1. **Shared bounded measurements and CLI/JSON.** Separate source loading,
   query/recursive-request evaluation and reconstruction, with reductions used
   by phase and broad operation (lookup/matching/unification/request execution).
   Include stop status and configured limits. Wall time is a separate host
   measurement, not a reduction count. First identify actual execution boundaries;
   do not infer attribution from diagnostic paths or replay an expression to
   time it. Keep a human-readable summary derivable from the same report.
2. **Controlled parser investigation and native profiling launcher.** Use the
   [resource request](self-parser-budget.md) as the first real workload, plus
   smaller independent fixtures. Compare fixed inputs across grammar versions,
   separately measure loading costs, and collect GHC allocation/GC statistics.
   Add a reproducible pinned-Nix profiling build/command if function-level host
   costs are needed, with an isolated build directory. Verify dependency support
   rather than assume profiling libraries are already installed.
3. **Reusable workload comparison.** Preserve invocation, input/engine identity,
   limits, outcome and counters so an agent can compare before/after without
   repeating a broad suite or inventing a performance explanation. Keep semantic
   assertions and required failing acceptance separate from cost measurements;
   avoid flaky wall-time thresholds in routine tests.
4. **Useful attribution.** Add bounded top-cost bindings/operations, attempted
   alternatives, repeated calls/cache counters or peak live work when measurements
   demonstrate value. Define cumulative attempts versus current/peak live counts;
   speculative work still costs resources after branch rollback. Use real source
   identities/locations when available, explicit unattributed buckets otherwise.
5. **Editor presentation.** Reuse the CLI/shared report in the desktop and browser
   where supported. Start with a compact summary; flame graphs, DAP transport and
   richer visualization are deferred until the underlying measurements help.

## Invariants and first-slice acceptance

Profiling is opt-in nonsemantic observation, bounded independently of semantic
fuel. It cannot alter success/absence/stopped status, substitutions, constraints,
alternative sets, reusable source, nominal allocation or external effects. It
must not add semantic ticks, replay work, retain whole contexts solely for
measurement, or turn resource exhaustion into failure. Aggregation and overflow
are bounded and explicitly reported. Hard host termination may prevent a final
profile; do not promise one after an OOM kill.

Require process-boundary fixtures covering successful, no-output, constrained,
unsupported and budget-stopped results. Compare enabled/disabled outcomes and
canonical reconstruction, and use injected fresh sources to check allocation
reuse/counts. Explain how nested phases avoid double-counting and how work
survives rollback in the report. Verify counters with small known workloads;
semantic reductions do not represent every host traversal or byte allocated.
Do not add fragile exact whole-program cost totals as semantic contracts.

## Ownership and maintenance

Coordinator assigns a runtime owner for shared counters and a tooling owner for
CLI/build integration, explicit writable paths and an independent conformance
reviewer before substantive implementation. Preserve the current dirty baseline.
Application grammar work stays with the application author; no host parser or
application-specific shortcut is authorized. Profiling may justify a focused
refactor of an expensive or hard-to-audit seam; splitting the entire evaluator,
adding a generic traversal framework, memoization or theorem infrastructure is
not automatically part of this task.

Report the measured dominant work and the next evidence-backed improvement at
the first milestone. Pure implementation findings stay here; any syntax,
semantics or pragmatics decision goes to the human review queue.

## Active first-slice assignment

- Runtime/API owner: profiling_runtime; writable src/Exfol/Next/Evaluation.hs,
  src/Exfol/Next/Probe.hs, new src/Exfol/Next/Profile.hs and new
  test/NextProfiling.hs. Implement opt-in fixed-cardinality phase/operation
  counters and a profiled shared probe API without modifying ordinary report
  constructors. Include reconstruction work and preserve failure/stop evidence;
  return counters separately from semantic reports. No parser changes or effects.
- Coordinator/tooling owner: parent; writable app/Next.hs, scripts/dev,
  exfol.cabal, test/next-profile/ fixtures, new test/NextProfileCLI.hs and tooling
  docs/work records. Shared native command and bounded validation; no runtime
  edits while worker owns them. Baseline consists only of the pending planning
  documentation listed by Git status at dispatch.
- Independent owner: profiling_review, read-only conformance/architecture review
  of actual implementation and evidence. Parent owns all builds; workers freeze
  before validation and do not commit/push/publish.
- Intended API handoff: shared profiled probe returning ordinary Report plus
  bounded Profile, separate versioned JSON wrapper for CLI. Exact signatures are
  agreed before parent integration. No automatic ordinary-probe schema changes.
- First acceptance: enabled/disabled semantic/reconstruction equivalence,
  immutable alternative/capture/refinement behavior, failure/stop/parse errors,
  nominal allocation counts, cumulative accounting across speculative rollback,
  phase/counter consistency and process JSON/exit statuses. Then profile parser
  controlled workloads under existing containment; do not guess optimizations.

## Current implementation and evidence

The shared Profile/Probe API and `next-profile` CLI are implemented. A strict
Observation StateT below ExceptT and semantic StateT owns mode, phase and the
fixed-size counters. Checkpoints carry the current observation snapshot; consumed
work survives semantic rollback and caught unsupported work. No per-tick free
instructions, values, environments or source text are retained for profiling.
Counter updates add no semantic ticks. The ordinary probe schema is unchanged.
See [the command/report contract](../../profiling.md) for exact boundaries.

- Revised focused tests: **104 pass** (17 API, 13 actual CLI, 74 ordinary probes),
  `/tmp/exfol-profiling-observation-focused.log`. Tests cover enabled/disabled
  semantic/reconstruction parity, caught faults, eliminated alternatives,
  injected allocation supply, profile-created checkpoint cuts 0..80 and ordinary
  resume, saturation and parsed JSON. No GHC warnings.
- Broader frozen-source validation: **1,093 pass**, core/parser657,
  comprehensions33, constraints84, residual49, IO19, nominal87, modules69 and
  first-order round-trip95. `/tmp/exfol-profiling-regressions.log`.
- One controlled 1M parser workload: profiling **8.42 GB cumulative allocation,
  3.818s**, ordinary **8.17 GB, 3.774s**, both about 4 MB peak residency and
  identical semantic reports. `/tmp/exfol-profile-parser-observation-{profile,plain}.{json,stats}`.
  These are observations from one run, not cost guarantees or time thresholds.
  The rejected per-tick instruction approach had allocated 31.38 GB / 6.55s
  on the same 1M workload; this measured overhead justified the inner-state seam.
- Full bounded 20M pure self-parser probe now returns a cooperative **stopped**
  report in **63.086s**, not host timeout; max residency **4,635,008 bytes** and
  cumulative allocation **153,260,029,304 bytes**. The default allowance and
  120s/768MiB/256MiB host limits were unchanged.
  `/tmp/exfol-profile-parser-observation-self.{json,stats}`.
- Independent `profiling_final_review` actual-diff review: conformance and
  architecture pass. Counter state is below fault handling, pause snapshots
  current, allocation/reconstruction use shared actions once. Reviewer read
  evidence without repeating builds. Earlier runtime/review workers were no
  longer live after an environment transition; parent adopted the frozen revised
  files and the fresh reviewer assessed this actual source revision.

## Parser findings and next useful tooling

Measured full-probe reductions (the pure source/query invocation shares one
allowance; do not compare directly with the I/O driver's separate stages):

| Phase | Reductions |
| --- | ---: |
| Source binding loading | 27,477 |
| Query preparation | 3 |
| Query evaluation | 19,972,520 |
| Reconstruction attempt | 2 |

Operation labels: other18,337,837; lookup11; matching1,490,881;
unification0; recursive-request execution171,273. Source loading is approximately
0.14% of the evaluation allowance. This rules out loading dominating these
reduction counts; it does not attribute host time to individual functions.
High cumulative allocation with low peak residency and about 1.5% GC time
suggests investigating repeated transient work, not retained-heap growth first.
The coarse `other` bucket still dominates: native function-level allocation/time
profiling or measured subdivision is the next useful instrumentation, not a
speculative grammar rewrite, theorem cache or editor visualization.

The self-parser has **not** been fixed. A stopped report with unavailable reusable
source at the existing nonempty-program checkpoint boundary is not completed
parsing; required acceptance stays red. General inverse/computed-key grouping and
broader declaration/module/nominal source checkpoints are unchanged. No Exfol
application logic or new language primitive was added by the profiler.

## Maintenance and next slices

The extra observer layer centralizes nonrollback data rather than requiring every
semantic State.put/catch site to preserve counters manually. Its necessary cost
was measured against the rejected per-tick instruction design. Shared
reconstruction actions prevent an instrumented semantic fork. Probe input/option
preparation still has a small ordinary/profile duplication; equivalence fixtures
guard it, and a small shared helper is a nonblocking follow-up if options expand.

Native GHC function-profile builds, attributed bindings, workload-comparison UI,
editor panels and profiled resume/aggregation across resumptions remain planned.
The user's Church-tail question was checked with bounded existing-binary probes;
it required no application/runtime repository changes. No commit, push or
publication was performed for this profiling milestone.

## Final integration checks

The bounded native suites passed 104 focused and 1,093 broader regressions.
The browser build passed 457 tests. The feedback acceptance suite still has its
four known declaration/module checkpoint reconstruction failures (74 cases);
these are required gaps, not newly accepted refusal behavior. The user-facing
`next-profile` launcher was exercised with RTS allocation statistics.
Documentation examples passed: 98 tried, zero errors or failures.

The standalone Nix `doctest` executable rejects the inherited heap-limit RTS
option. The developer command now invokes the existing Cabal documentation suite,
which is linked with `-rtsopts`, through the same bounded wrapper. This preserves
resource containment and uses the single checked-in doctest module list.

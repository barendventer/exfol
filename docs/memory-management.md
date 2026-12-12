# Memory management direction

This is provisional runtime guidance, not an implemented memory or latency
guarantee. Resolve the discussion contracts in the [roadmap](roadmap.md#memory-management-research-before-unrestricted-execution)
before implementing the unrestricted evaluator and its code emitter.

## Initial runtime model

Favor automatic garbage collection, immutable shared values and explicit
lifetimes for search contexts and transactions. Relations and symbolic
expressions can share substructures without copying whole tables or syntax
trees. Branch-local contexts can use persistent snapshots and changes rather
than duplicating every binding. Storage reuse is an optimization requiring proof
that aliases cannot observe it; this direction does not add programmer-visible
ownership or linear types.

Use a collected heap for values, contexts and continuations. Candidate roots
include active computations, retained alternatives, suspensions, exported values,
live checkpoints and driver-owned transaction state. Exact root and lifetime
rules remain discussion items. Contexts and caches can form implementation graphs
even where the language rejects cyclic unification values; an acyclic source
representation alone does not establish the suitability of reference counting.
Do not choose a collector or heap layout without measurements.

Unrestricted evaluation does not require leaving GHC's collector: the first
implementation may interpret computations in Haskell or emit code for a managed
runtime. A standalone native backend would need allocation/collection support,
including a precise convention for discovering live references in generated
frames and registers, and compatible foreign-call boundaries. Self-hosting does
not require immediately implementing the collector in Exfol or replacing all
external runtime code.

## Retention and release

- Capture only the complete dependency closure of a suspension, including hidden
  variables, correlations, constraints, resolved nominal effects and remaining
  obligations. A small result must not retain an unrelated module/session merely
  because it was constructed there. Preserve meaning before reducing captures.
- Sealing closes refinement scope and permits replacing solver machinery with
  the exported representation and necessary dependencies. The boundary is an
  opportunity to release storage, not proof that every object in the producer's
  context can be freed. Imported descriptions receive fresh logical contexts.
- Tail transitions should release obsolete execution frames. Live alternatives
  may still require continuations and captured state; tail position does not
  imply constant space for branching search.
- Keep checkpoints only while a computation can resume or roll back to them.
  Preserve the supplied root as the rollback floor. Commit/branch abandonment
  should release obsolete savepoints when no other retained branch needs them;
  releasing storage does not retract refinements in surviving contexts.
- Bound or explicitly evict caches. Cache membership must not determine nominal
  or semantic identity. Eviction of execution records must not authorize replay
  of resolved effects; retain necessary occurrence information with live work.
- Bound diagnostic provenance and stop internal elimination histories at module
  boundaries under the diagnostic policy. Caller-introduced refinements can still
  have caller diagnostics. Explanations must not keep discarded execution graphs
  alive unnecessarily or become semantic data.
- The runtime driver explicitly owns cleanup of file handles, staged operations
  and other external resources. Close/release them on the appropriate execution
  scope exit, branch abandonment, rollback or commitment. Do not depend on when
  garbage collection happens. Irreversible interactions still require the
  [driver's commitment contract](effects-and-self-hosting.md).

Garbage collection reclaims unreachable storage; it cannot reclaim live results,
retained alternatives or dependencies needed by a suspension. Keeping every
result or growing a materialized relation can require unbounded live memory.
Set semantics do not promise constant-space enumeration or duplicate elimination.
Resource limits and cancellation remain available and must never be reported as
proof of absence or divergence. A cooperative stop should retain reusable work
where supported; a hard kill need not produce a checkpoint.

## Systems programming suitability

Do not rule out systems applications, but do not promise suitability merely by
choosing a low-latency collector. Services, developer tools and data-processing
utilities are plausible targets. Kernels, interrupt handlers, hard real-time
tasks and severely constrained embedded targets need stronger evidence and may
remain outside a particular implementation's supported use cases.

Assess end-to-end resource behavior: allocation rate, live-heap size, relation
expansion, solver/search costs, scheduling, foreign calls and deterministic
external-resource cleanup, as well as collector pauses. Small pauses alone do
not bound request latency or provide worst-case completion guarantees. The
[Go collector guide](https://go.dev/doc/gc-guide) describes relevant CPU/memory
tradeoffs; the [Real-Time Specification for Java memory model](https://www.rtsj.org/specjavadoc/mem_overview-summary.html)
illustrates additional lifetime machinery used for real-time requirements.
These are precedents, not selected Exfol implementations.

Generated code may specialize determined computations and omit solver machinery
where it is unnecessary, provided relational inspection, reverse-solving and
reconstruction contracts remain available wherever required. Whether useful Exfol
programs admit sufficiently predictable compiled execution is an experimental
question. No new substructural feature or systems-language milestone is implied.

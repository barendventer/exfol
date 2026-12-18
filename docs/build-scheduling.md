# Resumable builds and module allowances

Status: accepted direction; scheduler, durable build checkpoints and per-module
allowances are planned, not implemented. The current Next implementation still
uses a shared source/query invocation allowance and supports only part of the
required checkpoint boundary. This plan does not claim those gaps are closed.

## Resource contract

A finite reduction quantum is a scheduling boundary, not a permanent cap on the
complexity of a build. A build driver may give unfinished work additional quanta,
reuse completed work, and resume a later invocation from intermediate artifacts.
Total build time may scale with module complexity and project size.

Keep three distinct controls:

- A work quantum limits one cooperative evaluator/solver invocation before yield.
- A module allowance limits automatic work spent on one module instance. Begin
  with driver configuration and defaults, not new Exfol syntax. Module-provided
  defaults, possibly parameter-dependent, are a later design point; computing an
  allowance must itself terminate or yield under a bounded policy.
- Invocation limits enforce the user's hard memory, time and optional cumulative
  work ceilings. Neither a module request nor a scheduler priority overrides them.

Exhaustion means incomplete work, never absence or a passed assertion. A
cooperative yield produces reified resumable work. Hard kills need not produce a
new checkpoint; retain the last committed artifact and report the interruption.
Do not promise transparent completion after every possible host failure.

Each core invocation must terminate. The first scheduler also stops within finite
module/invocation allowances. An explicitly selected driver may continue granting
quanta without a fixed overall reduction ceiling; that driver is not thereby a
terminating analyzer. Merely dividing infinite work into finite quanta proves no
termination claim for the whole build.

## Implementation order

1. Complete declaration/module/nominal checkpoint reconstruction and establish the
   identity/context boundary. Preserve partial results, independent siblings and
   already resolved allocations. The existing guard-ownership correction is a
   prerequisite for sound context transfer, not part of the scheduler algorithm.
2. Add a sequential fair scheduler over explicit resumable obligations. Give ready
   bindings/elements bounded turns, including unpopular work. Use reuse/dependency
   information to prioritize useful work without starvation. A suspended binding
   must not prevent unrelated ready bindings from progressing. Literal module and
   cloud shells can remain available while individual contents are pending; a
   computation whose shell is itself unknown still retains construction work.
3. Add independently accounted per-module-instance allowances through the driver.
   Exercise different allowances on different modules without a fixed project-wide
   reduction ceiling. Preserve shared dependency work and generative-instance
   separation; account actual shared execution without charging it as repeated
   evaluation for every dependent reference. Priority is scheduling, not refinement.
4. Persist versioned intermediate build artifacts and resume across process restarts.
   Serialize semantic work, joint contexts, dependencies, completed values and
   resolved nominal allocations. Do not persist private evaluator stacks as the
   component boundary. Artifacts may use internal identity encodings; this does not
   introduce UUID literals into Exfol inspection source.
5. Test scheduler behavior and per-module allowances before considering explicit
   fuel declarations or import/export override syntax. Parallel workers and a
   durable editor database follow the verified sequential/snapshot contract.

Steps may be delivered incrementally, with scheduler tests first using in-memory
reified snapshots. Persistence is a real completion gate, not satisfied by an
in-process opaque checkpoint alone. The module-checkpoint milestone includes both
fair scheduling and restartable artifacts; it does not require parallelism.

## Artifact validity and atomic publication

Begin with resumability for an unchanged source/dependency graph and compatible
engine/artifact format. Record the relevant input identities, dependency versions,
module-instance identity, evaluator/solver protocol version, and source scope
needed for nominal references. Invalidate incompatible artifacts rather than reuse
stale proof facts. This is build-cache validity, not a promise of stable constructor
identity across edited versions or portable cross-version program serialization.

Publish each artifact atomically. A reader sees a coherent old or new snapshot,
never half a context with half an extension. Preserve joint correlations, caller
conditions, branch-local constraints and whole-context import freshening. Only
combine refinements belonging to the same branch; different alternatives do not
become one intersected context. Work returned by specialists must obey the existing
root/checkpoint and monotonicity contracts.

Resumption must not replay resolved fresh allocations or external effects. Pure
builds do not execute program-defined I/O. Previously possible logical assignments
can be refuted by later constraints; they were not unconditional final answers.
Saved or reused evidence must carry its applicability context.

## Required acceptance

- A trivial binding and an independent module complete while an expensive sibling
  remains suspended. Literal clouds/modules retain their available contents.
- Ready obligations get fair turns; dependency weighting cannot starve a binding.
- Two module instances can receive different allowances. Increasing one allowance
  resumes its pending work without restarting completed dependencies.
- A completed shared dependency is reused; generative instances retain independent
  owned identities, while ordinary imports preserve dependency identity.
- Save, terminate the process, reload the artifact and resume. Compare meaning and
  canonical second reconstruction with an uninterrupted run, including captures,
  joint constraints, mixed alternatives and resolved nominal allocations.
- Changed source, dependencies, engine protocol or artifact version cannot silently
  reuse incompatible evidence. Interrupted publication retains the old snapshot.
- Exhausting a module allowance does not consume unrelated module allowances. Hard
  invocation limits still stop work and never produce semantic refutation.
- Remaining work is reified at component boundaries. Hard interruption is reported
  honestly, with the last valid artifact available; no fabricated suspension.

Use the self-parser, farmer acceptance cases and small independent-binding fixtures
as workloads. Keep search correctness separate from scheduling progress: a fair
scheduler does not by itself solve missing beta reduction or materialization.
Measure completed bindings, resumed/replayed work, fairness, retained source size,
heap, and total work across quanta. No import/export fuel syntax is introduced
until these experiments have been reviewed.

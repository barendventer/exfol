# Scheduling finite branching folds

This records an initial implementation decision and alternative proposals, not a
scheduling requirement of the standard. No scheduler implementation is added by
this document.
The core admits finite concrete alternatives, with unknown or infinite behavior
retained symbolically. That restriction does not require depth-first execution.

## Selected initial default: depth first

Use depth-first traversal with a stack of compact suspended alternative generators.
Produce results incrementally rather than materializing the entire frontier or all
answers. Preserve a joint context or checkpoint for each pending branch. Prefer
shared immutable data initially; do not copy complete growing contexts merely to
store a choice point. Total memory still depends on accumulator and context size.

This prioritizes predictable frontier memory and a simple auditable implementation.
It promises no fairness across branches. Mandatory conservative evaluation still
terminates under its work policy and returns faithful residual work at refusal or
resource boundaries. An explicitly unrestricted execution driver may remain stuck
on one branch; that is lack of progress, not proof of failure or exhaustion.

There is no automatic switch to interleaving merely because symbolic data is
encountered. Fair scheduling, memory-capped adaptation and iterative deepening
remain options to revisit after measured latency or workload needs justify them.
Do not add retry/recomputation machinery before its benefit warrants preserving
allocation identities and avoiding effect replay across restarts.

## Why interleave finite alternatives?

Even a finite branch can require much more computation than its siblings. A
symbolic residual can also block further progress without proving success or
failure. Fair interleaving can expose other results sooner and improve interactive
response without admitting an infinite concrete choice collection.

Depth-first traversal retains a small active frontier when each suspended sibling
can be represented compactly. Interleaving retains more partially explored paths,
so it may use substantially more memory. Finite branching can still produce an
exponentially large search tree. Neither policy has a universal linear total-space
guarantee once accumulators, constraints and suspended continuations are included.

## Candidate adaptive scheduler

Start with a depth-first or another inexpensive local policy. When a branch reaches
a recognized symbolic continuation or consumes its scheduling allowance, retain
that branch's expression and joint context, enqueue it, and give another runnable
branch an opportunity. A round-robin queue with bounded work slices is one possible
implementation. Fully determined cheap folds need not build a broad frontier.

A future alternative is fair scheduling from the outset. Revisit the selected
depth-first default using measured latency, memory use and solver cost rather than
the mere possibility of infinite generators. Encountering a symbolic expression may trigger
a scheduling change, not a change to its arithmetic or divergence interpretation.

The scheduler needs resumable bounded steps or cancellable tasks. Rotating a queue
does not prevent starvation if a single opaque solver call can run indefinitely.
The mandatory terminating core provides a completion guarantee for its own calls,
but potentially long calls may still need smaller steps for useful responsiveness.
Symbolic data must be recognized under an explicit execution protocol; arbitrary
quoted data is not automatically a runnable task.

## Preservation obligations

- Suspending a branch preserves its lexical scope, variable identities, constraints,
  already allocated outputs and resolved effects. It does not restart the original
  uninstantiated association when resumed.
- A paused or unsupported branch remains unresolved, not failed. Finite result
  prefixes are not complete enumeration.
- Progress on other branches does not discharge the paused branch's requirements
  or allow a conjunction to succeed without a jointly valid result.
- Fairness cannot manufacture new proof power. Unsupported continuations may remain
  paused until a suitable evaluator or additional constraints are available.
  Repeatedly retrying unchanged work must not create an unbounded mandatory loop.
- Switching strategy changes result order and time to discovery, not the relation,
  joint solution space, nominal identity or negative-query meaning. Scope-relative
  reconstruction and persistent execution limits remain intact.
- A scheduler reports its incomplete frontier at a bounded observation boundary;
  it must not materialize an infinite concrete generator behind that interface.

An adapting fold can use this scheduler without changing the fold's defining
relation. Its published guarantees should state which resumable steps receive
service, what resource limits apply and what happens when the frontier exceeds
available resources. Depth-first, fair and adaptive implementations can all comply
with the same language semantics.

## Library experiment: folds with explicit search policies

Implement several library-facing folds that differ in how they explore
nondeterministic accumulator alternatives. Candidate APIs are depth-first,
interleaved and bounded-recomputation variants. These are experimental names and
contracts, not additions to the standard's required recursion schemes or roadmap.

Compare scheduling variants using the same fold direction, algebra, input and
joint constraints. Left and right folds are different recursion schemes whose
results can differ for an arbitrary algebra; that distinction must not be
confused with scheduling the alternatives of one fold. A scheduling variant must
not drop valid alternatives, merge incompatible accumulators or weaken a
conjunction merely to reduce memory. First-result observations can differ because
enumeration order is not part of relational equality.

A pure relation definition cannot require a host evaluator to schedule its calls
fairly merely by using a different name. Library folds can instead construct
keyed symbolic requests carrying an explicit scheduling policy, or build resumable
search descriptions interpreted by a selected driver. The driver must support
that protocol before the policy has an execution guarantee. This follows the
ordinary separation between interpreter relations and evaluator mechanisms.

Use these experiments to discover the smallest useful guaranteed recursion and
observation interface. Candidates to evaluate include structural descent evidence,
one-step branch decomposition, resumable continuations, accumulator/context
checkpointing and finite symbolic reconstruction. Do not standardize all of them
before the experiments show which are necessary and independently useful.

Test complete finite answers for equivalence across policies while separately
measuring first-result latency, peak frontier/context memory and recomputation.
Include symbolic accumulators, correlated constraints, contradiction pruning,
multiple seeds and unsupported pending steps. Check that resumption preserves
variable identities and resolved allocations. A work limit reports residuals;
it does not convert a fair or depth-first fold into a different logical relation.

Depth-first remains the selected initial implementation default. The experiment
may motivate additional selectable folds or generic execution facilities without
requiring one universal search strategy in the language standard.

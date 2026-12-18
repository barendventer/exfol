# Editor integration: concurrency, parallelism, and transactional storage

Status: proposal, recorded 2026-12-17. This document records design
requirements for the editor integration Barend wants, and the storage
semantics those requirements imply. It is not a description of current
behavior.

## Scheduling decision and staging

The accepted first step is sequential fair scheduling, per-module allowances and
versioned durable build checkpoints alongside the remaining module checkpoint work.
A quantum bounds an evaluator invocation; it is not a global permanent ceiling on
build complexity. Keep hard invocation limits independent. Implement allowances
through driver configuration before adding explicit import/export fueling syntax.
Test and review that scheduler first; parallel workers and editor storage follow.
See [the accepted scope and acceptance criteria](../docs/build-scheduling.md).
This does not imply that the current opaque checkpoint API supports persistence.

## Two separate problems

Editor integration needs both of the following, and they have different
soundness conditions. Conflating them produces designs that solve
neither.

1. **Concurrent and parallel evaluation.** Bindings evaluated in
   parallel; probes arriving while a solve is running; budget rounds
   across workers; work stealing when one binding's search tree is much
   larger than another's.
2. **Durable shared state with asynchronous writes.** Binding states,
   suspended computations, learned nogoods, and tabling results written
   asynchronously, read by the editor and by importers, without any
   reader observing a half-committed refinement.

## Why monotonicity helps

Exfol's semantics is unusually well suited to both problems:

- Refinements are monotone within a correlated branch: evaluation narrows
  its solution space, and discovery order must not change its meaning.
  Previously possible assignments may be refuted; provisional conditional
  results must retain their applicability context.
- Constraint sets are values. Parallel workers merge results by
  intersection rather than by locking mutable state. Intersection is
  commutative, associative, and idempotent, so the merge is CRDT-like:
  compatible same-branch refinements may reconcile afterward, and a conflict
  surfaces as refutation rather than corruption. Distinct alternative branches
  must not be merged by intersection.
- No state survives return. Unfinished work is reified as suspended
  bindings and residual constraint sets, which are exactly the units a
  scheduler suspends, resumes, and stores.
- Results are clouds: sets, order-insensitive. Parallel search with a
  shared nogood/tabling store finds solutions in timing-dependent
  order, and cloud semantics absorbs that without observable
  nondeterminism.

## Budget scheduling under concurrency

A single global evaluation budget spent depth-first on one binding
until nothing remains for the rest is a design bug (see
`beta-reduction-acceptance-criteria.md`, criterion 8). The scheduler
must:

- iteratively deepen a module in rounds across bindings, giving every
  unresolved binding a quantum before any binding gets a larger one;
- focus effort on commonly reused bindings, whose results unblock many
  dependents and are shared rather than recomputed;
- suspend and resume individual bindings, so budget exhaustion
  suspends bindings, never the whole module, and raising the budget
  resumes from suspended state rather than restarting;
- age waiting bindings so reuse-weighted priority cannot starve an
  unpopular binding indefinitely.

Under parallelism these requirements extend naturally: quanta are
allocated across workers, and a binding's suspended state must be
resumable by a different worker than the one that suspended it. That
resumability is what makes the storage layer below necessary rather
than optional.

## Transactional storage

Asynchronous writes must be sound: a reader -- the editor displaying a
binding's state, an importer seeing a module's frozen constraints --
never observes a half-committed refinement.

The transaction boundary is the one the semantics already provides: a
binding's suspended state, or a module's frozen export. Commit
atomically replaces one reified state with a more refined one. Readers
see the old snapshot or the new one, never a mixture. This is MVCC,
and it is the frozen-context semantics of module boundaries applied to
storage.

### Idempotency is a semantic requirement

Monotonicity makes idempotency a guarantee Exfol must provide to be
faithful to its own semantics, for refinement writes. If a write means
"intersect this constraint set with the current state," applying it
twice is necessarily the same as applying it once:

```text
(S and C) and C = S and C
```

(intersection written out to avoid notation the language does not
have). If replaying the same refinement changed the meaning -- narrowed
a domain further, refuted something previously satisfiable, invalidated
a previously returned value -- the implementation would not be
faithful to the semantics. Idempotency of refinement is therefore not
an extra feature; it is a consequence the implementation must preserve,
and it is what makes asynchronous write retries safe.

The qualification is identity and side effects. A write that allocates
a fresh symbol, performs IO, consumes budget, emits diagnostics, or
records a timestamp is not idempotent merely because the constraint
refinement is. Replaying it could create a second symbol or repeat the
effect. Those operations need stable transaction identities and
deduplication, or an explicit distinction between replaying the same
write and performing a new write with the same contents. A
transactional store must make allocation and external effects
idempotent under replay, or the implementation exposes distinctions
the semantics does not recognize.

### Choice of store

- **SQLite** is probably sufficient for a single-user editor: embedded,
  transactional, and WAL mode allows concurrent readers with one
  writer. Asynchronous writes queue through the single writer, which
  serializes commits for free. No server to administer.
- **MySQL or Postgres** becomes necessary only with multiple processes
  or machines writing concurrently -- editor plus coding agents plus a
  playground server, for example. That also inherits operational weight
  and a second semantics to keep consistent with Exfol's.
- **Implementing the store in Exfol** fits represent-and-delegate: the
  program emits transaction descriptions as values and a specialist
  interprets them. The bootstrapping risk is real -- the editor needs
  the store before the language is fast enough to run it -- so a
  host-implemented store behind an Exfol-level transaction interface is
  the pragmatic order.

## IO boundary

The language server should not perform IO defined by the program being
edited. Evaluating a module in the editor must not execute arbitrary
effects from that module: it would make merely opening a file an
action with side effects, and it would make editor state depend on
whatever the program chooses to do.

Program-defined IO belongs, if anywhere, on an abstract machine: a
separate, explicitly invoked execution environment where IO
descriptions (symbolic expressions, per represent-and-delegate) are
interpreted under the user's control, with its own transactional
boundaries. The language server consumes values, constraint sets,
suspensions, and diagnostics; it does not interpret effects.

## Acceptance criteria

- A trivial binding solves and displays while an expensive sibling
  binding remains suspended; neither blocks the editor.
- A suspended binding resumes on a different worker, and after an
  editor restart, from its stored state, without recomputation from
  scratch.
- Replaying any committed refinement write, any number of times, in
  any order relative to other refinement writes, yields the same final
  state.
- Replaying a write that allocated fresh symbols does not allocate new
  ones.
- No reader observes a partially committed binding or module state.
- Opening and editing a module performs no IO defined by that module.
- Parallel and sequential evaluation of the same module produce the
  same clouds of solutions, though not necessarily in the same order
  of discovery.

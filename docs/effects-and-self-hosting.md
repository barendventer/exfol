# Effects and eventual self-hosting

Accepted general direction: describe effects explicitly
as inspectable symbolic requests, and execute them through a selected handler.
A response is supplied to a continuation, which may itself be a relation.
Construction, inspection, composition, converse and source reconstruction must
not execute described effects. Converse reverses associations, not real-world
history or an already performed interaction.

## Solver/evaluator and runtime-driver boundary

Solvers and evaluators transform symbolic effect descriptions; only an explicitly
selected runtime driver realizes I/O through its handlers. Forward evaluation,
backward solving, narrowing and unrestricted reduction do not themselves grant
authority to perform the described external actions. Reversing a relation over
requests is not undoing an interaction. An unrestricted evaluator may diverge
without being an I/O executor.

Effect ordering, branch selection, transaction savepoints, commitment and reuse
of observations belong to the driver's explicit contract. They must not arise
accidentally from the order in which a solver visits alternatives or an evaluator
reduces terms. Components may gain solving/reduction capabilities or change their
strategy provided they preserve the selected semantics, solution spaces, sharing,
constraints and unresolved obligations. Mandatory components must still terminate.
More capable evaluation may resolve previously stopped work; it must not silently
change the meaning of driver-visible requests or replay completed interactions.

Stepping a request supplies its response as data to the remaining computation.
That information may justify further branch-local refinement, without reopening
a sealed dependency context or changing sibling branches. An observation is about
that particular execution occurrence: retaining a file-read response does not
authorize silently rereading the file or assuming future reads return the same
contents. The driver retains execution history separately from the pure request
description. Equal request descriptions can occur in distinct executions; their
structural equality is not a rule to execute them only once.

Subsequent failure may discard simulated or buffered changes under a transaction
policy. It cannot undo an already performed irreversible operation. Such an
operation needs a driver-defined commitment boundary or an explicit policy that
allows effects from subsequently failed branches to remain observable. The solver
need not implement rollback of external effects because it never realizes them.
The complete branching/transaction policy remains future work; the existing narrow
drivers implement only their documented subset.

## Requests, handlers and self-hosting

Use explicit requests/handlers as the core protocol. Stream transformers can be
library interfaces for pipelines and interactive programs. State-passing relations
can describe pure transitions `[state,input] => [state',output]`. Side effects
occur at the external handler boundary. Program synthesis may eventually search
for handlers or programs, but is not the foundation of effect execution.

A first external runner should require one determined request at each interaction
step. Multivalued continuations do not implicitly execute every branch's effects;
search/branching runners need explicit policies. Begin with a pure simulated-state
handler, then interactive text I/O. Keep declaration-time `new` as the existing
narrow construction effect; execution-time randomness/freshness should be explicit
requests. Existing effect occurrence identity and no-replay rules remain binding.

Separate constructing a program, analyzing it with terminating handlers/solvers,
and running it with a selected execution policy. Unrestricted execution may
diverge without being logically unsound. Speculative or unsound evaluator results
must not silently certify mandatory static checks; their trust policy remains to
be designed. A narrow next-iteration [terminal I/O prototype](terminal-io.md) now supplies
native and simulated handlers. It does not implement the final transactional
branching policy or the general family evaluator.

Eventual self-hosting is a goal. Keep a small documented runtime substrate for
allocation, storage, external I/O and driving evaluator steps. Language operations
such as arithmetic, strings, parsing, normalization and solving should have
independent specifications and eventually Exfol implementations over that
substrate. Host implementations are replaceable accelerators, not the sole
semantic definitions. Compare accelerated and Exfol implementations with the same
behavioral tests; do not silently inherit host overflow, division or Unicode rules.
Self-hosting may proceed in stages while the original runtime still drives Exfol
implementations of the parser, evaluator and language library. This does not
require reimplementing GHC or removing all external runtime code.

The [memory-management direction](memory-management.md) records automatic
collection, immutable sharing, retention boundaries and explicit driver-owned
resource cleanup. Root/capture, branch-lifetime and space-testing contracts are
discussion prerequisites for unrestricted evaluation and code emission, rather
than a requirement to replace GHC's collector first.

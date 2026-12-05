# Effects and eventual self-hosting

Accepted general direction: describe effects explicitly
as inspectable symbolic requests, and execute them through a selected handler.
A response is supplied to a continuation, which may itself be a relation.
Construction, inspection, composition, converse and source reconstruction must
not execute described effects. Converse reverses associations, not real-world
history or an already performed interaction.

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

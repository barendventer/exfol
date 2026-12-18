# Farmer-puzzle examples: source review and acceptance

The originals in `user_inputs/farmerpuzzle.exfol` and
`user_inputs/farmerpuzzle_optimization_pass.exfol` remain unchanged. Corrected,
self-contained examples are `examples/next/farmer-actions.exfol` and
`examples/next/farmer-crossings.exfol`. These use the current strict application
semantics; changing argument strictness remains a separate design decision.

## Source findings

- The action example checked predators on both shores, rejecting encounters
  supervised by the farmer. Safety concerns only the unattended shore.
- The action search applied a transition twice: its frontier had already computed
  the next map before the recursive request interpreted that step again.
- Eight units of action fuel cannot cover a shortest solution: seven crossings,
  five loads and five unloads require seventeen actions. The crossing model
  deliberately combines those operations and needs only seven units.
- The crossing example changed the cargo's bank without requiring that farmer
  and cargo start together. Safety of the resulting state alone cannot exclude
  teleportation.
- Its unrestricted cargo branch overlapped the solo farmer branch. Under cloud
  semantics this adds alternatives rather than overriding a branch; a guard on
  the solo branch cannot constrain the overlapping branch.
- The optimized search referenced `mapsSeen` without consistently introducing or
  passing it; its entry tuple had three fields while the rule required four.
  Its out-of-fuel association was outside the `solve` entry and used inconsistent
  names. The corrected search instead uses one explicit two-field state
  `(map, fuel)`; visited-state optimization is deferred, not simulated in Haskell.
- The original action goal leaves the farmer state unconstrained through a
  logical variable. The corrected goals explicitly require farmer west, every
  cargo west, and an empty boat in the action model. This strengthens the stated
  goal; it is not evidence that a logical-variable goal cannot match.
- Update overlays can conceal failed updates by retaining old fields. Testing
  only that a diff is nonempty does not establish that every intended field was
  produced. Corrected transitions rebuild all fields through strict curried
  constructors. Missing-field regressions protect against partial updates.
- Ordinary curried `else` cannot recover an argument that produces no values
  under current strict application. The corrected examples express alternative
  branches directly in clouds and guard them; they do not add host control flow.

The contributed examples also request potentially expensive work at top level.
Corrected `solution fuel` and `witness {}` are callable entry points so ordinary
module loading does not initiate their searches or replay their journeys.

## Example interfaces

Both examples expose `startingMap`, `desiredState`, `allowedMap`, `witness`,
`solution`, and `hasSolution`. Paths are nested pairs `(step, remainingPath)`
ending in `{}`. Each recursive call consumes one Peano successor, so finite fuel
bounds recursion depth; finite move clouds bound branching. Search can still be
expensive. Resource exhaustion does not prove absence; cooperative stopped work
remains suspension, while a hard timeout or OOM need not yield a reusable result.

The crossing example exposes `interpretMove move map` and `validMovesFor map`.
Use `"farmer"` for a solo crossing. The action example exposes `interpretStep
step map`, with `["load", cargo]`, `["move", direction]`, and `["unload"]`.
`Rec` is the existing bootstrap symbolic-machine protocol; no puzzle-specific
primitive or host search has been introduced.

## Acceptance and validation

`next-farmer-tests` parses both sources and checks concrete observations using the
shared Next probe. Expected data and fixed witness calls are supplied by Haskell;
transition interpretation, constraints, recursive search and path construction
are entirely Exfol. Fixed witness serialization in the harness is not a search.
Tests cover invalid moves, remote cargo, missing fields, attended/unattended
predators, published witnesses, a reverse journey, and sufficient/insufficient
search fuel. Stopped work remains a genuine failing acceptance case, not a
successful empty answer or a pending test.

Run with:

```sh
./scripts/dev agent-check farmer -- cabal test -j1 next-farmer-tests --offline \
  --test-wrapper=./scripts/test-bounded --test-show-details=direct
```

Independent source and harness reviews checked both witness sequences, exact
goal states, state arities, field reconstruction, fuel descent, unordered-value
comparison and subprocess containment. An additional regression ensures validSteps
is six concrete arrays: spreading inside an array field produces a multivalued
field, not a cloud of whole arrays. This mistake was caught while preparing the
new examples; the contributed original already used collect for this purpose.

Final bounded run: **31/35 pass**, no compiler warnings or resource exhaustion:
`.agent-logs/farmer-acceptance-final-2b45uamz/output.log`. Both complete witnesses,
the fourteen-crossing reverse journey, safety/co-location/malformed-field checks,
zero-fuel base cases and six-crossing insufficiency pass. Four real acceptance gaps
return stopped work: initial legal crossing-relation materialization, seven-crossing
search, seventeen-action search, and proving sixteen-action insufficiency. The
performance targets in `contrib/search-pruning-proposal.md` remain unmeasured goals.

Each probe allows 100,000 reduction steps. Costly search/materialization cases run
in isolated child processes through scripts/test-bounded with a ten-second wall
limit and existing 256 MiB GHC heap / 768 MiB aggregate cap. Failure text is bounded.
An earlier in-process materialization run hit the heap limit; containment was not
relaxed, and the final run completes sibling checks independently. The outer suite
still has its ordinary 120-second bound. Resource limits never prove absence.

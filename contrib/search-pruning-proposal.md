# Search pruning: a proposal

Status: proposal, recorded 2026-12-17. This document organizes general
techniques from logic programming and solution search that could prune
unproductive branches in Exfol's evaluator/solver, with example
expressions each technique should optimize. The examples double as
profiling criteria: each states a measurable expectation, so an
implementation can be checked against them rather than against vague
impressions of speed.

The organizing claim: the mechanisms are general, and most
application-specific knowledge can be supplied declaratively as
constraints and invariants rather than as hand-programmed search code.
The solver's job is to exploit whatever pruning knowledge is present in
the constraint set. The programmer's job is to state true things about
the problem.

None of these techniques removes the exponential worst case. They move
the boundary of what is feasible.

## Profiling conventions

For each example, record at minimum:

- reduction steps to first solution and to all solutions;
- number of search branches explored and pruned;
- size of any residual/suspended term produced;
- peak heap, where available;
- whether the result is a value, a refutation, or a suspension.

An optimization counts as working on an example when it improves the
relevant measure without changing the result. Result preservation is
not optional: pruning must never remove a solution, only branches that
cannot contain one.

## Benchmark targets: farmer-puzzle `solution`

Wall-clock targets, cold module solve including parsing, on the
developer's desktop. Record reduction steps alongside wall-clock as the
machine-independent companion measure.

- **Ordinary probes** (single expressions, trivial bindings):
  effectively instant, tens of milliseconds at most. This is the
  budget for anything evaluated continuously while editing.
- **Crossings-only formulation**, first solution: under **50ms**.
  Branching is roughly 2--4 at depth 7, a few hundred paths at most,
  so this should be comfortably reachable once beta reduction and
  finite-domain materialization work.
- **Action-level formulation** (full six-step vocabulary, depth 17),
  first solution: under **300ms**. This presumably requires
  tabling/visited-state detection, since the reachable state space is
  small and path multiplicity is the explosion. 300ms is perceptible
  but acceptable for an explicit solve action; it would be too slow
  for continuous evaluation.

Enumerating all solutions, or proving optimality of the shortest, are
separate benchmarks and are not covered by the targets above. If the
action-level version lands far under 300ms once tabling exists,
tighten the target: a goal already beaten by an order of magnitude
stops catching regressions.

## 1. Constraint propagation and finite-domain materialization

Every refinement immediately propagates to everything sharing the
variable. A branch dies as soon as any domain empties, rather than when
the contradiction is finally demanded. When a constraint gives a
variable a finite extension, the variable materializes into that finite
cloud of possibilities and each is checked concretely.

Example (farmer puzzle step vocabulary):

```text
collect stepTaken from {
  inCloud validSteps ?stepTaken;
  interpretStep stepTaken startingMap;
}
```

`validSteps` is a completely extensional cloud of six tuples, so
`stepTaken` has a six-element domain. Propagation should enumerate the
six concrete steps, evaluate `interpretStep` on each, and collect the
three that succeed from `startingMap`.

Profiling criterion: the result is a concrete cloud of three steps, not
a stopped residual carrying the whole unfolded collect. Reduction
steps should be comparable to evaluating `interpretStep` six times by
hand. A residual mentioning `load`, `unload`, `move`, `inCloud`, `eq`,
`subCloudOf`, and `overlay` unfolded inline is the failure signature
this criterion exists to catch.

Related example (partial application):

```text
interpretStep ["load", "goat"]
```

Profiling criterion: the residual relation carries no unevaluated
`inCloud cargoTypes "goat"` constraint and no unfolded definition
bodies for constraints the concrete argument already settles. See
`beta-reduction-acceptance-criteria.md`, criterion 4.

## 2. Tabling and visited-state detection

Cache subgoals and their answers. A repeated or looping subgoal reuses
the cached result instead of re-searching. This is SLG resolution in
logic programming; a visited set is the manual, problem-specific
version.

Example (farmer puzzle reachable states):

```text
smo = ?map => interpretStep ...validSteps map;
smo (smo (smo (smo startingMap)))
```

Four nestings already revisit states through load/unload cycles. The
reachable state space is small (well under a hundred maps); path
multiplicity is what explodes.

Profiling criterion: extending the nesting depth increases work in
proportion to newly reached states, not in proportion to paths. A
repeated map is recognized as visited and its successors are reused,
so total distinct states explored stays bounded by the reachable state
space even as depth grows. The same criterion applies to the `Rec`
solver form: a `Rec.call("solve")` request with a previously seen map
must not re-explore that subtree.

## 3. Nogood learning

When a branch fails, record why: the minimal set of choices that
jointly refute. Any later branch containing that combination is pruned
without re-deriving the failure. This is the mechanism behind
CDCL-style SAT solving.

In Exfol a nogood is another constraint set, which fits the design:
learned constraints are values, they are monotone, and they can persist
across suspensions and budget rounds.

Example (farmer puzzle empty shuttling):

```text
-- After the goat crosses, empty crossings in both directions
-- revisit the same maps forever without creating a conflict
-- for allowedMap to reject.
```

The first time an empty round trip returns to a previously seen map,
the combination of choices producing it is a nogood for the remaining
search.

Profiling criterion: the empty-shuttle loop is cut after its first
occurrence, not rediscovered at every depth. More generally, on a
constraint problem with repeated structure (for example the
knights-and-knaves tuple, `solve(free, free, free)`), a refuted partial
assignment is never retried under a different ordering of the remaining
choices. Measure branches explored with learning enabled versus
disabled on the same problem; the learned version should explore
strictly fewer, with identical solutions.

## 4. Subsumption and dominance

If one partial state is at least as constrained as another in every
respect that matters, the weaker state need not be explored. Answer
subsumption in tabling systems is the general form.

Example (collecting solution paths):

```text
collect ?path from { isValidPath path; }
```

If two partial paths reach the same map and one is a prefix-extension
of the other with no additional progress, the longer one is dominated
for the purpose of finding a shortest solution.

Profiling criterion: when collecting shortest solutions, dominated
partial states are discarded at generation time rather than carried to
completion and filtered afterward. Measure peak number of live partial
states; it should track the number of non-dominated states, not the
number of paths.

## 5. Symmetry breaking

Interchangeable values and fresh symbols generate factorially many
equivalent branches. Detecting interchangeability, or imposing an
ordering on symmetric choices, removes the duplicates.

Example:

```text
collect (?a, ?b) from {
  inCloud {"wolf"; "goat"; "cabbage"} ?a;
  inCloud {"wolf"; "goat"; "cabbage"} ?b;
  not (eq a b);
}
```

Ordered pairs give six results; if the consumer treats the pair as an
unordered selection, half of those are symmetric duplicates.

Profiling criterion: where the program states or implies that order
does not matter, the solver explores one representative per symmetry
class. Measure branches explored against the number of symmetry
classes, not the number of permutations. Fresh symbols that are
interchangeable in a constraint set should likewise not multiply the
search.

## 6. Branch ordering

Choose the most constrained variable next (fail-first), so contradictions
surface early. Value ordering -- trying the most promising value first
-- is where domain knowledge begins to matter and is not fully general.

Example (static constraint satisfaction):

```text
collect (?x, ?y, ?z) from {
  inCloud {"knight"; "knave"} ?x;
  inCloud {"knight"; "knave"} ?y;
  inCloud {"knight"; "knave"} ?z;
  -- clue constraints over x, y, z
}
```

Profiling criterion: variables are assigned in order of smallest
remaining domain after propagation, not in source order. On a problem
where one variable is heavily constrained and others are not, branches
explored should be close to the heavily constrained variable's domain
size, not the product of all domains. Fail-first ordering is general;
any value-ordering heuristic beyond that should be supplied
declaratively by the program, not baked into the solver.

## 7. Static analysis: modes, determinism, groundness

Abstract interpretation can prove before search that a branch cannot
succeed, or that a relation is deterministic given its inputs and need
not branch at all. Mercury's mode and determinism system is the
existence proof that this is practical in a logic language.

Examples:

```text
converse and
load "goat" startingMap
eq "goat" "goat"
```

Each is deterministic given concrete inputs: no branching, no search,
no suspension should occur.

Profiling criterion: deterministic applications to concrete arguments
evaluate in reduction steps comparable to direct substitution, produce
concrete values, and never appear in a residual. A static analysis
should additionally flag bindings that are provably always refuted --
the diagnostics-as-type-checking use -- without running the search.

## What remains application-specific

- **Distance-to-goal heuristics** (A*-style estimates, value ordering):
  no general analysis knows that moving the goat first is promising.
- **Problem invariants and dominance criteria**: "empty westbound
  crossings are never useful" is a fact about the farmer puzzle.
- **Reformulation**: crossing macro-steps instead of action steps
  changed the exponent's base. That was insight, not analysis.

Each of these is expressed as constraints, guards, or relation
definitions in the program. The solver exploits them through the
general mechanisms above; it does not need problem-specific code.

## Demand-guided evaluation and argument strictness

Retain strictness with respect to argument absence, but do not equate it with
an eager scheduling policy. Evaluate useful constraints early, share results,
and defer expensive argument work while carrying its existence obligation.
Only proved absence eliminates a strict application; suspension does not.
Full enumeration is unnecessary when an existence proof and retained joint
context suffice for the demanded observation.

The application decision is open until workflow builder implementation begins.
An infallible parameter expression and non-strict default application are leading
candidates; two pipeline forms remain an alternative. Workflow builders and
symbolic programs are planned independently. These optimization targets currently
assume strict application, not a final semantic commitment. It can avoid
searches for unused arguments entirely, whereas strict semantics must at least
establish their existence. Strictness can instead expose useful early refutations.
Compare these costs on representative programs before treating either as faster.
See [decision and alternatives](../docs/spec/application-and-construction.md#pipeline-decision-and-alternatives).

## Suggested order of work

1. Beta reduction and finite-domain materialization (section 1).
   Without propagation, every other mechanism is starved of the
   refinements it needs to prune with. See
   `beta-reduction-acceptance-criteria.md`.
2. Tabling / visited-state detection (section 2).
3. Nogood learning (section 3), since constraint sets as values make
   learned nogoods natural to represent and persist.
4. Subsumption, symmetry breaking, and branch ordering (sections
   4--6) as the search core stabilizes.
5. Static determinism/mode analysis (section 7), once evaluator
   behavior is stable enough to analyze.

# Symbolic recursion and an Exfol-defined fold

The fold algorithm is an ordinary relation in
[examples/inductive-lists.exfol](../examples/inductive-lists.exfol). There is no
`foldList` primitive, reserved name, dedicated AST node or Haskell list traversal.
The relation observes a visitor node by requesting application to identity,
then dispatches on the constructor payload. Its nil row returns quoted base data;
its cons row constructs an application of the step to the head and a symbolic
self request on the tail. Calling this relation alone returns inspectable request
data. No recursive definition is executed by constructing or matching that data.

## Optional generic reduction

The experimental expression forms are:

```text
reduce([applicationTag, selfTag, literalTag, program, input])
reduce([applicationTag, selfTag, literalTag, expression])
```

The driver is currently an expression operation, not a first-class primitive
relation. Parameterized `reduce` calls inside association templates are not yet
implemented; programs build request data and the outer driver selects reduction.

The tags are supplied distinct determined values, normally fresh module tags.
The evaluator recognizes these selected symbols through an explicit protocol;
no special meaning is attached to a builder's name. Builders remain ordinary
relations that construct tuples:

```text
[applicationTag, targetRelation, argumentExpression]
[selfTag, argumentExpression]
[literalTag, value]
```

The first form starts a recursion scheme with `program` as self and the stored
representation size of `input` as the initial self bound. The second normalizes
already constructed expression data, including saved requests. Without a scheme,
a raw self request remains explicitly unbound. Helper applications do not change
the scheme's self target. Relation values are opaque data to expression traversal;
ordinary tuples are traversed as expression structure. Quote protects data from
being interpreted as active requests, including data shaped like an application.

Reduction is optional. The core is obligated to terminate, not to discharge every
request. A non-decreasing self call, exhausted application allowance, or undecided
lookup leaves ordinary successful request data. This is not a claim that the
represented lookup succeeds or fails. A proved lookup failure has no outputs;
a returned empty relation is a successful value. Output-only variables and joint
contexts remain symbolic solution spaces rather than selected witnesses.
Unresolved reducer configuration or unproved joint obligations may still retain
ordinary stopped evaluator work because a value has not been established.

The reducer conservatively declines targets with output-only rule locals before
running lookup, so refused requests cannot discard allocated output identities
or freshen them on later reduction. Ordinary evaluator calls retain their existing
output-only behavior. This restriction does not exclude those relations as values.

No specialized normalization assertions are added. Bare `assert` still compares
stored representations of evaluated alternatives.

## Terminating policy and saved requests

Each interpreted application consumes one of 128 call-expansion levels. Recursive
traversal of argument expressions also decreases that allowance before expanding
calls. Tuple traversal descends finite syntax; newly generated syntax is visited
only after a call consumes allowance. Finite branch products can be expensive,
but do not introduce unbounded search. Even recursion expressed entirely through
application requests, without a self symbol, is therefore bounded.

Self reduction additionally requires a strictly smaller stored argument size.
Size traverses finite tuple, relation, guard and capture representations using
unbounded integers; it never executes a represented call. Each accepted self call
sets the next bound to the new argument size. This is a conservative certificate,
not a complete termination prover or list validity predicate. Calls may remain
symbolic even when another evaluator could safely finish them.

Refused requests carry their target/scope and saved limits as ordinary data:

```text
[applicationTag, targetExpression, argumentExpression, remainingDepth, scope]
[selfTag, argumentExpression, remainingDepth, scope]
scope = [] or [selfRelation, argumentSizeBound]
```

Saved depth is intersected with the current allowance; reconstruction never resets
it or the saved self bound. Already normalized data is quoted inside held parents
so a later reduction cannot reinterpret it as an active expression. Unfinished
arguments prevent dependent calls from running. These representations preserve
resolved effects, free-variable identity, branch correlations and source round
trips; diagnostic information is not part of the request data.

## What the example establishes

Ordinary visitor-encoded lists can support an Exfol-defined fold description and
selected terminating execution. The host's only responsibilities here are the
generic application/self/quote protocol and its reduction policy; it knows no
nil/cons tags, list shape or fold algebra. Malformed concrete list payloads fail
because the Exfol relation has no applicable association. Unknown observations
remain requests that another relation can match or another evaluator can process.
The algebra can refine an unresolved head or return multiple results.

[Branching tree folds](../examples/inductive-trees.exfol) also use this generic
protocol, with separate self requests for each child. Tests cover both reduction
and reconstruction with an unresolved child. Richer decrease proofs, declaration
sugar and incremental result collection remain follow-up work. This is not a general induction theorem prover,
and the list example does not establish finiteness of arbitrary result sets.
The generic reducer remains a prototype host driver whose protocol is specified
independently of GHC, consistent with eventual self-hosted evaluators.

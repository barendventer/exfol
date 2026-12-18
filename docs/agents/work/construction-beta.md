# Bounded literal construction beta reduction

## Scope and owners

Runtime author: beta_slice, sole writer of `src/Exfol/Next/Evaluation.hs` during
implementation. Coordinator owns tests, validation and integration. Independent
review: ownership_conformance. Current application semantics remain strict.

This is a finite first construction-normalization slice, not completion of the
nested-binder beta milestone or adoption of non-strict evaluation. Guard ownership
has a separate [source audit and implementation gate](guard-ownership-audit.md).

## Implemented boundary

Both existing parameterized-rule construction paths use `constructRule`.
Normalization accepts an immediate application whose input is one simple parameter,
whose argument is an inert literal, and whose body is built from literals and
references to that parameter. Literal constructors are numbers, text, clouds and
associations, recursively. They each denote one existing value, including the
successful empty cloud. Multiple returns and absence are not treated as literal
arguments.

The traversal operates within stored input pattern structure. It commits a result
only when the original outer formal list is nonempty, the exact ordered list is
unchanged and the result still constructs a parameterized rule. Preserving this
category prevents a parameterless rule with a deferred `new` output from becoming
an eagerly constructed row. It also avoids moving a binder across a nested scope.
The same helper covers whole-association guarded rule construction.

For example:

```exfol
((?outer, ((?x => (x,x)) 5)) => outer)
```

constructs the same normalized relation as:

```exfol
((?outer, (5,5)) => outer)
```

Substitution reuses the immutable literal argument tree. Since the admitted
argument contains no logical variables, suspended work or allocation, repeated
references cannot create independent searches or replay an effect. No caller or
captured context is freshened. This kernel is compatible with a later demand-driven
application strategy because argument existence is already established.

Unsupported redexes remain intact. In particular, guards, complete-product sharing,
other calls, nested introductions, captures, `free`, `new`, imports, declarations
and quotations are not admitted as substitution bodies/arguments by this slice.
This is an implementation boundary, not a semantic prohibition on reducing them.

## Termination and reconstruction

The finite traversal charges the existing work budget for visited pattern,
eligibility and substitution nodes. A replacement is not recursively reconsidered.
No invocation limit is raised, unchanged stopped work is not retried and specialist
request data is not interpreted. Literal expansion shares the immutable argument
rather than physically copying an independent computation.

Tests compare reconstructed construction results with independently written normal
forms, apply both the original and reconstructed relation, and require stable second
reconstruction. Separate nominal counter tests require no allocation during rule
inspection and independent allocation in actual calls. A parameterless-rule case
checks that reconstruction does not accidentally change allocation timing.

## Evidence and remaining work

Final focused validation:
`.agent-logs/literal-beta-focused-final-fbcz422g/output.log`, 9/9 passing checks,
including literal identity and an association-valued argument. Independent
conformance review approves the source, tests, termination and maintenance boundary.

Broader frozen source validation:
`.agent-logs/literal-beta-conformance-hpvuqs2v/output.log`:

| Suite | Result |
| --- | --- |
| Core/parser | 657/657 |
| Callable acceptance | 31/31 |
| Constraints | 90/97 |
| Modules | 57/69 |
| Nominal/I/O | 86/94 |
| Prelude | 637/642 |
| Probe | 81/82 |
| Residual | 39/49 |

The broad run preceded the final two test-only additions, which pass in the final
focused run above; the runtime source is unchanged between those runs.
No GHC warnings or resource exhaustion were reported. The three added nominal
checks pass; the eight previously recorded nominal failures remain. Other recorded
constraint/module/probe/residual failure names match the earlier evidence. The
Prelude's five failures are finite island materialization, two reconstructed
converse comparisons, the original nested-binder beta case and a newly separated
computed-input absence acceptance case. Broader parity remains incomplete.

The computed-input case is:

```exfol
f = (?outer, ((?ignored => 9) (...{}))) => outer;
```

Calling `f (7,9)` should prove absence, but currently suspends. Keep the ordinary
`NoOutputs` expectation as required acceptance. The normalizer rejects the
`Select` argument and leaves this syntax intact; independent review confirms that
the slice does not contract or discard that computation. The ordinary strict
unused-argument check passes separately; a suspension is not proof of absence.

The original `(((?q1 => ((q1 ?q2) => q2)) ?q0) => q0)` case still fails. Its
contraction changes which syntax the current `localNames` traversal treats as
outer versus nested binders. It needs preserved formal-owner metadata or a proved
ordinary-source encoding, not merely substitution of names or a printer rewrite.

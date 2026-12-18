# Unknown-callable narrowing and guard ownership

## Requirement and ownership

For `f=free;foo=f 5;`, f retains a callable obligation while lookup is stopped.
Its result foo may still be an atom. Incompatible refinements remove dependent
contributions without erasing independent bindings or cloud members. Stopped work
remains refinable and reconstructible.

Coordinator owns tests, documentation, builds and integration. The current bounded
positive-equation repair was authored by predicate_evidence and independently
reviewed by predicate_review. Reviewed slices may be committed and pushed;
unfinished acceptance requirements remain ordinary failing tests. One source
writer; freeze source during each validation run.

## Current representation and supported positive producer

`ContextualValue`, `Solved` and `Restricted` retain value-local joint conditions.
`CallInspection` separately transports independently required matching/callable
worlds. `MatchAttempt` distinguishes successful and refuted equations from a
fixed, structurally inapplicable correspondence. Guards localize their child
requirements; neutral wrappers must preserve that scope.

Successful logical/atomic leaf matching now has a bounded predicate-produced
requirement path. `unifyMatch` retains the existing match under its caller scope
for applicability and output availability. For two bare logical/inert leaves,
`isolatedLeafMatchWorlds` additionally unifies the original operands in an empty
environment. Those worlds become the independent equation requirement through
existing `addMatchRequirement`; they are not snapshots of the caller's solutions.
Supported leaves are logical variables, integers, strings and existing symbols.

For example:

```exfol
x=free;
y=free;
eq=?v=>v=>{};
argument=y:eq x 3:eq y 3;
required=eq x argument;
```

The independently required match contributes `x=y`, not `x=3,y=3`.
Thus `eq x 5:eq y 5` succeeds and `eq x 5:eq y 6` fails. Both `argument` and
`required` remain unavailable in the 5/5 world: their local availability conditions
were not discarded. Swapping the two arguments of the required equality preserves
these observations. Reflexivity does not impose an ambient assignment, while a
genuinely required `eq x 3` still restricts x to 3.

Existing immutable references suffice for this bounded inspected path.
`refineContexts` and `attach` retain the original logical payload, captured
references are preserved by `capturedValue`, and the returned curried equality
rule is not materialized into ground captures. A proposed additional operand
reference framework was rejected after tracing these actual paths; do not add one
without a concrete reference-loss case. Strict fallback application and arbitrary
materialization are not thereby certified as predicate-evidence producers.

Compound/nonleaf matching retains its existing requirement construction, and
failed-match behavior is unchanged. Negative conditions and other existing
`CallInspection` worlds are not all certified condition-only evidence. Do not
promote them into explicit guard ownership merely because this leaf producer is
now exact.

## Scope, allocation and termination

The existing scoped unification determines whether a match succeeds. Isolated
leaf worlds are computed once per successful match, then conjoined with each
existing alternative's required worlds separately. No cross-branch witnesses are
created. Only raw leaves reach the isolated solver: no captures, negative
restrictions, allocating computations or caller environments are imported.
The additional unification is finite and charged to the same mandatory budget;
it introduces no retry loop, scheduler or allowance increase.

The preceding allocation repair remains in place: construct operands once,
inspect actual callable allocation behavior, retain aggregate unknown/mixed
applications when splitting could replay allocation, and combine previews through
ordinary inspection composition. Existing allocation-counter checks remain
mandatory. No new external effect or nominal allocation is introduced here.

## Validation

Before the change, the minimal source above probed at `eq x 5:eq y 5` returned
`no_outputs`: `.agent-logs/predicate-facts-baseline-uemiiheo/output.log`.

Focused validation: `.agent-logs/predicate-leaf-focused-haunu9cp/output.log`,
15/15 passing tests. Coverage includes both argument orders, preserved local
availability, raw aliases, reflexivity, text-valued ambient assumptions, actual
literal requirements, semantic joint reconstruction and stable canonical source.

Broader frozen validation:
`.agent-logs/predicate-leaf-conformance-4o16xlcj/output.log`:

| Suite | Result |
| --- | --- |
| Core/parser | 657/657 |
| Callable acceptance | 31/31 |
| Constraints | 105/112 |
| Nominal/I/O | 86/94 |
| Modules | 57/69 |
| Residual | 39/49 |
| Probe | 81/82 |
| Prelude | 639/644 |

No GHC warnings or resource exhaustion. Failure-name comparison against
`.agent-logs/literal-beta-conformance-hpvuqs2v/output.log` found no added or resolved
failure names. These counts do not establish whole-sprint parity. Browser/editor
bundles were not rebuilt for this slice.

## Remaining guard ownership and broader beta work

Seven constraint acceptance failures remain: two disjunctive declarations, direct
callee guard activation, selected-member activation, reconstructed-member
activation, captured output-exclusion aliases and CLI output exclusion.

The [source audit](guard-ownership-audit.md) maps ownership loss in attachment,
parameter binding, captures and cloud construction. Snapshotting the callee's
joined context was rejected: it repaired output exclusions but incorrectly made
`((?v=>?ignored=>v) (99:not(f 5))) 0` refute the independent possibility
`f=(5=>7)`. The opposing locality tests remain passing and mandatory.

Next, carry exact produced evidence with the explicit guard's alternative through
names, identity wrappers, captures, row/cloud construction and ordinary source.
Only after its producer and consumer preserve that ownership may a successful
finite callee/member match activate it as an independent requirement. Do not
conjoin member conditions globally, infer ownership from source syntax at a call
site, or treat every existing required world as certified predicate evidence.
Negative evidence and general compound matching remain separate gaps.

[Literal construction beta](construction-beta.md) is independently implemented
and reviewed. The original nested-binder construction case still needs preserved
formal-owner scope across reduction; ordinary name substitution is insufficient.

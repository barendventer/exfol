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

Current unchanged-runtime boundary validation, including the new opposing
positive captured-argument checks:
`.agent-logs/guard-ownership-boundary-_qqq1i3s/output.log`: callable 31/31,
constraints 107/114, with the same seven inherited acceptance failures. The
coordinator's final focused check is
`.agent-logs/guard-positive-final-bcmdwpt5/output.log`, 4/4: three new boundary
tests and one existing case. This adds a passing erasure/sibling test after the
broad run, making 115 constraint examples in the final test source; that total
was not rerun broadly. No GHC warnings or
resource exhaustion were reported. These checks validate the existing runtime;
the ownership design below is not implemented or validated by them.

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

## Concrete positive ownership implementation gate

Runtime investigation by `guard_transport`, independently challenged by
`guard_conformance_new`, made no evaluator change. The next implementation must
preserve **support, exact positive facts, and their target contribution together**.
Adding facts beside the current aggregate `CallInspection [Value] Inspection`
does not meet that requirement: `combineInspection` and `matchedRequirements`
already flatten the correspondence between matching attempts and outputs.
`inspectionBranches` cannot recover it; it copies the aggregate worlds to every
split output. A cloud-only `knownValues` replacement cannot supply ownership.

The proposed concrete replacement is a finite branch representation, with names
illustrating the intended API rather than declaring implemented constructors:

```haskell
data PositiveEquation = PositiveEquation Value Value
data RequiredBranch = RequiredBranch Value [PositiveEquation] Inspection
--                         support, produced facts, this contribution
-- CallInspection carries [RequiredBranch], not worlds plus aggregate output.
-- Value gains OwnedGuard [PositiveEquation] Value for one conjunction.
```

The support is the existing required world, including its restrictions and
unresolved work. The equation list contains only facts produced by successful
`isolatedLeafMatchWorlds` matching of original logical/inert operands; reflexive
equations are neutral. It is not derived from support, the caller's environment,
source syntax, or arbitrary old call worlds. This distinction is necessary:
under local `x=3`, matching `x` against `x` and matching `x` against `3` have the
same successful scope but require different equations. The existing 15 positive
predicate tests exercise this distinction. General compound matching and
negative conditions remain uncertified; their existing support must survive.

The first deliverable should implement and review these changes together:

1. Retain the produced equation with its `MatchAttempt` and install the matching
   attempt's **own output contribution** into a `RequiredBranch` before
   `matchedRequirements`/`combineInspection` can flatten it. Refuted logical
   obligations still carry their empty support; fixed mismatches remain
   inapplicable. Alternative combination concatenates branches. Sequential
   composition admits supports jointly and conjoins equations only within each
   compatible branch product. `mapCallInspection`, `inspectSourceAlternatives`,
   and `attachInspection` must preserve that association, including stopped work.
   Do not use branch indices or parallel metadata maps.
2. In `inspectTailBare`'s explicit guard, consume this produced evidence **before**
   `reifyInspection` erases its origin. For each supported successful condition
   contribution, inspect the target under its admitted scope and place its
   equations on that target alternative as `OwnedGuard`. Keep ambient
   availability in existing scoped wrappers. The guard still evaluates its
   condition and target with current strictness and allocation ordering. An
   unsupported condition is not upgraded to certified evidence.
3. Make `attach` preserve this owner inside its newly attached scope rather than
   rebuilding solely from `bare value`. Parameter introduction must store the
   retained operand envelope while matching uses the stripped view. Capturing
   that parameter keeps the owner on the captured value; it must not become an
   owner of the newly constructed closure. Returning the parameter recovers its
   envelope. Row/cloud construction preserves child owners and each member's
   required contribution. Extend resolution, ID collection, renaming, materialize,
   inspection reification and stored/reconstructed work for the new constructor.
4. Activate only an applicable callee alternative's owner after a successful
   finite row/rule match. Conjoin its exact equations into that branch's required
   support. A fixed mismatch does not activate it; an unguarded cloud sibling
   remains independent. Do not infer ownership from the function operand's
   admitted scope or transfer an argument's owner onto a returned closure.
5. Render an owner as nested ordinary **positive** equality applications:
   `body:((left=>{}) right)` for each equation. Existing `sourceIn` for `Solved`
   uses double negation and is deliberately insufficient to regenerate this
   positive producer. Retain ordinary outer scope rendering separately. Preserve
   whole-context sharing and aliases when printing/freshening. The same distinction
   must survive `reifiedKnownValues`, `inspectionWork`, `sourceWork`, cloud/member
   reconstruction and imports, not only final `valueSource` output.

This is a gated implementation proposal, not runtime approval. In particular,
the branch representation must preserve existing single-execution behavior:
mapping a shared action over branches cannot replay an allocation or previously
resolved effect. The implementation owner must settle that operational detail
against existing allocation-counter tests before changing the combinators. Do
not introduce a partial constructor whose ownership is silently discarded by
unsupported traversals. Surviving unresolved dependencies require ordinary source;
proved-refuted contributions may disappear without retaining an owner.

Acceptance for this bounded positive slice: the existing 15 predicate tests and
31 callable tests; direct `g=(1=>7):eq x 3; required=g 1` activates `x=3`, while
`g 2` does not; identity/let/member transport and an unguarded sibling; captured
`((?v=>?ignored=>v) (99:eq x 3)) 0` leaves the independent `x=5` world available
but its returned value absent there; and joint semantic reconstruction plus
stable second source for both activation and captured-argument locality. Add a
two-condition-alternative case that would expose mixing one branch's facts with
another branch's output. Keep all seven outstanding constraints failures visible;
this positive slice does not claim negative output-exclusion support.

Termination follows finite alternative products, existing acyclic value/capture
traversals and the mandatory reduction budget. No retry scheduler, budget increase,
source re-evaluation, nominal allocation or external effect is introduced.
Independent review must inspect the producer, branch composition, owner placement
and semantic source round trips as one change before acceptance.

[Literal construction beta](construction-beta.md) is independently implemented
and reviewed. The original nested-binder construction case still needs preserved
formal-owner scope across reduction; ordinary name substitution is insufficient.

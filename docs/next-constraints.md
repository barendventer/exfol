# Joint logical contexts in the next evaluator

Declaration refinement is [dependency-scoped](dependency-scoped-refinement.md):
contradictions remove dependent contributions while independent definitions and
alternatives survive. Local guard worlds remain joint contexts; they are separate
from the declaration requirements followed when demanding a value.

## Migration boundary

This document records pre-migration Next behavior and solver evidence. Strict argument-support requirements below are not target semantics. Under [#5](https://github.com/barendventer/exfol/issues/5), ordinary unused arguments do not impose existence obligations; explicit matches, guards and demanded dependencies retain them. Coordinate guard reconstruction with [#6](https://github.com/barendventer/exfol/issues/6); do not complete strict-only metadata as a prerequisite. Preserve joint contexts and independent alternatives.

## Current prototype contract

A `free` occurrence supplies a successful symbolic value. An alias retains that
variable's identity. Each executed occurrence inside a relation call is fresh;
returning it and binding the result to a name lets later uses refine the same
variable. Nominal `new` remains a different operation.

A successful match carries an immutable joint substitution and any remaining
disequalities. Combining required computations intersects their contexts;
alternative matches form a disjunction. A contradictory branch contributes no
outputs. The solver must not replace a solution space with one witness, combine
incompatible witnesses, or independently widen the domains of related variables.
Required source declarations retain dependency-scoped requirements in source order.
Each requirement keeps its joint alternatives. Direct dependencies determine which
requirements are followed; proof facts used while deriving an alternative do not
automatically make independent siblings depend on them. A genuinely joint match
still requires its variables to coexist.
Inspection starts from a copy and does not refine future independent queries.

Query expressions may introduce fresh names directly, for example
`cond(false, ?x, ?y)`. Query-owned names share identity across references and
alternatives in that expression. They are separate from association-local binders
and are allocated before hygienic array lowering; see
[query scope](next-desugaring.md#query-local-introductions). Successful variables
remain successful constrained data, while applying an unknown callable remains
stopped work with explicit reusable scope.

Partial indexed arrays retain conditional association members. A failed member
does not eliminate the whole array. Complete products require their fields to
coexist under one compatible context. In particular, `[f(x), g(x)]` has no results
when the two domains are disjoint, even if each call succeeds for some assignment.
Returning `{}` remains success; precipitating it produces no outputs.

Occurs checks prevent a variable from being identified with a finite structure
containing itself, including a relation that actually captures that variable.
Unreferenced lexical bindings are not semantic captures. Formal parameters are
local binders, not escaping caller variables.

## Free variables used as constraints

A constraint tests existence, not a Boolean encoding or a particular value kind.
A free variable in that position retains its identity and any conditions on its
existence. It must not be erased as an unconditional truth merely because it has
not yet been refuted. Nor does uncertainty prove failure. This is the intended
contract; the paired input/output acceptance matrix in `test/NextConstraints.hs`
checks the implementation rather than assuming every such case already works.

```exfol
gate = free;
guarded = 7 : gate;
independent = 99;
```

`guarded` contributes 7 where `gate` has a surviving value. Refining the value of
`gate` to 3 or to an empty cloud still permits 7: the constraint does not require
`true`, a callable, or any particular payload. If other required uses refute
`gate`, the dependent contribution disappears, while `independent` survives.
The guard on `guarded` does not itself demand or assign `gate` module-wide.
Inspection/replacement must preserve this shared dependency, not silently replace
`guarded` by an unconditional 7. A successful constrained value is not stopped work
merely because its condition contains a variable; actual unfinished reasoning
must retain a reusable obligation separately.

These forms differ:

```exfol
7 : {}         # successful empty cloud: permits 7
7 : ...{}      # no alternatives: contributes nothing
7 : gate       # retains gate's existence dependency
7 : {gate}     # the cloud itself is a value, even if gate's member disappears
7 : free       # fresh anonymous dependency, not a reference to gate
```

Independent `free` occurrences are independent variables. To share a condition,
name it as above or use an association-local parameter. In particular,

```exfol
r = (7 : ?x) => x;
s = ?x => (7 : x);
```

`r` matches input 7 and returns the same variable introduced by its input guard;
that returned variable remains available for later refinement. Separate calls
introduce separate identities. Within the successful branch of `w : ?x`, both
`w` and `x` coexist, so `x : w` succeeds in that same context. This is a
branch-local existence fact, not an equality or a module-wide requirement on
independent uses of either value. Nothing selects a particular payload for `x`.
`s` uses its supplied parameter as an existence condition on the returned 7. Supplying the empty cloud `{}` is a successful
argument; supplying `...{}` supplies no argument under current strict application.
Neither example coerces the variable to a Boolean.

More generally, `(w : ?x) => x` must preserve the guard-local identity when `w`
is a number, string, cloud, association, indexed relation, or closed module.
The corresponding output-position form `?x => (w : x)` must preserve the same
existence distinction. Input matching, later refinement/refutation, captures and
source reconstruction all need coverage; passing only ground output examples
is insufficient. Negation must preserve any unresolved existence obligation;
an unconstrained variable is not permission to invent either a positive or a
negative proof.

Named logical conditions retain their existence dependency. For example,
`gate = free; guarded = 7 : gate; wrapped = 7 : {gate};` removes `guarded`
after required uses refute `gate`, while `wrapped` survives. Aliases, captured
conditions, input/output associations, independent imports and joint reconstruction
preserve this distinction. Inspection emits an ordinary guard when that dependency
is still unresolved; it must not select a payload merely to witness existence.

Negating unresolved existence retains reusable work. Resuming that work after
the condition is refuted remains an acceptance gap: the implementation must
distinguish conditional-result support from independently required strict argument
support before proving absence. A stopped answer is not proof of failure, and
negation must not revive a refuted variable or discard independent alternatives.
Standalone reconstruction of refuted-condition negation is also required; private
empty refinement records cannot be omitted while claiming faithful source.

A caller's existing strict application obligation can establish that its callee
exists even while the lookup result remains stopped. Negating that callee's
existence must not confuse it with the unresolved result. Only caller-inherited
necessary callee operands supply this proof; an answer's own obligations and
unrelated variables cannot borrow it. A plain free variable is already successful
data, while `7 : other` retains a separate conditional-existence dependency.

## Parameters introduced in input guards

An input such as `(?x : condition(?y, x)) => result(y)` introduces `y` in the
whole association scope. Each call allocates a fresh logical identity for that
parameter before matching the guarded target. The ordinary condition solver then
retains every satisfying context for the output. Chained guards may refer to a
parameter before its introduction; nested callable associations and module bodies
still own separate scopes. Lowered tuple cells are data, not new callable scopes.

Constraint chains associate left: `a : P : Q` means `(a : P) : Q`;
`a : (P : Q)` retains a nested condition. The complete guard spine on an
association stays inside its parameter scope. Construction and allocation
classification use the same finite guarded-association view, so adding a second
condition must not lose local binders. This does not implement implicit `it`.

The Exfol-defined cloud inclusion fixture demonstrates
`(?x : superset(x, (3, ?y))) => z(y)`: extra input associations are permitted, the
required field refines `y`, and multivalued fields retain every solution. Missing or
incompatible required fields fail. Single negation retains exclusions; double
negation can recover finite positive refinements. No special inclusion primitive
or host algorithm is used. See
[the fixture](../test/next-constraints/guarded-cloud-inclusion.exfol).

Invocation shadows only the association's own lexical parameter names. Logical
constraints, outer captured identities and completed allocation ownership are
preserved. Inspection and literal comparison distinguish nested expression-position
callables from structural associations in input patterns. A guard attached to a
nested callable is reconstructed within that callable's binder scope, following
the same constructor elaboration as evaluation.

Preparation visits finite syntax and allocates at most once per local introduction;
it does not execute guards or allocate nominal symbols. Existing finite joint
negation/unification supplies the refinement. This extends the supported finite
fragment, not complete reasoning about arbitrary open inclusion or reverse guards.

## Refinement while work is suspended

Suspended work retains its place in the local shared constraint context. Refining
its operands may make it resumable or prove its dependent contribution impossible;
it must not merely propagate an unchanged suspension while ignoring new facts.
This applies before any module import/export boundary. Information established
about shared variables must be retained semantically, not just in diagnostics.
Reconsider affected work under supported rules and the common budget, without
unbounded retries on unchanged contexts. See [the general invariant](principles.md)
and the [required unknown-callable acceptance gaps](agents/work/unknown-callable-narrowing.md).

## Observation and reusable source

The probe's `constrained` status denotes a successful symbolic solution space,
not stopped evaluation. Its `values` field contains one joint reusable expression
so that variables shared across alternatives are allocated once. Concrete results
use `success`; proven absence uses `no_outputs`; unsupported reasoning uses
`refused`. Strict I/O preparation cannot accept a symbolic context it would lose.

Reconstruction uses ordinary associations, guards, application and `free` rather
than diagnostic-only identities. Equality requirements are conjoined;
disequalities preserve their whole structural operands. For example, excluding
`(3,5)` does not exclude every pair whose first component is 3. Re-evaluating the
source must preserve both these restrictions and variable sharing, and a second
reconstruction must have stable source.

Negation must complement the entire finite disjunction of successful contexts.
A conditional success is not unconditional truth, nor does absence of a concrete
witness prove failure. Unsupported complement reasoning must refuse honestly.
Diagnostic explanations remain outside semantic context data.

## Allocation and module boundary

Independent construction is evaluated once and its saved values are shared across
required logical worlds. Direct guarded/indexed allocations preserve distinct
source occurrences; no positional replay tape or diagnostic span determines
identity. Calls and parameter matches that allocate under different contexts may
still refuse when occurrence sharing is not justified. This is an explicit
execution boundary, not a proof of absence.

Logical module exports retain their shared context, including pending work.
Ordinary imports freshen that whole context independently while preserving
established nominal symbols. An impossible binding need not prevent independent
exports from being imported. Generative imports and separately compiled Next
artifacts remain parity work. See [module contexts](next-module-contexts.md).

## Checking boundary

`test/NextConstraints.hs` exercises aliases, required declarations, branch
independence, escaping outputs, occurs checks, structural disequalities, partial
arrays, complete products, reconstruction and the process protocol. These are
active acceptance requirements, not assertions that unsupported errors are
acceptable. The tests and implementation determine the verified support boundary;
this contract does not imply general higher-order synthesis. Reusable stopped
computations and ordinary logical imports have their own acceptance suites and
documented boundaries.

The solver must terminate through finite structural traversal and finite branch
exploration, with occurs checks preventing cyclic substitutions. It must not
re-evaluate earlier declarations or replay allocation effects to refine saved
values. The existing bootstrap execution budget is a separate remaining policy
limitation, not a proof that arbitrary user recursion terminates.

Some dependent pattern shapes still refuse before earlier parameters are bound.
For example, `((?a, {}(a)) => a)({0=>7})` currently has a refusal-boundary test;
its intended result is 7 after eliminating the computed absent field. It is not
counted as successful dependent matching. Broader pattern solving remains a
separate parity task.

## Output exclusions through inline converse

The accepted encoding needs no universal-value primitive or prelude import:

```exfol
r = {1 => 3; 2 => 4};
withoutNine = r : not ((?f => f(?x) => x) r 9);
```

The inline callable constructs the converse. A lookup at `9` asks whether any
original input produces that output; negating its existence excludes `9` across
all inputs. The same form applies to a bare association, including one with
logical variables. The helper parameters are association-local and introduce no
module exports. There is no need to allocate namespace bindings for them.

Negation complements the full successful joint context, not a convenient chosen
input. A captured output variable acquires an exclusion; a tuple output acquires
a joint tuple exclusion, not separate exclusions on every coordinate. Missing
inverse formals must remain logical parameters rather than unbound names or a
selected witness. If their constraints cannot be projected safely, preserve the
inverse existence obligation as stopped work. General unknown-relation synthesis
and exclusion propagation into arbitrary open remainders remain separate solver
work; the encoding does not make an unfinished absence check succeed.

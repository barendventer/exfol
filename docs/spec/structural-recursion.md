# Structural recursion schemes and conjunction

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Scope

The initial supported recursion schemes are a fold over finite inductive lists
and its finite-tree generalization. They are prelude protocols expressed through
ordinary relations and blessed symbolic recursion requests, not new source syntax
or permission for unrestricted recursive definitions. A generic evaluator recognizes
the scheme and its descent evidence. List constructors, fold names and observation
keys below are specification names pending the concrete prelude API.

The prototype already demonstrates Exfol-defined list and tree folds under a
bounded generic reducer; see [its support boundary](../inductive-evaluation.md).
This family contract does not prescribe that reducer's argument format, 128-level
allowance or host representation.

## Inductive constructor protocol

A list is represented using ordinary values exposing distinguishable constructor
identities and, for a cons node, a head and tail. Schematic mathematical forms are:

```text
Nil
Cons(head, tail)
```

These are not new datatype-declaration syntax or a primitive list value kind.
Constructor/observation relations supply the encoding. In particular, an empty
list must be positively recognized by its constructor; missing or unresolved
fields do not establish that it is Nil.

A fold must obtain each required cons observation successfully. A partial relation
missing a head or tail is not silently treated as a shorter list. A head equal to
`{}` is a successfully observed value and differs from a missing head. If a node
admits several valid observations, their alternatives and joint constraints are
retained. Completeness, uniqueness and finite structural descent are separate
properties, not consequences of the existence of a constructor tag.

The public protocol must support constructor inspection and retain finite
structure/descent information sufficient to justify the fold's recursion. The
standard does not require a particular visitor, index-map or tagged encoding.

## List fold law

For a base value `z` and a curried step relation `step`, define:

```text
foldList(z)(step)(Nil) = z
foldList(z)(step)(Cons(head, tail)) =
  step(head)(foldList(z)(step)(tail))
```

These are mathematical equations specifying the relation, not self-recursive
source declarations. An implementation constructs symbolic requests for recursive
calls and interprets them through the scheme. They must retain target, arguments,
scopes and constraints. These equations describe the algebraic composition, not an eager evaluation
schedule. Under the selected non-strict application contract, currying alone
does not require every argument computation to succeed. Where the scheme or
algebra explicitly requires an observation or child answer, retain its existence
obligation through application, refinement and reconstruction. An unused
algebra argument is not by itself such a requirement.

`step` is an ordinary relation. It may return multiple results, constrain shared
variables or produce a symbolic expression. A recursive fold answer is not
replaced by one arbitrary satisfying result. Its head and tail results retain
correlation. The equations do not introduce unrestricted external effects.

## Tree fold law

A finite-tree fold observes a constructor, retains its nonrecursive fields and
folds each declared recursive child before applying that constructor's algebra.
Each child must be established as a proper structural descendant. Fixed-arity
branch constructors can supply child results through curried application, but
currying alone does not enforce child-answer availability under non-strict
application. A constructor requiring two child answers must not accept only one:
retain the explicit joint existence requirement, using guards or complete tuple
construction where appropriate. Do not infer additional strictness merely from
arity.
A list fold is the special case with zero or one recursive child.

This provides a general scheme, not a requirement for a separate primitive per
data family. More powerful schemes such as access to unfolded substructure,
unfolding generators or unrestricted fixed points remain future library/evaluator
work, not implicit additions to the initial support requirement.

## Termination and incomplete work

For a known finite acyclic list, the recursive call is on its proper tail. For a
known finite tree, calls descend to finitely many proper children. This gives a
well-founded structural measure. Sharing may be retained; following a shared
reference must not create an unbounded cycle traversal. Caller assertions that
a value is a child are not by themselves descent evidence.

A scheme evaluator must support this finite structural descent within its resource
policy. Termination of the scheme's traversal does not prove termination of an
arbitrary algebra. Algebra applications go through the mandatory terminating core
or remain symbolic; the scheme does not execute arbitrary recursive definitions
behind an otherwise decreasing fold.

Unknown constructors, unavailable required fields, unproved descent and exhausted
resource limits retain the appropriate symbolic obligation or refused request.
Only established failure eliminates a branch. Infinite or cyclic descriptions
are not accepted as finite induction merely because a prefix is inspectable.
An implementation may bound work and return residual expressions; it must not
claim completion, reset saved policy limits on reconstruction, or truncate a list
silently. This contract does not require every finite fold to complete within one
bounded evaluation request.

## Application and extension migration boundary

The [selected application contract](application-and-construction.md#selected-extension-redesign-2026-12-27)
and [issue #5](https://github.com/barendventer/exfol/issues/5) govern the migrated
Next implementation. The fold equations above remain mathematical notation;
prototype examples and implementation records are not claims of migrated syntax.
Required observations, descent evidence and explicit constraints must survive
non-strict application. Unknown obligations are not proven absence. No special
recursion-specific interpretation of any/all or tuple matching is introduced.

## allOf as an inductively defined higher-order relation

`allOf` takes an inductive list of relations and returns a selector. Given input
`x`, it succeeds with `x` exactly where every listed relation has at least one
output and all accumulated restrictions are jointly satisfiable. The relations'
output values do not replace `x`. An empty requirement list yields identity.

The defining equations are:

```text
allOf(Nil)(x) = x
allOf(Cons(p, ps))(x) = allOf(ps)(x) subject to successful p(x)
                         in the same satisfying context
```

`guard(p)(x)` retains `x` subject to successful lookup of `p(x)`, including its
inferred restrictions. A schematic ordinary association definition is:

```text
guard = ?p => (?x => (x : p(x)));
```

The list fold then uses:

```text
identity = ?x => x;
step = ?p => ?rest => ?x => (rest(x) : p(x));
allOf = ?requirements => foldList(identity)(step)(requirements);
```

The step explicitly guards the remaining selector's result with the current
predicate in the same joint context. Passing a failed guarded argument to rest
alone would not establish conjunction under non-strict application. Preserve
all required predicate restrictions even if an intermediate computation ignores
its argument. The mathematical recurrence above denotes guarded composition,
not permission to erase the guard through non-strict substitution.

The final line describes the intended prelude composition once the fold protocol
is supplied; it does not assume a primitive eager `foldList` expression or claim
that this source executes in the current prototype. Lexical captures in the
schematic nested associations follow the intended enclosing bindings; the general
captures follow [the parameter binding rules](bindings-and-captures.md).

For requirements p, q and r, construct `Cons(p, Cons(q, Cons(r, Nil)))` through the
chosen ordinary constructor relations, then apply `allOf` to that value. No
`allOf { ... }` syntax, implicit binary tree or variadic primitive is introduced.
The collection stores relations as values, not results of executing them. It must
not lose a failed requirement before the fold gets an opportunity to test it.
For delayed computations rather than predicates, an explicit thunk/request
interpretation can be supplied as another algebra without new conjunction syntax.

If p yields a result under `x = 3` and q only under `x = 5`, the conjunction has no
solution. Independently finding a witness for each does not establish conjunction.
A predicate that successfully returns `{}` satisfies the existence test. An
unresolved lookup retains a guarded obligation; it is not accepted or dropped.

## Filtering incomplete values

`allOf` can require observations of an already constructed indexed relation.
For example, store two predicates that require successful lookup at positions 0
and 1. In the selected syntax, a bare indexed set is noncallable; expose its
associations explicitly with `(any a) i` or use a library lookup relation. The resulting selector retains exactly the assignments in which both
observations succeed. More extensive contracts can require all positions in a
finite range, forbid extra positions or enforce functional outputs.

This separates validation of an existing indexed set from construction. The
selected bracket tuple syntax already imposes joint field existence; sparse
indexed sets are expressed with ordinary associations, not partial tuple sugar.
Missing fields may remain absent in the raw relation, but an explicit completeness selector
can remove those partial values from a multivalued result. Required observations
of unknown fields remain unresolved. The selector must validate the original
value, not fabricate replacement fields or choose one arbitrary completion.

## Finite branching

The core admits finitely many concrete alternatives at each fold step. For a
finite input with finite completed step alternatives, exhaustive fold evaluation
has a finite search tree, though its size can grow exponentially with input length.
Unknown or symbolically infinite possibilities remain constrained expressions,
not concrete infinite enumerations. Unresolved steps still require retained work;
finite structural descent does not establish that an arbitrary algebra is decided.
Depth-first enumeration is an implementation candidate, not a standard scheduling
or total-space guarantee.

## Constraint complement and other schemes

Ordinary indexed sets are not automatically logical conjunction: they may retain
some fields after another field's association fails. Complete bracket tuples do
impose joint existence through their selected guard elaboration and are useful
in covariant constraint position. Logical conjunction is the joint requirement
embodied by those guards and this fold, not a new primitive product semantics. Disjunction
and complement likewise require a stated constraint interpretation; storing a
choice value alone does not execute its alternatives.

This section supplies a library route to conjunction. It introduces no new
primitive unless the eventual constructor-observation or recursion protocol cannot
be defined using the agreed generic machinery. Any such missing kernel operation
must be identified explicitly rather than hidden in the name `allOf`.

## Deriving additional schemes

Primitive evaluator support should be a small reusable kernel, not a separate
host operation for every sound recursion scheme. Prefer defining additional
schemes as ordinary relations over values, quotations, constraints and supported
scheme requests. A new library definition may construct, match and transform
those requests just as it can other expression data.

A derived scheme needs no additional primitive when its required evaluation can
be expressed using supported schemes with justified bounds or descent. Its
correctness and termination argument must cover that composition. Repeatedly
applying a terminating transformer without a bound is not automatically a
terminating scheme. Merely storing recursion as data makes construction safe;
it does not justify unrestricted execution of the described recursion.

The initial list/tree fold contracts are starting points, not a claim that a
separate primitive is needed for each or that they express every desirable sound
scheme. Additional primitive support requires identifying an execution capability
that existing facilities cannot provide adequately, with a soundness and mandatory
termination argument. Returning faithful symbolic work remains valid when the core
cannot execute a newly constructed scheme.

Quotation matching must use its structured representation, including application
association and lexical scope, rather than textual resemblance. Constraints can
restrict the subexpressions admitted by a match. The [quotation binding contract](symbolic-expressions.md#quotation-patterns)
distinguishes quoted parameters from value/subtree holes. No implicit macro
facility follows from the availability of quotations as values.

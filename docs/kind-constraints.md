# Built-in value-kind constraints

`kinds [relation]` is the identity relation restricted to relation values. The
other kind names are `boolean`, `integer`, `text`, `tag` and `tuple`. Lists denote
sets, with canonical ordering and duplicate removal. `kinds []` is empty; the set
of all current kinds is identity. Tuple membership restricts only the outer
constructor, not its elements. Logical variables range over these kinds and are
not a seventh kind. These are primitive-domain refinements, not declared types.

```exfol
relations = kinds [relation]
r = relations(free)
# r is some relation; its associations have not been selected.
```

A successful membership lookup returns the original variable with an attached
allowed-kind set. It does not choose a witness value. Ordinary lookup, converse,
`then` and `else` also impose relation membership on their resolved operand
variables, even if the operation must remain suspended. Parameterized association
bodies retain those operand requirements as scoped domain guards. Nested relation
construction carries its own association guards; it does not execute their bodies
or impose their conditional requirements unconditionally on the outer scope.

Membership alone neither completes a pending computation nor establishes its
success. A primitive computation can still fail or remain undecided for other
reasons. A returned empty relation is an admitted relation value, distinct from a
lookup with no outputs. Ordinary definitions naming an empty relation still need
`empty` acknowledgment.

## Conjunction, alternatives and complements

Equality substitution happens before masks are intersected. Thus aliases share
one restriction, incompatible outer constructors refute their branch, and later
required uses refine source bindings. Different alternatives keep their joint
contexts; masks from independent branches are never combined into one context.
Captured variables retain the same restrictions and identities on later calls.

`unless kinds [relation]` is the nonrelation identity restriction. There is no
separate negative-relation constraint mechanism. Serialized variable restrictions
use explicit allowed sets in ordinary clauses:

```exfol
r = free where r in kinds [relation]
```

`value in relation` is a positive domain requirement in a `where` clause. It
means that the relation has at least one output at the value; a returned empty
relation counts as an output. The clause does not return those outputs or pick
one. `in` is also the existing `let` delimiter; the parser distinguishes its use
inside a clause from the delimiter after the initializer’s complete clause.

Internally membership uses the existing conservative complement/exclusion
machinery. Unknown domains, unresolved captured domain keys, and unproved
property requirements remain residual. Captured variables cannot stand in for
rigid formal markers in coverage proofs; refinement must resolve them first.
Association clauses require a constructed closed domain relation, like existing
`outside` targets; source-expression clauses can retain unknown-domain work.
Future function/injectivity domain predicates can use this syntax once their
solver support exists. They are not implemented by adding this spelling.

Inferred kind requirements print directly as `in kinds [...]`, including those
on enclosing parameters. Other exact complement forms also print positive
membership, using a domain relation rather than its irrelevant output payloads.
Genuine exclusions still print `outside`; arbitrary
domain-equivalent rewrites must not alter the representation of a relation used
as a literal key.

Canonical reconstruction retains the explicit mask, shared variables and existing
constraints. A future new built-in category must not silently broaden a saved
explicit mask. Complement expressions themselves denote complement in the value
universe of the language version interpreting them.

Functionality and injectivity are future additional properties of relations,
not new outer value kinds. Their combination denotes a bijection between the
relation's intrinsic domain and range. Converse exchanges the two obligations;
a nonfunctional relation is still a relation. Neither modifier is implemented by
this kind-mask extension.

## Representation and termination

The evaluator's scoped constraint adapter retains masks alongside its acyclic
substitution and joint disequalities. It intersects finite sets after equality
solving and checks known outer constructors directly. The generic first-order
`Exfol.Constraint` kernel remains independent of runtime value kinds. Inspection
views expose retained masks, and strict value-only APIs continue to reject values
whose contexts would be discarded.

Satisfiability with retained disequalities uses a finite candidate product. For
Boolean-only variables it exhausts the two values and can prove emptiness.
Other kinds use finite constructed witnesses; finding none leaves the obligation
undetermined. Tag witnesses are never allocated by analysis: tag-only restrictions
without exclusions are inhabited, but unresolved tag disequalities can remain
residual. Witnesses never replace the returned symbolic solution space.

The candidate count depends on the finite context, and all validation traverses
finite values with acyclic substitutions. There is no search over all relations,
execution of recursive bodies, or retry-to-fixed-point loop. Conjunction can be
expensive but always terminates. Normalizing repeated same-argument kind guards
unions their excluded masks; this detects disjoint kind-domain compositions and
prevents inferred guards accumulating on repeated source reconstruction.

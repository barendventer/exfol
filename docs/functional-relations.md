# Functional and injective relations

`function { … }` constructs a first-match relation. Source rows are constructed
in order and combined with left-biased `else` before the resulting association
set is canonicalized. Ordinary relation literals remain unordered sets.

```exfol
choose = function { 1 => "first"; 1 => "shadowed"; ?x => ?x }
assert choose(1) == "first"
assert choose(5) == 5
```

Commitment is by each constructed row's domain, including its constraints. A
returned empty relation is a successful output and shadows later rows. A row
whose construction produces no associations contributes no domain. Construction
still evaluates literal row expressions in source order; commitment does not
skip construction-time effects in later rows.

The modifiers are ordered exclusion sugar, not property certificates. `function`
adds an input exclusion to each later row against the earlier surviving relation.
`injective` adds an output exclusion against the converse of that relation.
`injective function { … }` applies both exclusions at the same row boundary.
Excluded rows do not reserve additional inputs or outputs for subsequent rows.

Multiplicity within a source row is preserved. For example:

```exfol
r = function { 0 => ({1=>2; 1=>3})(1); 0 => 4 }
assert r == {0=>2; 0=>3}
assert empty functions(r)
```

The first row contributes both outputs and shadows the later row at input 0.
Likewise, an `injective` row with several inputs for one output keeps them all;
its output excludes later rows. These constructors frequently produce unique
relations in simple cases but do not assert that property. Calls or output-only
parameters can preserve multiplicity. Add an explicit property constraint when
uniqueness must be established.

Both modifiers require a relation literal, optionally wrapped in the other
modifier. Parentheses preserve the literal syntax. An already constructed
relation is unordered: `function r` and `injective r` are rejected with a syntax
usage diagnostic rather than imposing an arbitrary order or checking a property.
Use `r where r in functions` or `r where r in injections` to request a check.

Earlier call-bearing rows may have unresolved domains or ranges. Their exclusions
remain symbolic guarded associations; later rows must not assume they failed.
A lookup needing that decision remains stopped and reconstructible. No separate
whole-relation uniqueness check is performed by either modifier.

## Property constraints

`functions` and `injections` are primitive identity restrictions over values that
are right-unique and left-unique relations respectively. They are ordinary
relation values, usable as inputs, outputs, keys, and explicit domains:

```exfol
r = free where r in functions, r in injections
acceptFunction = { ?f => ?f where ?f in functions }
```

Membership returns or retains the original value, not a selected association or a
witness relation. These properties imply the relation kind but are not new value
kinds. Nonfunctional relations remain relations. Aliases, captures, correlated
alternatives and subsequent required uses retain the joint property obligations;
incompatible later assignments eliminate their branch. Reusable source prints
positive `in functions` and `in injections` clauses. Inspection remains immutable.

Converse exchanges right- and left-uniqueness. Checks of constructed converses
use their reversed associations. A property requirement on an unresolved
`converse r` propagates the dual requirement to `r`, while the converse computation
itself remains stopped until its associations can be constructed. Knowing a
property does not make an unknown lookup or composition complete.

`unless functions` and `unless injections` are complements over all values,
including nonrelations. Concrete complement membership is supported. Undecided
negative property requirements remain reusable stopped work; there is no stored
negative-property solver extension yet. A failed property proof is not proof of
its negation.

## Terminating proof boundary

Finite/cofinite tables are checked exactly. Right-uniqueness checks row output
cardinality. Left-uniqueness checks collisions between explicit pairs and the
identity background, including overwritten and removed background inputs.

For first-order symbolic rules the checker freshens two copies, unifies their
inputs and compares their specialized outputs. Identical outputs establish
right-uniqueness; swapping sides establishes left-uniqueness. Definite ground
conflicts and unrestricted output-only parameters refute unguarded rules. A
conservative guard recognizer can prove the disjoint branches produced by common
first-match literals. Exclusions can remove apparent conflicts, so an unsuccessful
proof on guarded rules is unknown, not a counterexample.

Calls, scoped constructors and unresolved captured values can exceed this proof
fragment. Their checks remain ordinary domain-membership suspensions, with no
new suspension syntax. Parameterized modifiers inside association templates are
not implemented; use explicit scoped exclusion clauses there instead.
There is no completeness claim for arbitrary symbolic relations.

All procedures traverse finite syntax, finite rule pairs, and finite unification
worklists. Joint constraint solving substitutes existing acyclic bindings and
validates constructed finite witnesses against every required property.
Witnesses establish existence only and never replace symbolic results. No
relation enumeration, represented recursive evaluation, or fixed-point retry is
introduced. Rule pairing and witness products may grow; they always terminate.

See [the executable example](../examples/functional-relations.exfol), property
reference tests, CLI fixtures and the reusable-source regression cases.

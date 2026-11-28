# Relation values: literal equality and parameter scope

Ordinary relation-key lookup compares constructed symbolic data literally. It
never invokes a semantic evaluator, normalizer, or proof search to decide whether
two represented functions behave alike. Comparison is total on the supported
closed values. Existing eager construction and canonicalization happen before
comparison; this is not comparison of raw source text.

## Association sets and local binders

Ordinary constructed relations have unordered, duplicate-free associations.
Reordering associations or repeating one does not change their representation.
Each association's local parameters are numbered canonically by first occurrence
across input, output, and constraints. Reusing a spelling in another association
does not connect the binders. Consistent renaming preserves equality:

```text
[?x, ?y] => [?x, ?y]
[?y, ?x] => [?y, ?x]
```

Changing tuple positions or sharing changes the represented structure:

```text
[?x, ?y] => [?x, ?y]
[?x, ?y] => [?y, ?x]
```

Nested closed relation values have independent local scopes. Captures must refer
to their enclosing scope, rather than be independently renamed into local binders.
Shared captures must remain distinguishable from independent captures. Nested scoped constructors and explicit `^(expression)` references implement
this distinction. Shared logical captures retain their context and source
reconstruction includes lexical supporting bindings; see [captures](captures.md).
This does not claim that the unchecked general Core constructor is scope-safe.

Explicit precedence remains meaningful: `f else g` gives `f` priority. The planned
`function` first-match policy must select behavior during construction, yielding
ordinary relational data; discarded ordering is not part of the resulting value.
The keyword's runtime behavior is not implemented yet. Effects such as `new` are
resolved during construction, before comparing the resulting association sets.

## Literal equality versus interpretation

These keys differ, despite describing the same input/output behavior:

```exfol
first = {?x => [?x, ?x]}
second = {?x => [?x, ?x]; 1 => [1, 1]}
registry = {first => true}
assert empty registry(second)
```

No semantic absorption rule removes the redundant second association. This is not
a complete semantic normal form. Nominal tags compare by identity, including
inside relation values. Literal comparison is also the basis of bare assertions;
separate diagnostic equality procedures may still return unproven. Tables with
nested symbolic keys or outputs retain an unproven diagnostic result when their
representations differ, rather than deriving a semantic inequality from `Eq`.

Unification is distinct: caller free variables are parameters, not rigid constants
identified only by allocation IDs. Matching can refine `key = free` to the closed
relation stored as a registry key, or identify two independent caller variables.
Relation-local parameters inside that key remain scoped data; lookup does not
instantiate them as caller variables. Equations and disequalities in ordinary
matching use the same literal comparison once their operands are closed.

## Termination and reconstruction

Lookup traverses finite table entries or rule sets, finite pattern structure, and
acyclic constructed values. Literal equality descends through their finite stored
representations. It neither executes a passed relation nor unfolds recursive
requests. Scope-aware first-order unification retains its occurs check and finite
worklist; remaining symbolic targets stay residual. This adds no recursive rule
body execution.

Transport, lookup, reversal, guards and composition must preserve these scoped
values and the [round-trip invariant](inspection-round-trip.md). Because keys use
literal equality, reconstructing a relation key must preserve its canonical
representation, not merely its denotation. Changes to construction/canonicalization
that change key identity are observable language changes, not automatically
compatible improvements to a semantic prover. Encoding version compatibility
remains separate from the [normalizer contract](normalization-contract.md).

See [the runnable example](../examples/relation-keys.exfol). Closed-value transport
and literal keys and lexical captures are implemented; parameterized composition/overlay builders are also supported. Bounded
rule-body application and output mapping are supported; see
[the execution boundary](parameterized-combinations.md).

The higher-order key regression matrix also includes first-class kind domains and
parameterized operation builders, transported through converse and composition.
Kind-set order/duplicates and association-local binder names normalize; tuple
order remains significant. These checks use literal representation comparison,
without running a symbolic body or invoking diagnostic semantic equality.

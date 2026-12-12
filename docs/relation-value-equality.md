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

For example, with `converse = ?f => f(?x) => x`, both `converse` and
`converse converse` are successfully constructed symbolic relation values. The
literal matcher `(?x => x => x) (converse converse) converse` nevertheless has no
outputs: the original relation takes a parameter directly, while the reversed
operator has an application expression in its input. Their closed canonical
structures differ. Rule-local formals do not turn this into an unresolved caller
variable comparison, and literal matching does not execute the retained input
application or prove extensional equivalence. Alpha-renaming the original
definition still matches. This case is covered in `test/NextPrelude.hs` by
`converse self-application and literal matching`.

Current acceptance gap: independently reconstructing `converse converse` inlines
the captured callable into the input application. The scoped literal comparer
currently refuses that inline form instead of reproducing the original comparison
result. The same regression group retains this as an active failing round-trip
case. This limitation does not turn the original closed literal mismatch into
an unsupported extensional proof obligation.

## Higher-order converse as a research example

Using the curried literal matcher below (its result is the matched value, not a
Boolean), the following observations illustrate three different outcomes:

```exfol
converse = ?f => f(?x) => x;
eq = ?x => x => x;

eq (converse converse) converse
# No outputs: the constructed literal representations differ.

eq (converse converse) (converse converse)
# Returns the represented converse-of-converse value.

eq (converse converse converse) converse
# Currently refuses: matching symbolic association structure remains unresolved.
```

Application is left-associative. The third query first applies the constructed
`converse converse` to `converse`; this is a reverse-matching problem before the
outer equality can compare its operands. It is not just another comparison of two
already completed literal values. Refusal is uncertainty, not proved absence, and
is a valid current support boundary. More capable solving may eventually resolve
it; perpetual refusal is not a semantic requirement. The first mismatch and the
second self-match follow the chosen literal semantics, rather than indicating an
evaluator defect. The independently reconstructed-value refusal described above
is a separate acceptance gap and is not justified by these observations.

For intuition only, write the scoped associations schematically as
`C = r => (r(x) => x)`. Applying C to itself yields `C(r) => r`; expanding that
inner application yields `(r(x) => x) => r`. This is a reversed association shape,
not an alpha-renaming of C. These equations suppress explicit binders for
explanation; they are not capture-unsafe source rewrite rules.

There is also an observable application difference in the current evaluator,
independent of asking `eq` to compare C and C(C):

```exfol
converse({3 => 5; 4 => 6})
# Produces {(5 => 3); (6 => 4)}.

(converse converse)({3 => 5; 4 => 6})
# Currently produces no outputs.
```

This strengthens the experimental observation: the two values currently behave
differently on a concrete input, rather than merely having different literal
representations. However, it does not yet establish an intended semantic law that
C(C) accepts only single associations. A singleton cloud `{3 => 5}` also gives no
outputs, while the bare association `3 => 5` reaches an unresolved-expression
error. These are distinct representations and support paths.

Source review identifies a possible materialization mismatch: forward application
materializes finite rule outputs into clouds of associations, while reverse
matching examines the unmaterialized association constructor and rejects a cloud
at that point. Resolve this reverse-matching issue before classifying the
application difference as inherent to the language.

Completed application outputs are materialized consistently before subsequent
inspection calls consume them. In particular,
`eq (converse({5 => 3; 6 => 4})) {3 => 5; 4 => 6}` succeeds and returns
`{(3 => 5); (4 => 6)}`. The grouping parentheses do not change the value.
Materialization belongs to construction, not literal comparison: comparison must
not execute retained symbolic applications to obtain equality. Rendering is also
too late to establish this boundary, since callers may compare a computed value
before printing it.

The `computed relation literal comparison` regressions cover inline and named
calls, singleton and multirow results, inlined scalar/callable captures, shared
hidden variables, retained exclusions and mixed completed/stopped alternatives.
Reconstructed captures retain correlation across later calls, and a second
reconstruction preserves the canonical source. No printer change is needed for
these cases.

The distinction is between relational reasoning over represented values and
identifying every callable with its complete behavioral graph. Exfol makes
symbolic relation definitions first-class, inspectable data. Their literal
identity is observable, so equivalence under some interpretation does not by
itself make them interchangeable as relation keys. This qualifies the extensional
ambition: inspection does not promise a complete behavioral normal form for every
symbolic rule. It does not mean Exfol has stopped being relational.

The comparison with Prolog needs care. SWI-Prolog supports higher-order calling
through [meta-call predicates](https://www.swi-prolog.org/pldoc/man?section=metacall)
and distinguishes [term unification, identity and variant comparison](https://www.swi-prolog.org/pldoc/man?section=compare).
Those operations do not constitute extensional equality of arbitrary predicate
definitions. The relevant contrast is Exfol's ordinary data interface for
association values, including higher-order construction, reversal and literal
matching, not a claim that Prolog has no higher-order facilities or term equality.
Prolog can also express relational arguments with different modes directly; an
Exfol-style callable-returning converse constructor is not a prerequisite for
that use. These observations alone establish no novelty claim against the wider
family of higher-order logic languages or meta-interpreters.

Research judgement remains open. The benefit is a terminating, inspectable identity
contract for represented programs, separate from optional interpretation and proof.
The cost is that familiar extensional identities need not be literal identities,
and representation-changing normalization can affect higher-order lookup. Evaluate
whether explicit semantic comparisons and useful construction normalization make
this distinction productive or burdensome in actual libraries. This example is
neither a declared positive result nor a failure of the experiment.

Native observations were reproduced with the shared detailed probe
(`/tmp/exfol-converse-observations.log`, `/tmp/exfol-converse-behavior.log` and
`/tmp/exfol-converse-preimage-witness.log`); no evaluator semantics were changed.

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

## Next implementation: core structural comparison

Next's literal matcher now builds a canonical finite description of the constructed
core structure. It renames association-local parameters, compares clouds as
unordered idempotent sets, preserves nested lexical scope, and substitutes used
closed captures by their values. Tuple index rows, shared parameters, nominal
identities and ordered application operands remain significant. Unrelated lexical
bindings and internal completion caches do not contribute to a callable key.

Comparison itself performs no application, materialization, recursion interpretation
or algebraic reduction. A captured identity applied inside a rule body therefore
remains distinguishable from directly returning the parameter. Existing eager
construction before comparison is separate from this literal contract. Generated
sharing and captured alternative sets use the ordinary structural source encodings
chosen by reconstruction, preserving key identity across inspection and reading.

The operational Haskell `Eq Value` remains separate for internal stores. The literal
comparator reuses it only on recursively closed rule-free data, where its result
agrees with canonical literal structure. It is not a replacement for scoped
callable comparison. Logical caller operands continue
to unify. Unsupported contextual captures, pending projections and unimplemented
expression forms retain a refusal boundary. In particular, an unresolved member
key is not evidence that a qualified member is absent. This is not general
alpha-unification of open terms or extensional equivalence checking.

Canonical binder search considers finite permutations to avoid depending on the
traversal order of an unordered input. Ordered patterns and uniquely keyed literal
input tables already determine the minimum correspondence, so those cases avoid
permutation search. General search can be factorial; the shared evaluation budget
may interrupt it without claiming inequality. No recursive program is unfolded.

Cloud consumers use the same positive duplicate proof before invoking callable
alternatives. They retain captured applicability and correlation, including when
independent captures happen to resolve to the same value. A finite structural
discriminator skips proved-distinct pairs; canonical keys are memoized only within
one comparison. Closed data conversion avoids per-child evaluator state actions,
but still checks finite structure. These optimizations do not execute closures or
interpret symbolic requests. See [the acceptance and review record](agents/work/next-canonical-equality.md).

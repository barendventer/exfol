# Relation values: literal equality and parameter scope

## Accepted comparison contract

Canonical literal equality for core relations is equality of their extensional
representations, respecting set semantics, scoped variables, joint constraints
and nominal identity. Core association application and capture-safe substitution
are not opaque symbolic interpretations. Materialization is always allowed,
including inside comparison and association key positions, when the resulting
extension is correct. It may be deferred to obtain useful refinements or refused
under resource limits; no position-based policy forbids it.

Complete behavioral normalization is not guaranteed. Unfinished comparisons retain
symbolic suspensions rather than returning inequality from differing rule syntax.
Redundant associations cannot distinguish relations with identical behavior.
Comparison may prove equality by comparing symbolic extensions and their joint
constraint contexts without enumerating a finite table of base values. Otherwise
it retains the unresolved obligation. A genuine distinguishing observation can
prove inequality. Quotations and specialist descriptions remain literal data under
their stated contracts; this does not require implicitly interpreting arithmetic,
I/O, induction or recursion.

See [core reduction and replacement](core-reduction-and-replacement.md). The
implementation described below is incomplete against this accepted contract.
Statements about its structural shortcuts describe current behavior, not permission
to reject eventual sound extensional replacement.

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

Explicit precedence remains meaningful: `P.else(f, g)` gives `f` priority
(`P` is an explicitly imported prelude). The planned
`function` first-match policy must select behavior during construction, yielding
ordinary relational data; discarded ordering is not part of the resulting value.
The keyword's runtime behavior is not implemented yet. Effects such as `new` are
resolved during construction, before comparing the resulting association sets.

## Literal equality versus interpretation

The following Original-prototype example records a structural comparison gap;
its syntax and observed behavior are not Next requirements. That implementation
distinguishes these keys, despite their
matching input/output behavior:

```exfol
first = {?x => [?x, ?x]}
second = {?x => [?x, ?x]; 1 => [1, 1]}
registry = {first => true}
assert empty registry(second)
```

The current implementation lacks the absorption rule for the redundant second
association. Its structural mismatch is an implementation gap against the accepted
contract; it must establish a genuine difference or suspend, rather than treating
the extra redundant association as distinguishing behavior. Nominal tags compare by identity, including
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
case. The original mismatch requires an independently justified distinguishing
observation; differing canonical syntax alone is insufficient.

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
it; perpetual refusal is not a semantic requirement. The second self-match is consistent with equality. The first mismatch needs
a behavioral distinction; its different stored shape alone is not sufficient. The independently reconstructed-value refusal described above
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
The current implementation materializes during construction; comparison is also
permitted to materialize retained core applications. Its failure to do so is a
support limitation, not a semantic prohibition. Rendering is also
too late to establish this boundary, since callers may compare a computed value
before printing it.

The `computed relation literal comparison` regressions cover inline and named
calls, singleton and multirow results, inlined scalar/callable captures, shared
hidden variables, retained exclusions and mixed completed/stopped alternatives.
Reconstructed captures retain correlation across later calls, and a second
reconstruction preserves the canonical source. No printer change is needed for
these cases.

Core relation normalization must preserve behavior under replacement by an
established extension. A differing stored definition alone cannot establish a
higher-order key mismatch when sound core reductions might equate it. This does
not require deciding every behavioral equality: the mandatory procedure terminates
by retaining symbolic obligations when its reasoning or budget is insufficient.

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

Research judgement remains open. The experiment seeks inspectable extensional
relation data with terminating, conservative comparison. Useful normalization and
honest suspensions must uphold that contract; implementation-specific structural
mismatches are not a research result establishing semantic inequality.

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
values and the [round-trip invariant](inspection-round-trip.md). Reconstructing a relation key must preserve its meaning and stable canonical
round trips. Sound core normalization, including extensional replacement, must
not change lookup identity. A structural comparator that rejects such a replacement
has a correctness gap, rather than establishing a new semantic distinction. Encoding version compatibility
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

The current structural comparison path performs no application or materialization.
It can therefore distinguish an unreduced captured identity application from directly
returning the parameter. This is an implementation limitation to correct by core
reduction or suspension, not a restriction on permitted comparison. Specialist
recursion interpretation and algebraic reduction remain separate. Generated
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

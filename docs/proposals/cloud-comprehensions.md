# Cloud comprehensions and scoped result collection

> **Accepted semantics; initial Next implementation:** syntax, finite solving and
> reusable quantified suspensions are implemented. Everything remains experimental;
> no stable standard is offered. The user selected all-satisfying-assignment
> semantics on 2026-12-11. Lack of an operational rule is allowed: preserve the
> quantified expression as reusable suspended work. See support limits below.

## Syntax

```text
collect head from {
  condition;
  anotherCondition;
}
```

`collect` and `from` are reserved words. There is no `for` clause,
implicit iterator, new matching operator or alternative meaning of `:`.
The braces following `from` delimit a constraint context; they do not construct
an ordinary cloud. The complete expression denotes a set-valued collection.
Proved finite images can become ordinary clouds; unresolved or potentially
infinite images retain a symbolic comprehension rather than a fabricated finite
cloud.

```text
collect x from {
  ?x : eq x ...{1;3;5};
   x : eq x ...{1;2;3};
}
# {1;3}

collect x from {
  ?x : eq x (existingRelation existingArgument);
}
# Collect the existing call's returned alternatives without changing its API.

collect (x => x) from {
  ?x : eq x ...{3;5};
}
# {3 => 3; 5 => 5}
```

`eq` in these examples is an explicitly supplied ordinary relation implementing
literal matching/equality. Comprehensions neither implicitly import it nor give
its name special treatment. For example, `eq = ?a => a => {};` is a suitable
example definition. The parser accepts this syntax; solving support is stated
below rather than inferred from syntactic acceptance.

## Why a scoped expression form

Application distributes over the alternatives of its argument before binding
its parameter. Thus `(?x => {x})(...{3;5})` returns `{3}` and `{5}` separately.
Producing a callable for each answer does not merge the separate invocations.
Braces around the original expression, `{...{3;5}}`, gather its returns, but an
ordinary library relation cannot introduce that boundary at its caller's site.

The comprehension provides a scoped collection boundary, local logical binders
and a projection. It does not capture the incidental current solver queue,
retroactively merge different outer invocations or expose private engine state.

## Constraint body

The body uses existing constraint-context semantics:

- Every clause must succeed. Semicolons conjoin requirements rather than offer
  alternatives. Empty body is vacuous success.
- `{}` is a successful value and satisfies a requirement. `...{}` has no results
  and refutes the dependent candidate. Ordinary `false`-like values have no new
  privileged interpretation.
- All compatible alternative refinements survive jointly. Incompatible witnesses
  cannot discharge different clauses. Neither first-success selection nor
  independent per-variable candidate sets implement conjunction.
- `not` works in guards with its existing complement/definedness semantics.
  Unresolved negation is unresolved, not proof of failure or absence.
- Clause order is not a new evaluation-order contract. Refinement discovery may
  change scheduling or intermediate source, not solution-space meaning.

The body is conceptually the same joint success requirement as the existing
complete-product constraint context. This is not permission to lower it through
independent existence checks or double negation if that loses positive
refinements. Establish actual semantic equivalence with regression tests. If
current constraint handling fails those tests, fix the general mechanism rather
than invent comprehension-specific truth or witness rules.

Examples, using the same `eq`:

```text
collect 3 from {}                 # {3}
collect 3 from { {}; }            # {3}
collect 3 from { ...{}; }         # {}
collect ...{} from {}            # {}: the head produces no members
collect {3;5} from {}             # {{3;5}}: one nested cloud member
collect x from {
  ?x : eq x ...{3;5};
  not (eq x 3);
}                                # {5}
```

A required expression with many successful alternatives may contribute
refinements but does not itself become the projection. Duplicate proof paths do
not create bag multiplicities. An unresolved clause never counts as an exhausted
or failed search.

## Binding and projection

`?name` introductions directly in body expressions belong to the comprehension,
including introductions within a clause's guard expression. A name is available
in its introducing clause, later clauses and the head. Reject references in an
earlier clause to names introduced only later; reject reintroduction/shadowing of
visible names as in the existing lexical policy. The textually earlier head is
resolved after the body scope is established.

The head may use these names and outer captures. It does not introduce additional
comprehension-local names. An association or quotation nested in either body or
head retains its own binder/stage rules: do not collect its formal parameters as
comprehension locals. Nested comprehensions also own their own introductions.
Comprehension-local names do not become lexical names outside the expression;
escaping logical values retain identity, sharing and constraints.

The head is an arbitrary expression. Its returned values become members, without
recursively precipitating a returned cloud. Association-valued heads construct
relations with ordinary many-to-many set semantics and no implicit precedence.

For example, nested collection can express grouping without a grouping primitive:

```text
groupBy = ?keyOf => ?items =>
  collect (key => (
    collect member from {
      ?member : eq member ...items;
      eq (keyOf member) key;
    }
  )) from {
    ?candidate : eq candidate ...items;
    ?key : eq key (keyOf candidate);
  };
```

A multivalued `keyOf` permits membership in several groups. Complete group
membership requires the same completeness obligations as any other collection.
Duplicate keys/identical group associations coalesce under existing equality.
No count, ordering, bag or SQL NULL semantics are added.

## Outer contexts and correlations

Outer variables remain correlated parameters. Collection is relative to their
meaning in the current caller, not the union of incompatible caller assignments.
If a collection depends on an unresolved outer variable, preserve the dependency
rather than replace it with an unconditional union of all possible members.
Refinements in body alternatives must not destructively select one assignment
for a shared caller variable. Retain dependent alternatives in the existing joint
context model; later caller refinements can narrow or refute them.

This is not a module sealing/import boundary. No automatic refreshing of outer
variables or nominal tags occurs. Pure collection builds values and symbolic
requests; it does not execute I/O. Hygienic elaboration and resumed work must not
replay `new`, `free` or resolved nominal occurrences.

## All-satisfying-assignment semantics

The user selected this interpretation on 2026-12-11. A comprehension denotes the
image of its head across **all satisfying assignments of its local logical
variables**, relative to the outer context. It is not a package of whatever
answers a particular solver happened to enumerate, nor one arbitrarily selected
assignment. Proof paths, enumeration order and solver representation do not
change its denotation.

Schematically, for a fixed admissible outer assignment rho:

```text
collect H from { C1; ...; Cn; }
  denotes { v | some joint local assignment sigma satisfies every Ci,
                and H under (rho, sigma) returns v }
```

The collection ranges over local assignments; membership has an existential
witness, while an exact completed cloud must account for every resulting member.
Joint satisfaction and head returns use the existing semantic profile. This
equation is not an algorithm, a requirement to enumerate every variable domain,
or a new operational meaning for unresolved conditions.

In particular:

```text
collect x from { ?x; }
# Universal collection of admissible values: retain symbolically.
# Neither {}, one chosen witness, nor a cloud containing one unknown member.

collect x from {
  ?x : eq x ...{1;3;5};
  x : eq x ...{1;2;3};
}
# {1;3}, once the complete finite image is established.

collect 3 from { ?irrelevant; }
# {3}: an unrestricted local does not make a constant image infinite.
```

There is no requirement that the mandatory evaluator have operational semantics
for every admitted comprehension or consumer of it. Preserve the expression,
its local quantification, captures and constraints when no sound terminating
reduction is available. A suspended universal collection must not masquerade as
a concrete infinitary cloud, or acquire `{}`'s failure behavior by default.

The alternative of only collecting returned alternatives while retaining an
unrestricted local as one unknown member is not the selected comprehension
contract. Ordinary cloud construction retains its existing meaning. A singleton
cloud containing a logical variable and a collection of every substitution for a
local variable must remain distinguishable.

A possible future selector is `subcloudOf (collect x from { ?x; }) y`. If
`subcloudOf` explicitly requires cloud arguments, every such cloud is a subcloud
of the universal collection. Atoms must not pass vacuously because an attempted
precipitation has no outputs. This is a proof/acceptance target, not a claim that
current `subcloudOf` implementations can consume symbolic collections. Refusal
to establish that universal property retains the obligation; it is not failure.

## Completion, reverse use and reconstruction

A known member is not proof of exhaustive membership. Unresolved body or head
computation retains a reusable collection expression with its known work, scope,
correlations, restrictions and established identities. Do not report a completed
cloud containing only the members discovered so far. Distinguish that stopped
work from ordinary successful cloud values containing logical variables. Do not
replace all-local-assignment collection with one existential symbolic member.

Further refinements narrow the existing joint solution space. Never freeze an
intermediate enumeration into an unconditional value or broaden existing
variables to recover discarded answers. Concrete clouds are finite sets;
potentially unbounded work remains symbolic. Mandatory evaluation terminates;
resource limits are not proofs of emptiness or divergence.

Reverse matching against a complete cloud requires whole-membership reasoning,
including absence of extra members. Preserve unknown remainders and completeness
obligations. Do not replace the solution space with one satisfying producer or
categorically ban reverse use. General reverse solving may remain an acceptance
gap with honest reusable work.

Source reconstruction must preserve meaning and stabilize after the second
round trip. A residual collection must be ordinary usable source, not private
engine state. Concrete results may print as ordinary clouds; retaining the
comprehension spelling is not an equality requirement.

## Grammar draft

Add a comprehension alternative to `<atom>`:

```bnf
<comprehension> ::= "collect" <expression> "from" "{" <conditions> "}"
<conditions> ::= ε | <expression> ";" <conditions>
```

`from` is reserved and terminates the head expression. Every body expression is
followed by a semicolon; an empty body is allowed. Existing application,
association, constraint and precipitation precedence is unchanged. Association
heads may be parenthesized for readability. `for` and `where` are not introduced
or reserved. Comments and annotations retain their ordinary parsing rules where
expressions support them; do not add a hidden declaration language inside the body.

## Implemented support and remaining obligations

The initial Next implementation uses explicit `Collect` nodes in surface and Core
syntax. It folds finite body alternatives through the existing guard/admission
solver, preserving their joint substitutions, then materializes the complete
closed head image. An unrestricted local can be irrelevant to a closed constant
head. Open head variables are not replaced by existential witnesses.

The mandatory algorithm traverses finite clauses, finite admitted branch lists
and finite head alternatives, with all recursive semantic calls consuming the
shared reduction budget. It does not attempt unrestricted domain enumeration.
Pure allocation-free query collections have reusable source at supported budget
cuts. Reconstruction preserves local binder ownership and outer captures.

Current verified support includes finite intersections, constraints in either
finite discovery order, grounded negative guards, relation-valued heads, closed
callable heads, duplicate elimination, nested inline grouping, constant images
of unrestricted locals and later refinement of captured outer parameters.
Universal collections, head-carried unresolved restrictions, known members plus
unfinished remainder and inverse obligations retain the whole quantified source.

Initial conservative limits remain:

- Allocating computations, pending captures and returned closures whose bodies may
  allocate remain symbolic before execution. The preflight reuses the shared
  matching-allocation traversal; it never assumes an unresolved binding is pure.
- Unresolved outer logical dependencies and non-ground disequalities remain
  symbolic until sufficient supported refinement becomes available.
- General inverse reasoning, universal-membership/subcloud proofs and arbitrary
  finite-domain enumeration are not implemented by this feature.
- Inline finite nested grouping passes, but the reusable `groupBy` example above
  with computed keys still suspends. Its real expected-result acceptance test is
  retained in `next-prelude-tests`; refusal does not complete that capability.
- Allocation-free query checkpoint certification does not extend to general
  declaration/module checkpoints or arbitrary captured/imported computations.

The legacy prototype is unchanged. Basic finite support is implemented, not the
complete comprehension solver. Preserve the following acceptance obligations as
solver capabilities expand:

1. **Freeze acceptance fixtures for the accepted contract.** Record
   syntax, scope and constraint equivalence. Distinguish universal collection from
   a singleton unknown, test constant heads with unrestricted locals, and test
   complete finite projection versus unresolved quantified obligations. Add motivating collection,
   intersection, guards, relation generation and nested grouping fixtures, plus
   tests distinguishing outer captures from local alternatives and logical
   values from unfinished work. Separate required solver gaps from regressions.
2. **Surface, scope and reusable source.** Add the AST/parser/printer form and
   explicit binder ownership. Cover all syntax traversals, free/captured-variable
   discovery, substitution, alpha-renaming, quoting/interpolation and reserved
   names. Add stopped-source reconstruction from the outset. Decide Core lowering
   from a proved scope-preserving expansion; otherwise retain an explicit
   collection form rather than use an unsound sugar shortcut.
3. **Finite runtime support and constraints.** Use shared solver APIs and
   branch-local contexts; preserve full joint constraints and local/outer
   identity. Demonstrate completed finite examples, contradictory bodies,
   duplicates, head failure and nested clouds. Compare conjunction with the
   existing constraint mechanism, including guard negation and reversed discovery
   order. Document the finite traversal/decrease argument and budget accounting.
4. **Incomplete and reverse obligations.** Every tested reduction cut must retain
   reusable residual source; resume after further refinement and verify semantic
   meaning/canonical round trips. Cover known members plus unfinished remainder,
   nested collections and nominal allocation without replay. Exercise whole-cloud
   equality and constraint refinement from both sides; report remaining required
   inverse cases as gaps instead of false failures.
5. **Tooling and integration.** Update shared highlighting, CodeMirror, desktop
   and agent probes through common semantic APIs. Add a discoverable example and
   process-boundary tests. Run focused native suites, broad relevant regressions,
   actual Wasm checks and bounded desktop checks where affected. Obtain
   independent conformance/maintenance review before reporting the milestone.

The coordinator owns design/acceptance integration; runtime and tooling writers
receive explicit disjoint file scopes at implementation time. Cross-boundary
review is independent. No host implementation of example-specific query logic.

Acceptance includes finite collection, intersection and joins, projection,
nested collection/grouping, `not` guards, closure over association/module values,
shared captures, no shadowing, no implicit precipitation, body/head absence,
positive versus unresolved existence, universal versus singleton-variable
collections, finite images of unrestricted locals, symbolic collections without
operational rules, reverse remainder preservation, every supported stopped-source
cut and repeatable canonical reconstruction.

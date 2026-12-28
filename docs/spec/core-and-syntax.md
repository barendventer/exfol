# Core concepts and shared syntax

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Scope and status

Exfol names the language family, not the eventual individual languages. The
family shares syntax and a core prelude. A semantic profile identifies the
partial-function semantics, solver and evaluation policy of a member. This is
an initial specification draft, not a replacement for the prototype contract.

Accepted directions are inspectable choices, indexed tuple/array relations,
higher-order associations, explicit completeness constraints and a shared prelude.
Braces construct inspectable choice values, generalizing relation notation.
The upcoming redesign selects declarative `any`/`all` forms, non-strict
application and noncallable clouds (decision 2026-12-22). Callable members of a
cloud require explicit exposure before application. `match`, `collect`,
`anything` and `infallible` remain reserved; the last two have no selected meaning.
See [the application transition](application-and-construction.md#selected-redesign-and-current-implementation)
and [reserved words](reserved-words.md). Detailed grammar and matching rules for
this coordinated redesign remain pending. Examples below retain the current
prototype's `...` and comprehension syntax until migration.

## Selected construction contract

The [selected application redesign](application-and-construction.md#selected-extension-redesign-2026-12-27) governs future implementation: bare clouds are noncallable; `any` exposes alternatives and `all` collects them, with variance-sensitive matching. Parenthesized products are removed; brackets require joint field existence and elaborate to indexed clouds. Sparse indexed clouds remain expressible directly. Cloud is neutral about mathematical foundations; see [self-membership research](../proposals/cloud-self-membership.md). The legacy callable-cloud, precipitation and product examples below are migration reference only, not target laws.

## Literal atoms and explicit interfaces

Literals remain opaque atoms, distinct from modules and relations. A bare literal
has no implicit module members or automatically supplied module interface.
Programmers may explicitly construct a module around a value or logical variable;
parameterized standard-library modules may provide such wrappers. For example,
`string("blade").append("runner")` illustrates a possible wrapper interface,
not an implemented library or additional syntax guarantee. The wrapper is a module;
the underlying literal remains an atom. This does not change the separate
[symbolic-expression protocol](symbolic-expressions.md).

## Expressions with alternatives

A choice is an ordinary inspectable value containing alternatives. Selecting
from it produces branches; failure eliminates a branch. Tuple/array construction
exposes indexed associations and may retain partial values when a field's
association produces no output. Completeness is an explicit property, not automatic
annihilation of the containing relation. Shared variables and constraints must
preserve correlations across alternatives. Choices are untagged alternatives, not
implicit disjoint sums whose constructors label each alternative.

## Clouds and precipitation

The following precipitation examples describe the pre-migration prototype.

A **cloud** is an inspectable collection: an ordinary value containing
alternatives. Braces construct clouds. **Precipitation**, written prefix `...`,
exposes a cloud's members as result alternatives. The older descriptive terms
"choice value" and "selection" refer to these same concepts. Neither term adds
a runtime operation.

Precipitation is not a range or enumeration operator: it specifies membership-based
alternatives, not an ordering, traversal strategy or eager materialization. A
generator may implement observation without becoming the cloud's denotation.
Repeated members are idempotent under set semantics.

Braces construct a cloud:

```text
{ x; y; z; }
{}
{ input => output; otherInput => otherOutput; }
```

A cloud of associations constitutes a relation. Optional trailing semicolons are
permitted. Empty choice `{}` is itself a value, usable
as an association endpoint and matchable as data. It has no alternatives when
selected. Constructing it does not itself fail.

The precipitation syntax is prefix `...`, adjacent to its operand and
binding more tightly than ordinary application:

```text
...inputs
...{3; 4; 7}
...(makeChoices x)
r ...inputs                 means r (...inputs)
```

`...` is a primitive expression operation, not a first-class relation or an
argument-spreading convention. It selects one level of alternatives; it does
not recursively flatten nested choice values. `choose` was a discussion name,
not an additional accepted source spelling. For example:

```text
...{}                       produces no alternatives: failure
...{3; 5}                   produces alternatives 3 and 5
...{ {}; {3; 5} }            produces {} and {3; 5} as values
```

A solver's alternatives for a variable assignment are not automatically a choice
value: either `x = 3` or `x = 5` differs from `x = {3; 5}`. Explicit selection
keeps these levels distinct. Applying a relation explores its association
alternatives; selecting a choice of relation values first is another level.

### Why precipitation is primitive

The singleton extractor `{?x} => x` does not replace `...`. Cloud patterns match
the whole cloud: it unwraps `{3}`, fails on `{}`, and fails on `{3; 5}`. Multiple
solutions for `x` describe multiple singleton clouds, not the members of one
larger cloud. Conversely, reversing `?x => {x}` gives that same singleton
extractor. Converse reverses existing associations; it does not merge singleton
inputs into an arbitrary cloud or supply a membership operation. Defining the
relation between every cloud and each of its members would already require the
capability being sought. Keep explicit one-level precipitation rather than
claiming either construction implements general cloud elimination.

### Historical rationale for directly callable clouds (superseded)

A cloud of associations is a relation, so ordinary application explores its
applicable associations without requiring precipitation at every call site:

```text
{1 => 3; 1 => 5}(1)          produces 3 and 5
```

This is relational lookup, not implicit recursive precipitation. A nested cloud
of relation values is a different level of data:

```text
...{{1 => 3}; {1 => 5}}(1)   explicitly exposes the two relations to application
```

Do not infer automatic descent through nested clouds from the direct-call rule.
The application and precipitation rules should preserve this distinction; the
examples here state the design rationale, not a claim of complete implementation
parity for every nested form. This convenience is justified by associations being
the constituents of relations, rather than by arbitrary container overloading.

Runtime representation is implementation-defined. A generator is a useful
recommendation for incremental observation, not a language requirement. Choices and relations denote sets: repeated identical members are idempotent.
Implementations may generate duplicates internally, but multiplicity must not
affect semantic observations. Bags with meaningful multiplicity require an explicit
library representation. Enumeration
order is implementation-dependent; fairness guarantees belong to semantic profiles.
Concrete alternatives are finite. Infinite domains and ranges remain finite
symbolic descriptions, not non-symbolic infinite generators. Distribution such as
`{x => ...{y; z}}` into `{x => y; x => z}` preserves relational meaning and scope.
First-result observation does not imply left-biased overlay. Exhaustion,
unresolved work and proved divergence must not be conflated.

## Historical product notation (superseded)

Use `(x, y, z)` as the shared notation for tuple/array products, with `()`
as the empty product and `(x,)` as a singleton product. The
[expression grammar](grammar.md) specifies grouping and precedence.
Brackets `[x, y, z]` additionally require all field computations to succeed,
through the complete-product sugar in the [construction contract](application-and-construction.md#complete-product-sugar).
`[x, y] : d` conjoins `d` with those implicit requirements. `[]` succeeds as `{}`.
Both forms yield ordinary indexed relations; brackets add no value category.
Length, indexing and updates still need library interfaces.

For determined successful components, `()` is the empty product: one successful
unit value. Empty choice `{}` is also a value; selecting it produces no branch.
Direct fields contribute indexed associations:

```text
({a; b}, c)       stores a choice value at its first index
(...{a; b}, c)    stores both a and b at its first index
(a, {})          retains a field returning an empty choice
(a, ...{})       retains only the association for the first field
```

Curried constructors can instead produce complete alternative arrays by requiring
each supplied argument before construction. The [application and construction
contract](application-and-construction.md) states the required laws, including
`()` denoting `{}` and absent trailing fields denoting shorter arrays.

These examples do not impose eager execution. An unresolved field is not proved
absent and must retain its computation and constraints. Complete-product contracts
can explicitly require all intended positions to have outputs.

Tuple/array syntax must have the semantics of sugar over an array relation;
there is no separate primitive tuple value semantics. The precise index,
extent and representation protocol remains to be specified. Missing entries do
not eliminate the other associations. An empty choice stored in a field remains
a successful value. Logical conjunction therefore cannot be defined merely as
construction of a tuple of tests. See [structural folds and allOf](structural-recursion.md).

## Associations and relation construction

Associations relate any admitted values, including relations and singleton
associations. Local parameters bind across input, output and constraints;
captured variables retain their enclosing identity. Fresh match parameters and
shared logical variables remain distinct concepts.

Generalizing braces makes a relation construction a sum of association
expressions. A profile must define how those alternatives become an inspectable
relation, how lookup explores applicable associations, and how input/output
alternatives inside an association elaborate. These cannot be inferred solely
from the delimiter choice.

An empty relation and failed evaluation remain distinct: `{}` is the empty
relation value, while `...{}` has no alternatives. Matching a supplied empty
choice is different from observing that a computation has no outputs. The latter
requires negative constraints, and unresolved work is not evidence of absence.

Likewise, interpreting the ordinary rule `{?a => ?b}` as a completed broad
relation must remain distinct from an unresolved constrained remainder describing
possible subsets. Inference retains this variable-based remainder until constraints
exclude it; it does not default to a minimal relation. See [symbolic synthesis remainders](../relation-synthesis.md#accepted-direction-constrained-symbolic-remainders).

## Symbolic numeric layer

Numeric literals and arithmetic expressions use the [symbolic numeric contract](numeric-symbolic-layer.md).
Binary, Peano and machine-oriented representations are optional views or execution
representations, not fixed encodings required of every numeric value. Interpretations
and conversion relations must preserve their stated meaning and residual constraints.

## Logical variable construction

`free` creates a fresh anonymous unrestricted logical variable within a module
context. `x = free;` is ordinary binding of that result, not special declaration
semantics. Aliases preserve the variable's identity; independent `free` occurrences
create independent variables. Association-local `?x` binders remain distinct.
Static namespaces cannot retain open logical variables. Module sealing closes
the context collecting their refinements.

A variable may also appear as a constraint. Its existence condition remains
contingent and shared; lack of a refutation does not make it an erasable tautology.
A cloud containing a variable is different: the cloud itself remains a value even
when a member disappears. See [free variables used as constraints](../next-constraints.md#free-variables-used-as-constraints)
for input/output examples and the distinction between intended semantics and
verified evaluator support.

## Core prelude and evaluation hooks

The prelude uses [explicit ordinary imports](standard-library.md); no implicit
prelude or suppression pragma is part of the language.

Aim to express composition, overlay, converse, selectors and other combinators
as higher-order prelude relations instead of fixed combining syntax. Identify
an irreducible construction/observation kernel before removing primitive forms.
Higher-order associations alone do not establish that every combinator is
expressible with the required solving and inspection behavior. The prototype's
[library-operator experiments](../library-operators.md) record the current gaps.
Whether familiar operator notation desugars to qualified prelude calls remains open.

Symbolic application, self-reference, quotation and evaluation requests should
have blessed expression protocols exposed through the core library. Expression
construction and interpreter relations are distinct from the evaluator policy
that executes requests. `reduce` may become one of those expression forms;
its current 128-level allowance and structural-decrease check are prototype
policy choices, not the definition of family-wide symbolic computation.

## Semantic profiles and shared guarantees

The [solver and evaluator contract](solver-and-evaluator-contract.md) gives the
shared conformance rules, independently of implementation architecture.

Each family member must specify:

- What failure, partiality, divergence and unresolved computation mean, and how
  each interacts with sums, products, lookup and negative observations.
- What progress or fairness guarantees hold while observing set-valued clouds;
  enumeration order is implementation-dependent and multiplicity is not semantic.
- Which analysis and evaluation operations must terminate, which may suspend,
  and what additional execution policies can be selected explicitly.
- How constraints propagate, scopes close and nominal identities are allocated.
- Which prelude equations hold, and what evidence justifies normalization and
  comparisons. Shared names cannot promise laws invalid in a member's semantics.

The common design target remains inspectable relations and reconstruction that
preserves meaning within the extraction scope, with a stable second round trip.
Literal representation equality is distinct from interpreted semantic equality.
Mandatory analysis terminates; a profile may additionally offer explicitly
selected execution without that guarantee. Diagnostics do not change values.

## Next specification decisions

Complete expression-node APIs and the initial executable prelude. Solver power
may grow; soundness and the core prelude conformance cases are the common contract. Enumeration order is implementation-dependent.
The [grammar](grammar.md) distinguishes the selected migration from legacy productions; precise new precedence remains open.
Specify the common product
interface before choosing its relational representation. Finally, state the
minimal kernel and derive the core prelude, testing its laws under each intended
semantic profile. Existing prototype syntax remains unchanged during this work.

Quotation and interpolation use `'(...)` and `$(...)` respectively; see
[symbolic expressions](symbolic-expressions.md). Domain-specific symbolic values
expose quotations under ordinary standard-library keys through associations.
There is no separate atomic-symbol literal syntax.

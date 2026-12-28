# Core concepts and shared syntax

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Scope and status

Exfol names the language family, not the eventual individual languages. The
family shares syntax and a core prelude. A semantic profile identifies the
partial-function semantics, solver and evaluation policy of a member. This is
an initial specification draft, not a replacement for the prototype contract.

The selected [application and construction contract](application-and-construction.md) governs Next migration. Clouds are noncallable; `any` and `all` have variance-sensitive exposure and collection roles. Parenthesized products are removed. Cloud terminology is neutral about mathematical foundations. Prototype behavior is historical evidence, not target acceptance.

## Literal atoms and explicit interfaces

Literals remain opaque atoms, distinct from modules and relations. A bare literal
has no implicit module members or automatically supplied module interface.
Programmers may explicitly construct a module around a value or logical variable;
parameterized standard-library modules may provide such wrappers. For example,
`string("blade").append("runner")` illustrates a possible wrapper interface,
not an implemented library or additional syntax guarantee. The wrapper is a module;
the underlying literal remains an atom. This does not change the separate
[symbolic-expression protocol](symbolic-expressions.md).

## Clouds and precipitation

Braces construct ordinary clouds. The heading retains the historical term for incoming links; expression precipitation is retired in the selected migration. `any {3; 5}` exposes 3 and 5; `any {}` has no results, whereas `{}` is a successful empty cloud. `all` collects an extension under the selected variance contract. Ordinary cloud equality is insensitive to order and duplicate members, unlike quoted construction syntax. A cloud of associations requires explicit exposure: `(any {1 => 3; 1 => 5}) 1`. Exposure is not recursive flattening or mandatory enumeration. Intensional clouds remain values distinct from suspensions. Preserve correlations and distinguish unknown completeness from established absence.

## Complete products

Brackets elaborate to ordinary indexed clouds with jointly required field existence. Sparse indexed clouds are expressible directly. Fields may have multiple outputs; direct construction does not implicitly distribute into Cartesian products. Parentheses group expressions only. See the [application contract](application-and-construction.md) for elaboration and unresolved contravariant details.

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
- What progress or fairness guarantees hold while observing clouds;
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

Quotation preserves raw syntax; active escapes alone cross staging boundaries. Quotation and interpolation use `'(...)` and `$(...)` respectively; see
[symbolic expressions](symbolic-expressions.md). Domain-specific symbolic values
expose quotations under ordinary standard-library keys through associations.
There is no separate atomic-symbol literal syntax.

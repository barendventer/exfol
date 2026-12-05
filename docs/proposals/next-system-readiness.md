# Language feature audit and next-system readiness

This is an audit of the accumulated family specification, not a new semantic
profile, roadmap commitment or claim that its features are implemented. The
recommendation is to begin the next implementation with a deliberately small
kernel and settle the contracts below through early end-to-end examples. There
is no evident need for another broad language feature before doing so.

## Feature inventory

| Facility | Current role | Implementation classification |
| --- | --- | --- |
| Associations and higher-order matching | Relate any admitted values, including relations | Fundamental value and matching machinery |
| Choice construction and explicit `...` | Store alternatives as data; select one level | Fundamental semantics, with generator/storage choices left to implementation |
| Application | Match associations and retain result alternatives/constraints | Fundamental observation operation |
| Parameters and `free` | Local binders versus shared logical variables | Binding/freshness machinery; not interchangeable |
| Constraints and `not` | Restrict joint solution spaces; retain negative obligations | Core constraint semantics plus extensible solving rules |
| `new` | Nominal identity | Small runtime capability with allocation provenance |
| Tuple/array notation | Indexed relations, potentially partial | Intended sugar; exact elaboration still needed |
| Namespaces and `=` | Lexical organization and name-keyed interfaces | Elaboration plus lexical binding rules |
| Module construction, import and `fresh` | Sealing, context isolation and nominal instantiation | Compilation/boundary machinery; not merely a value constructor |
| Quotation, `$()` and `~()` | Scoped expression data, value embedding and tree splicing | Sugar over a specified hygienic expression protocol |
| Structural folds | Bounded/descent-justified recursion requests | Small generic evaluator support with derived library schemes |
| Numeric/string layers | Explicit interpretations and representation relations | Prelude protocols and replaceable accelerators |
| Solver/evaluator backends and probes | Different proof/search/execution strategies | Host interfaces preserving common contracts |

## Contracts to settle early

### 1. Choice construction and indexed values

The [application and construction contract](../spec/application-and-construction.md)
now settles direct indexed construction versus curried alternative construction.
Array fields accumulate associations; successful-argument requirements make
curried constructors exclude missing argument results. Empty tuple and empty
choice coincide, and no hidden extent distinguishes an absent trailing field
from a shorter array. These choices need implementation conformance tests, not
another strict-product primitive.

Finite choices and relation collections denote sets. Duplicate generation may
be an internal implementation detail but cannot change semantic observations.
Complete-product brackets now add a whole-value conjunction guard; see the
[construction sugar](../spec/application-and-construction.md#complete-product-sugar).

### 2. Binding, captures and active input expressions

[Parameter introduction and lexical captures](../spec/bindings-and-captures.md)
are specified: `?x` introduces and ordinary `x` references. The scoped core must
enforce these invariants before optimization; diagnostic names are not identities.

Nested associations and reverse applications in input position are necessary
for core library functionality. The standard requires soundness, terminating
mandatory reasoning and sufficient capability for the executable core prelude,
not a fixed list of patterns that all solvers must decide. Implementations
record their evolving solving power and preserve unresolved matching obligations.

### 3. Actual kernel and observation APIs

The documents aim to derive composition, overlay, converse, selectors and recursion
schemes but do not yet enumerate the operations allowed in those derivations.
Specify ordinary observation of associations/choices, expression-node observation,
scoped equality, guard success and negative obligations, and the generic recursion
request/descent protocol. Choose the smallest usable bootstrap library alongside
the IR. Otherwise it is easy to hide a missing primitive in a library name.

One explicit gap is converse: it is an ordinary relation transformation in meaning,
but deriving it still needs association observation/construction and binder-safe
scope transformations. Composition and overlay also need materialization of their
results, not merely equivalent lookup wrappers. Keep a justified accelerator or
kernel operation when derivation has not been demonstrated; do not make removal
of a useful primitive an article of faith.

Quotation's constructor/observer protocol needs enough detail for a program to
build the same scoped data that quotation syntax builds. Value embedding, scoped
subtree splicing and literal quoted variables have different roles and must not
be merged into one unsafe substitution operation.

### 4. Required checking and source-level assertions

Specify which uses are requirements on a module's context, what happens when a
named computation is proved to have no results, and which obligations must be
proved at sealing. The prototype's empty declarations and assertion syntax are
not present in the new family grammar. The subsequent decision is that a proved no-result initializer such as
`foo = uppercase(5)` should produce a static warning even without assertions.
Required checking boundaries may separately reject it. The [annotation protocol](../spec/annotations.md) supplies the assertion API
without conflating that warning with a failed proof requirement.

This concerns a computation with no results. Binding the successful value `{}`
is a different situation and must not become an error merely because the value
is an empty relation/choice. The original permission to name an empty relation
must be reconsidered under this distinction rather than copied mechanically.

We need ordinary testable literal equality and explicit expectations about failure,
success and unresolved work from the first implementation slice. These are now expressed through the annotation checking protocol. Merely defining an unused assertion relation does not require
its application to succeed or make it a static obligation.

### 5. Module boundaries and allocation identity

The ownership/freshening contract is useful and detailed, but the carrier of sealed
definition context is not fully chosen. Ordinary interfaces remain relations while
imports require sealing/ownership information. Specify whether that is an explicit
definition handle/protocol, construction-time metadata or another mechanism. Do not
let equal ordinary relation values behave differently under import solely because
of undocumented hidden provenance. Import is a boundary operation, so its static
inputs and certificates must be explicit in the design.

Pin down allocation occurrences for `new` and `free` in generators, specialization
and resumption. Existing no-replay and caller-argument identity laws supply the
requirements. Names/keys, nested module ownership and the project resolver can start
with simple concrete policies, without solving cross-version serialization.

## Features to keep as sugar or library definitions

- Parenthesized tuples/arrays must have sugar semantics over the chosen array protocol;
  completeness remains a selector, not automatic conjunction.
- Qualified namespace access should elaborate to the named member-key protocol;
  lexical resolution is still compiler machinery.
- `if`, `unless`, composition, overlay, Boolean encodings, function/injectivity
  properties and other selectors belong in the prelude where the kernel suffices.
  First-match or override constructors may need their own library elaborations;
  their behavior must not be confused with proving a property afterward.
- `allOf`, complete-value filters and additional recursion schemes should be
  derived. Complete-product `[]` is sugar, not a new primitive value category.
- Quotation and its escapes are syntax over scoped expression construction and
  matching. They need not introduce another arbitrary macro execution phase.
- Numeric operators and string operations are interpretation-specific library
  relations; native arithmetic and packed storage are replaceable specializations.

Do not merge `new` with `free`, or ordinary aliasing with module import. Their
identity and refinement behavior differs. Do not replace negative constraints
with search failure. These distinctions are semantic, not redundant syntax.

## Capabilities that can wait

Open recursion/`this`, substructural typing, user-defined rewriting, durable
cross-version archives, broad arithmetic proving, advanced Unicode operations,
fair scheduling and GenAI search are not prerequisites for the next core.

Explicit effect requests and handlers are already an accepted direction in
[the effects notes](../effects-and-self-hosting.md); the family spec does not yet
have a full effect protocol. That can follow pure examples, but the host/runtime
boundary should be planned so quotation, inspection and import do not execute I/O.
A REPL or test runner can initially observe returned values without adding a
special source-language entry-point construct.

## Recommended implementation sequence

1. Resolve the small semantic contracts above while building a scoped value/term
   IR and parser. Prioritize branch construction, captures and reconstruction over
   arithmetic or optimization.
2. Establish an executable conformance harness for finite choices, relation-valued
   keys/outputs, explicit selection, empty versus failed results, partial indexed
   values and joint variable refinement. Use expected source results and failure
   diagnostics, with round trips from the start.
3. Add quotation matching/splicing and the generic finite structural-fold protocol.
   Demonstrate allOf, complete-value filtering and derived higher-order operators.
   Treat relation-synthesis remainders as explicit residuals until sound refinement
   rules are available.
4. Exercise static namespace resolution and module sealing/generators, with alias,
   import, re-export and generativity checks. Use the prototype as a comparison
   where semantics agree, not as an oracle for deliberate family changes.
5. Add a small numeric interpretation, a finite-width addition relation and one
   nontrivial symbolic/constraint example. Then expand standard-library operations
   according to those examples' concrete needs.

This is sufficient to start implementation without further feature accumulation.
It is not sufficient to freeze every semantic choice or claim that all desired
library operators have already been derived from the kernel.

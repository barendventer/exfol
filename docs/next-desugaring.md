# Bootstrap desugaring and remaining shortcuts

`Exfol.Next.Core.lower` separates surface syntax from executable bootstrap core.
The pure evaluator consumes this core; it has no array or complete-product
constructors and no tuple-specific pattern matcher. Source syntax and quotation
payloads remain available to tooling through the original program.

## Arrays and complete products

`(a, b)` lowers to `{0 => a; 1 => b}`. Field alternatives accumulate at their
indices; failed fields contribute no association. No hidden length is added.

`[a, b]` lowers to the same relation with the whole-value condition
`not ...{not a; not b}`. Internal shared bindings evaluate each original field
once and retain its entire result set, including absence. Both construction and
the implicit check refer to those shared results. Generated identifiers inhabit
a separate namespace from source names and are lexically scoped. They cannot
capture a programmer's binding. This is not lambda application: selecting one
witness per field would incorrectly split a multivalued indexed relation into
separate products.

An additional source guard still guards the whole constructed value. Empty
brackets and parentheses both return the empty relation value; a missing complete
field eliminates the whole result. Returned empty relation values are present
fields. These distinctions follow from core choice/association/guard operations.

Pattern elaboration retains parameter-bearing fields as association patterns.
Matching the corresponding row establishes their existence. Independent field
computations use shared bindings and the same whole-value guard; references to
parameters introduced by the pattern remain deferred until matching. This is
context-sensitive elaboration, not a runtime array value category. The bootstrap
fragment cannot yet solve arbitrary dependencies between computed input patterns.

## Query-local introductions

Both pure query APIs resolve executable `?name` introductions into a fresh query
scope before `Core.lower` emits indexed rows. All ordinary references to that
name in the submitted expression share one variable, including references before
the introduction's textual position. Duplicate introductions and collisions with
visible source names are rejected. Another query starts a fresh immutable scope.

Explicit associations own their introductions, including whole-association guards;
query traversal does not hoist them. Annotations are transparent around a target,
but their arguments remain inert. Module bodies and quotation stages are not
traversed for query variables. This does not implement quotation execution.

Array desugaring is hygienic, rather than textual substitution of unresolved
binders. In `(?x, x)`, `x` belongs to the query before generated indexed rows are
introduced. Its explicit reference expansion is `({0=>x;1=>x}):?x`. In contrast,
raw `{0=>?x;1=>x}` places an introduction inside a source association; it is not
a spelling that moves the introduction to query scope. Tuple-generated rows do
not introduce new source scopes. After scope resolution, array and complete
product construction still use ordinary core associations and guards.

Query variable spellings are not returned as extraction-scope bindings.
Reconstruction therefore emits their scope explicitly, preserving identities,
constraints and stopped computations without assuming the original query's names
exist when the output is pasted elsewhere. The traversal and the number of
allocations are finite; it does not execute or replay source definitions.

## Ordinary relation matching

A cloud pattern matches an unordered set; an association pattern matches a row's
key and output in a shared parameter scope. The matcher explores all finite
correspondences, so arbitrary keys work as well as numeric indices. It no longer
requires array fields to be single-valued or singles out singleton clouds.
A pattern asking for a fixed number of rows is an exact set pattern, not a
subset query. A variable can instead capture an entire multivalued relation.

Closed pattern members are evaluated before matching when their dependencies
are available. Thus an association with a failed output disappears in a partial
pattern just as in construction. Matching symbolic rule structure and arbitrary
inverse applications remains unresolved; it must not be confused with failure.
If a computed pattern member may disappear or multiply after parameter binding,
the bootstrap matcher refuses to decide membership rather than treating the
syntactic member count as proof of a mismatch. Nested computed patterns can
therefore remain unsupported until joint solving is available.
The search consumes the common finite budget and each matching step consumes a
member, establishing termination even when permutation search is expensive.

## Other surface forms

| Surface feature | Current treatment |
| --- | --- |
| Grouping and application notation | Parser produces the same `Apply` nodes; no separate execution rule |
| Comments, separators, trailing delimiters | Parser only; absent from semantic core |
| Numeric signs and string escapes | Bootstrap parser decodes literals; host integers/text remain temporary representations pending prelude elaboration |
| Annotations | Retained in source for tools; erased from value execution, unavailable check handlers remain reported as unexecuted |
| Quotations, embed/splice | Parsed and reconstructed as syntax; quotation execution remains unsupported |
| Namespaces, modules/imports | Closed lexical construction and ordinary imports execute; logical contexts and generative imports remain unsupported |
| Cloud construction, association, application, precipitation, guard, complement | Current core operations; not claimed to be derived library functions |
| `Rec.*`, `Text.*`, `Data.source` | Bootstrap runtime protocols, not syntactic sugar |
| `Standard.IO` | Normal Exfol fresh-tag/request module; explicit nominal driver registration |
| Legacy `IO.*` | Compatibility request constructors; rejected by the nominal driver |
| `XML.*` | Legacy host harness; not an Exfol application implementation |

The older prototype is a separate language slice and retains its existing
execution model. This change concerns the next-iteration frontend and evaluator.

Tests compare explicit expansions with sugar, exercise failure versus returned
empty values, multivalued fields, complete patterns, arbitrary-key association
patterns, shared captures, and unordered rows. Successful outputs undergo two
source reconstruction/execution cycles. The Exfol-written parser still parses
its own source through this same core.

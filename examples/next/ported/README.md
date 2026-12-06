# Prototype examples in the next language

These ports preserve the useful behavior of selected prototype demonstrations
using clouds, precipitation, guards and higher-order associations. They are pure
probe programs: choose a query in the playground, or run it locally with
`./scripts/dev next-probe FILE 'EXPRESSION'`.

| Program | Demonstrates |
| --- | --- |
| `booleans.exfol` | String-valued Boolean cases versus success/failure; positive and negative guards |
| `equality.exfol` | Repeated parameters, refinement and the occurs check |
| `builders.exfol` | Composition and left-biased overlay defined as ordinary relations |
| `fanout.exfol` | Shared inputs, complete products and multivalued indexed fields |
| `relation-keys.exfol` | Transported relation values and unordered finite relation keys |
| `knights-and-knaves.exfol` | A three-person puzzle solved by joint relational constraints |
| `shared-choice.exfol` | Correlated alternatives versus independently called choices |
| `captures.exfol` | Captured outer values, input-position captures and shared-variable refinement |
| `partial-evaluation.exfol` | Symbolic selected values, irrelevant arguments and finite selector refinement |
| `stopped-applications.exfol` | Pending applications, retained argument obligations and completion after refinement |

The sandbox catalog reads these files directly into its build snapshot. Its
actual-WebAssembly integration tests check every displayed query against expected
outputs, including absence of outputs. These tests do not rely on unexecuted
assertion annotations. Constrained and stopped representations are also checked
for canonical round trips.

Ordinary strings represent the two Boolean cases in these examples; the next
slice has no Boolean literals. Multivalued tuple fields remain associations at the
same index, rather than automatically becoming a Cartesian cloud of tuples.
General equality between differently written higher-order closures, logical module
exports and product/guard/mixed-result stopped computations remain separate parity
goals. Application continuations are supported. The stopped-applications port
extends the original residual demo with those newly enabled cases; captures and
partial evaluation were already supported but had not been included in the catalog.
The original captures example's `let` expression is omitted because the Next parser
does not support that syntax.

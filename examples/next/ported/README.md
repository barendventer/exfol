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

The sandbox catalog reads these files directly into its build snapshot. Its
actual-WebAssembly integration tests check every displayed query against expected
outputs, including absence of outputs. These tests do not rely on unexecuted
assertion annotations.

Ordinary strings represent the two Boolean cases in these examples; the next
slice has no Boolean literals. Multivalued tuple fields remain associations at the
same index, rather than automatically becoming a Cartesian cloud of tuples.
General equality between differently written higher-order closures, logical module
exports and reusable stopped computations remain separate parity goals.

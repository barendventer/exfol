# Evaluating and inspecting examples

The evaluator has CLI and library interfaces over the same eager evaluation functions:

```sh
./scripts/dev eval examples/evaluation.exfol
./scripts/dev eval examples/evaluation.exfol complement
./scripts/dev eval examples/evaluation.exfol Results.accepted
```

The exit is a named binding (`main` by default), not a special source construct or
an effectful print operation. Every declaration is checked and evaluated before
that binding's values are printed. Multiple alternative results print on separate
lines. Unused invalid definitions still fail the program. The command returns a
nonzero status for parse/evaluation errors or a missing exit binding.

For use from GHCi or tests, `Exfol.Evaluator` exposes:

- `evaluateProgram`: pure eager evaluation with fresh allocation disabled.
- `evaluateProgramWith`: eager evaluation with an injected UUID source.
- `lookupName`: inspect any evaluated binding by its qualified name components.
- `evaluateExpression` / `evaluateExpressionWith`: evaluate a parsed expression
  with allocation disabled or with an explicit source and updated environment. They can
  interrogate subsets of the AST without defining an exit in the source file.
- `inspectValue`: a read-only view of values and association tables, including
  the identity background and complete finite exception rows.
- `renderValue` and `renderError`: display results and located diagnostics.

`Exfol.Syntax` exposes the source-located AST for structural inspection. Syntax
inspection is distinct from evaluation. A relation-value result is distinct from
an empty list of lookup results. The library can observe failed lookup as `[]`;
assigning that failed lookup to an ordinary source definition is an error.

The prototype CLI performs construction and checking before printing results; it
does not yet emit a compiled binary. “Compile time” in the design refers to this
eager definition-construction stage, rather than deferred relation lookup.

## Supported evaluation fragment

- Booleans, integers, strings, tuples, nested ground relation values, and names.
- Ground finite association tables, with set deduplication, and the symbolic
  identity rule `{ ?x => ?x }` (parameter spelling is immaterial).
- Eager `then`, `else`, `converse`, `if`, and `unless`, including finite
  modifications of global identity and their finite/cofinite domain guards.
- Lookup with multiple outputs. Calls and tuple construction distribute over
  alternatives while preserving complete tuple outputs.
- Fresh nominal tags through `new`, with UUID identity independent of spelling.
  Module-qualified references and aliases preserve the allocated value.
- Sequential lexical definitions, nested module namespaces, qualified references,
  and shadowing. Forward/recursive definitions and duplicate declarations fail.
- `empty name` and `empty name = expr`. The latter requires the result to be an
  empty relation value, not a failed lookup or a nonempty value. An ordinary
  definition consisting only of an empty relation value is rejected. A relation
  association may successfully return an empty relation as its output.

General symbolic rows, captures, constrained output variables,
recursive execution, imports/exports, comprehensions, and general equality
assertions are not implemented. Unsupported operations report errors rather than
pretend that no association matched. `examples/symbolic.exfol` remains a parser
fixture; it is not yet an executable evaluator example. `examples/booleans.exfol`
runs with its default `main` exit or a selected binding such as `complement`.
`examples/relations.exfol` also contains unsupported general symbolic rules.

## Fresh allocation and deterministic testing

The CLI supplies `Exfol.Fresh.randomUUID`, backed by UUIDv4 generation. The effect
boundary is small: `Source m = m (Either String UUID)`. Random generation occurs only through the explicit source at an executed `new`,
never through comparison, sorting, or lookup. Tag identity uses
`Core.TagId`; its read-only view is `TagValue`, and rendering uses `<tag UUID>`.
A string containing the same UUID is still a different value.

`evaluateProgramWith source program` works in IO or a pure state monad. For tests,
`Fresh.fromList` consumes a preset UUID list, while `Fresh.rotating` moves the first
entry to the end. Empty supplies report exhaustion. Duplicate candidates within
an evaluation report an allocation error immediately: there is no retry loop or
fallback to randomness. Thus a rotating fixture can be reset between tests, but
must have enough distinct entries for any one successful evaluation.

Declarations, tuple elements, and relation rows evaluate in source order. Each
executed `new` requests one identity while constructing values; referencing a
binding or applying an already constructed relation does not allocate again.
Constructing a symbolic runtime-allocation request remains a different operation.

The returned environment remembers allocated UUIDs. `evaluateExpressionWith`
returns both results and an updated environment: thread that environment and the
source's own state into subsequent calls to preserve collision detection. Sources
must terminate themselves. Allocation failures short-circuit evaluation, and
consumed source state is not rolled back; no partial program result is returned.

Across independent runs the production source provides practical UUID uniqueness;
test supplies deliberately control identity. Persistent tag identities across
recompilations, linking separately evaluated modules, and module instantiation
policies remain open. There is no persistent declaration-ID database yet.

Run `./scripts/dev eval examples/fresh.exfol` for a supported example. The symbolic
example also parses `new`, but its general parameterized rules remain unsupported.

## Representation and correctness boundary

The evaluator uses a private, canonical table representation instead of producing
unchecked `Core.Association` values. Its accepted symbolic row binds the same
parameter locally on both sides. Other parameter forms report unsupported-operation errors; capture resolution is
not guessed from occurrences.
The general Core representation and constraint solver remain separate design work.

A runtime relation stores either an empty background or one identity association,
plus finite input exceptions listing their complete output sets. An exception with
no outputs removes that input from the identity background. Composition and overlay
construct normalized tables immediately; they do not store deferred operator ASTs.
Rendering an identity with exceptions shows that data explicitly. This display is
not additional parser syntax or a concrete enumeration of global identity.

Canonicalization deduplicates outputs and removes exceptions equal to the
background. This makes value equality exact for this fragment. It is not an
implementation of arbitrary symbolic relational equality. Values are finite,
acyclic structures; definitions contain evaluated values, not recursive thunks.
Evaluation structurally traverses finite syntax and finite exception tables, so it
terminates; table sizes can still grow substantially.

Tests cover failures, returned empty values, lexical lookup, eager empty assertions,
identity, guarded domains, converse, deduplication, and unsupported forms. Exhaustive
small-table comparisons check composition/overlay against lookup-based reference
semantics and converse against an independent swapped-edge oracle.

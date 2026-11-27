# Evaluating and inspecting examples

The evaluator has CLI and library interfaces over the same eager evaluation functions:

```sh
./scripts/dev eval examples/evaluation.exfol
./scripts/dev eval examples/evaluation.exfol complement
./scripts/dev eval examples/evaluation.exfol Results.accepted
./scripts/dev verify examples/assertions.exfol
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
- `evaluateExpressionOutcome` / `evaluateExpressionOutcomeWith`: inspect complete
  and stopped results without guessing existence; see [residual results](residual-results.md).
- `inspectValue`: a read-only view of values and association tables, including
  the identity background, complete finite exception rows, and structural symbolic
  rules (`TermView`). Logical result IDs preserve repeated occurrences.
- `equalRepresentations` / `equalResultSets`: exact stored-value comparison used
  by bare assertions.
- `compareValues` and `compareResults`: separate diagnostic `ProvenEqual`, `ProvenDifferent`,
  or `Undetermined reason`, rather than representation inequality presented as proof.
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
- First-order symbolic rules over literals, ground captures, tuples, and repeated
  parameters. Ground-input lookup substitutes parameters; output-only parameters
  remain unrestricted symbolic results.
- Eager symbolic `then` through unification, reversal, and positive domain guards.
- Eager `then`, `else`, `converse`, `if`, and `unless` on tables, including finite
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

Symbolic `else` and `unless`, composition involving both general symbolic rules
and identity exceptions, lookup requiring unresolved input constraints, nested symbolic
captures, parameterized call expressions inside rules, recursive execution,
imports/exports, comprehensions, and equality beyond the fragment below remain
unsupported in strict source evaluation. These report located errors rather than
pretend that no association matched. The residual-aware inspection API retains
stopped lookup and relation operations, but general residual constraints and
resumption remain planned; see [the exact boundary](residual-results.md).

Structural lookup accepts an argument containing unrestricted logical variables
when a rule matches under every assignment. Local pattern parameters capture the
supplied values without assigning the caller's variables. Known mismatches and structurally inconsistent matches remove
rules; possible matches with unproved equalities remain residual in inspection
and are rejected by strict evaluation. For example, `cond([true, 5, unknown])`
returns `5` when its true branch accepts an arbitrary unused third component.
`cond([unknown, 5, 9])` remains undetermined. This is structural specialization,
not general constraint solving or lazy evaluation of failing argument expressions.
Absence from an output alone does not prove irrelevance: a repeated input pattern
can still constrain that variable and leave membership undetermined.
See [the executable partial-evaluation demo](../examples/partial-evaluation.exfol).

`examples/parameters.exfol` demonstrates the first-order fragment. The boolean
example also runs. `examples/symbolic.exfol` and `examples/relations.exfol` remain
parser fixtures because they use nested symbolic rules or parameterized builders
outside this fragment.

`examples/equality-relation.exfol` demonstrates a repeated-parameter `eq` relation
returning `yes` on success. Its symbolic identity definition is already
canonicalized to the supported identity-table representation, so this example
does not require general symbolic relation captures or parameterized rule bodies.

## Output-emptiness assertions

`assert empty expr` checks that strict evaluation produces no outputs. It binds
no name and is useful for negative lookup tests such as `assert empty eq([3, 5])`.
Successful empty-relation values are still outputs, so `assert empty {}` fails;
`empty no = {}` instead checks and names that empty relation. Nonempty output
sets produce a located assertion diagnostic listing outputs. Unsupported or
unresolved evaluation and ordinary errors remain errors, not evidence of empty
results. Evaluation uses the existing finite traversal and strict stopping policy;
no additional search or solver iteration is introduced.

## Equality assertions

```text
not = { true => false; false => true }
assert not(true) == false
assert not then not == { true => true; false => false }
assert ({ 1 => 2 } then { 3 => 4 }) == {}
assert { ?x => [?x, ?x] } == { ?renamed => [?renamed, ?renamed] }
```

`assert left == right` is a declaration, with an optional trailing semicolon.
`==` is not an expression operator or a relation returning booleans. Assertions
create no bindings, use the surrounding sequential lexical scope, and run even
inside otherwise unused modules. Normal expression precedence applies to each
operand. Evaluation checks every assertion before printing any exit result.

Run `./scripts/dev verify FILE` (CLI `exfol check FILE`) to check a program without
requiring `main` or selecting an exit. Successful checks produce no program
output. `./scripts/dev eval FILE` also checks assertions before printing its exit.
The examples in [assertions.exfol](../examples/assertions.exfol) and several
existing integration fixtures use source assertions as executable specifications.

Each operand evaluates once, left before right. An operand producing no results
is an error, including when both lookups fail. A successfully returned empty
relation is a value and can be compared to `{}`. Multiple outputs denote the
complete set of alternatives; an assertion must compare both whole sets, not
select a favorable pair or require every cross-pair to be equal. Duplicates and
ordering do not affect that comparison. Explicit `new` operands still allocate
independently; comparison itself performs no allocation or unification.

Bare assertions compare the stored representations exactly. Parameter names in
rules have already been alpha-normalized, tables already remove duplicate
associations and normalize identity exceptions, and eager composition has already
constructed its result. These existing construction rules remain; bare assertion
comparison does not add semantic normalization or interpret symbolic requests.
Consequently differently spelled bound names can compare equal, but a redundant
symbolic rule can make representations differ even when both describe the same
relation. Bare assertions also distinguish different logical IDs without claiming
the corresponding unknown values must differ. A mismatch reports `Equality
assertion failed: representations differ`, with source position and operand sets.
Bare comparison itself has no unprovable outcome; evaluation of an operand may
still fail with an unsupported-operation diagnostic.

### Diagnostic partial equalities

The library's `compareValues` / `compareResults` are separate, conservative partial
semantic comparisons. They return `ProvenEqual`, `ProvenDifferent`, or
`Undetermined reason`. They compare canonical ground tables exactly and recognize
identical normalized symbolic rule sets, but do not infer semantic inequality
from different symbolic rule syntax. For example, a relation and the same relation
with a redundant symbolic rule differ literally while this diagnostic comparison
can remain unprovable. Unknowns are not assigned concrete values to make a check
pass. Same-session reflexivity and definite disagreements in fixed tuple fields
can still be proved.

Logical comparisons in that diagnostic procedure are universal over assignments
in the shared context, rather than existential matching. Both representation and
diagnostic APIs require logical IDs from the same evaluation session; identical
numeric IDs from independent runs do not establish a common variable. Source
assertions establish the shared session automatically.

The library's `EqualityPolicy` and `applyEqualityPolicy` supply strict
`RequireProof` and permissive `PermitUnprovable` policies. Both reject false;
permissive acceptance retains the unprovable status and explanation rather than
proving equality. The returned `Either` carries the unchanged result: Left rejects,
Right accepts. Source syntax for selecting different partial equalities and these
policies is not implemented.
Mandatory proof obligations such as `empty` retain their existing error policy.
The bare `assert` declaration does not call these diagnostic procedures.

All implemented comparisons traverse finite values, tables, rule syntax, or finite
result sets, so they terminate. Additional semantic procedures must establish
termination independently and state which interpretation they compare.

## Parameters and scope

Each association binds all its parameter occurrences locally. Rule construction
normalizes names by first occurrence, without storing a redundant binder set.
Composition freshens the second rule before unifying intermediate terms. Matching
preserves repeated variables and rejects unequal literals or tuple shapes. An
occurs check rejects constraints requiring an infinite tuple; Exfol's current
values are finite, acyclic structures.

For example, `{ ?x => [?x, ?x] } then { [1, ?y] => ?y }` constructs
`{ 1 => 1 }` immediately. Reversing `{ ?x => "fixed" }` constructs
`{ "fixed" => ?x }`. Looking up `"fixed"` returns `?v0 (unrestricted)`:
a successful symbolic description of all original inputs, not a selected input
or a fresh nominal tag. Repeated occurrences of its ID share the same unknown.
Independent rule matches allocate independent logical IDs; aliases retain IDs.
These IDs have meaning within an evaluation session, not across independent runs.

`evaluateExpressionWith` threads the next logical ID through its returned
environment, even when fresh UUID allocation is disabled. Use it when combining
results from successive calls. The convenience `evaluateExpression` wrapper does
not return that state; its results belong to an independent evaluation branch.
Lookup on these unknowns stops with a residual through the inspection API and
a diagnostic through strict evaluation. Logical ID inequality is not evidence
that their possible values cannot match.

Every constructed first-order rule has at least one solution; occurs-check
failures during composition remove rules. Thus emptiness is decidable in this
fragment. Required checks are errors if unproved, following the provisional
policy in [requirements](requirements.md). Residual exclusions and general
constraint formulas will extend proved/undetermined results to membership and
branch constraints.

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

Closure over all admitted value families is required, even though this prototype
still rejects some symbolic relation keys/results. `higher-order-tests` records
the required successful behavior as real failing tests, rather than enshrining
these limitations as language rules. See [validation status](development.md#validation-status).

The evaluator uses private tables and first-order rules instead of producing
unchecked `Core.Association` values. Ground captures are resolved lexically before
rule construction. Symbolic captures and symbolic relation values used as keys
are rejected: their equality requires more than structural comparison. The
general Core representation and recursive constraint solver remain separate work.

A table stores either an empty background or one identity association, plus finite
input exceptions listing complete output sets. An exception with no outputs
removes that input from identity. Symbolic rules instead store normalized pairs of
finite first-order patterns. Supported composition constructs the resulting rules
immediately; it does not retain deferred operator ASTs. Rule inspection exposes
local parameter IDs and structure, separately from concrete-instance enumeration.

Table canonicalization makes equality exact within the ground finite/cofinite
fragment. Haskell `Eq`/`Ord` on symbolic values compare representation for storage
and deduplication; they are not a general semantic equality decision. Alpha-renamed
rules normalize identically, but other equivalent rule sets need not. Source
lookup requiring equality of symbolic relation keys is explicitly unsupported.

Termination follows from finite syntax/table traversal and first-order
unification's structural descent and variable elimination, with an occurs check.
Values contain no recursive definition thunks. Result sizes may still grow.
Tests include concrete reference comparisons for table operations and symbolic
composition, plus scope separation, correlations, occurs-check failures,
output-only variables, and process-level examples.

## Structural solver boundary

The scoped constraint library now simplifies structural equalities and finite
conjunctions/disjunctions, retaining unknown atom equalities. The evaluator uses
it conservatively to eliminate impossible conditional matches. It can prove that
`same([unknown, [unknown]])` has no outputs for
`same = { [?a, ?a] => true }`, because tuple values are finite. It does not assign
unknowns when a conditional match merely has some solution.

Run `./scripts/dev eval examples/structural-solver.exfol`, or inspect that example
with `same([unknown, 5])` to see a still-pending equality. See the
[solver contract](constraint-solver.md) for existence/completion distinctions,
termination, and the remaining constrained-result work.

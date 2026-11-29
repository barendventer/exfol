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
- `lookupName`: read a binding's complete value set by its qualified name
  components; it rejects restrictions that the value-only interface cannot retain.
  Use expression-outcome inspection for a constrained binding.
- `evaluateExpression` / `evaluateExpressionWith`: evaluate a parsed expression
  with allocation disabled or with an explicit source and updated environment. They can
  interrogate subsets of the AST without defining an exit in the source file.
- `evaluateExpressionOutcome` / `evaluateExpressionOutcomeWith`: inspect complete
  and stopped results without guessing existence; see [residual results](residual-results.md).
- `resumeResidual`: refine and retry saved resolved work once, without effects.
- `outcomeDiagnostics` and `renderOutcomeWithDiagnostics`: optional eliminated-branch
  explanations, separate from result semantics; CLI `explain` exposes them.
- `inspectValue`: a read-only view of values and association tables, including
  the identity background, complete finite exception rows, and structural symbolic
  rules (`TermView`). Logical result IDs preserve repeated occurrences.
- `equalRepresentations` / `equalResultSets`: exact stored-value comparison used
  by bare assertions.
- `compareValues` and `compareResults`: separate diagnostic `ProvenEqual`, `ProvenDifferent`,
  or `Undetermined reason`, rather than representation inequality presented as proof.
- `renderValue`: reusable source for closed first-order values; session logical
  values need their context. `renderSourceOutcome` supplies a complete expression
  for successful solution spaces, including correlations and restrictions, and
  emits stopped work as ordinary computation source. CLI `source FILE EXPRESSION`
  handles one residual; `sources` exports individual mixed alternatives. See
  [reusable stopped computations](residual-source.md).
- `renderError`: located diagnostics.

`Exfol.Syntax` exposes the source-located AST for structural inspection. Syntax
inspection is distinct from evaluation. A relation-value result is distinct from
an empty list of lookup results. The library can observe failed lookup as `[]`;
assigning that failed lookup to an ordinary source definition is an error.

The prototype CLI performs construction and checking before printing results; it
does not yet emit a compiled binary. “Compile time” in the design refers to this
eager definition-construction stage, rather than deferred relation lookup.

## Attached constraints and source reconstruction

Associations accept `where` clauses over their whole local scope. Declarations
accept result restrictions, for example `x = free where x != 0`. Clauses conjoin
structural equations (`=`), disequalities (`!=`), and `outside(relation, input)`.
They preserve the existing unknown/false distinction and required-binding policy.
See [the reconstruction contract](inspection-round-trip.md) for scope, termination,
source usage, and the boundary with higher-order capture support.

## Supported evaluation fragment

- Booleans, integers, strings, tuples, nested ground relation values, and names.
- `free` for anonymous logical variables, with source-occurrence freshness and
  alias sharing. In associations each occurrence is an independent local binder;
  it does not capture one variable at relation construction time.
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
  and shadowing. Bindings retain successful constrained alternatives, and later
  required uses refine shared variables and aliases. Expression-local parameters
  are fresh per expression. Forward/recursive definitions and duplicates fail.
- `empty name` and `empty name = expr`. The latter requires the result to be an
  empty relation value, not a failed lookup or a nonempty value. An ordinary
  definition consisting only of an empty relation value is rejected. A relation
  association may successfully return an empty relation as its output.

First-order symbolic `else` and `unless`, including mixed symbolic/table
composition, construct guarded associations eagerly. Undecided absence tests
remain stopped work. Required guarded definitions need a nonemptiness proof;
a finite witness search can stop unknown. See [domain exclusions](domain-exclusions.md).
Nested symbolic captures and bounded parameterized calls are implemented. Ordinary
sealed imports and selected exports are available through the library and CLI; see
[module boundaries](module-boundaries.md). Unrestricted recursive execution,
comprehensions and broader equality remain outside strict source support. Residuals can be explicitly refined and resumed through
`resumeResidual`; see [the API and limits](resumption.md).

Structural lookup accepts unrestricted logical inputs. Universally matching rules
return unconditional values; conditional matches produce constrained values through
the inspection API. The solver retains restrictions on the caller, including when
the output is constant, and rejects inconsistent finite equations. Tuple products
conjoin contexts; subsequent lookup and eager relation operations preserve them.
For example, `cond([unknown, 5, 9])` produces 5 under `unknown = true` and 9 under
`unknown = false`. Source definitions retain these contexts and subsequent required definitions can
refine the named inputs. Strict value-only queries still reject conditions they
cannot retain; assertions do not constrain inputs to make a check succeed. See
[binding inference](binding-inference.md). See [the result contract](residual-results.md) and
[the executable demo](../examples/constrained-results.exfol).

`examples/parameters.exfol` demonstrates the first-order fragment. The boolean
example also runs. `examples/symbolic.exfol` and `examples/relations.exfol` remain
parser fixtures because they use nested symbolic rules or parameterized builders
outside this fragment.

`examples/equality-relation.exfol` demonstrates a repeated-parameter `eq` relation
returning `yes` on success. Its symbolic identity definition is already
canonicalized to the supported identity-table representation, so this example
does not require general symbolic relation captures or parameterized rule bodies.

## Knights and Knaves solver example

[The executable puzzle](../examples/knights-and-knaves.exfol) introduces three
independent free variables. Required role lookups restrict each to a Boolean:
true means knight (truthful), false means knave (lying). Each clue equates the
speaker's truthfulness with the Boolean value of their statement:

- Alice says Bob is a knave.
- Bob says Alice and Carol are the same kind.
- Carol says Alice is a knight.

After the first two clues, the correlated triples are `[false, true, false]` and
`[true, false, false]`. Carol's clue leaves only `[false, true, false]`. Earlier
role-name bindings refine along with the shared variables. Source assertions
verify the complete answer; they do not supply constraints to solve it.

Only the ordinary Boolean `not` and `sameKind` tables are enumerated. The source
does not list the eight candidate assignments or intermediate puzzle states, and
requires no induction, arithmetic primitive, or new evaluator feature. Internally
the existing finite branch products still explore alternatives; this is a small
constraint-solving demonstration, not a claim of efficient search at large scale.
Integration tests cover the unique answer, both assignments without Carol's clue,
and static failure from an incompatible requirement that Alice be a knight.

```sh
./scripts/dev eval examples/knights-and-knaves.exfol
./scripts/dev inspect examples/knights-and-knaves.exfol '[alice, bob, carol]'
```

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
The future blessed normalizer's comparisons have an accepted
[stability and consumer contract](normalization-contract.md): compatible improvements
preserve decisive results and may resolve unproven ones. A general symbolic
normalizer and cross-version comparison harness are not implemented.

All implemented comparisons traverse finite values, tables, rule syntax, or finite
result sets, so they terminate. Additional semantic procedures must establish
termination independently and state which interpretation they compare.

## Parameters and scope

Outside associations, repeated parameter spellings share an expression-local
variable; each new source expression introduces fresh ones. A result retained by
a binding keeps its escaping variable identity across subsequent uses.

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
Lookup on these unknowns can produce constrained results, prove failure, or
retain stopped work through inspection. Strict value-only evaluation rejects
constrained and stopped results rather than discard their context. Logical ID
inequality is not evidence that their possible values cannot match.

Every constructed first-order rule has at least one solution; occurs-check
failures during composition remove rules. Thus emptiness is decidable in this
fragment. Required checks are errors if unproved, following the provisional
policy in [requirements](requirements.md). Structural equalities and finite-domain
disequalities are supported in inspection and source bindings. Guarded symbolic
domains retain undecided exclusions; richer quantified solving remains incremental.

## Fresh allocation and deterministic testing

The CLI supplies `Exfol.Fresh.randomUUID`, backed by UUIDv4 generation. The effect
boundary is small: `Source m = m (Either String UUID)`. Random generation occurs only through the explicit source at an executed `new`,
never through comparison, sorting, or lookup. Tag identity uses
`Core.TagId`; its read-only view is `TagValue`, and rendering uses `tag "UUID"`,
an identity-preserving source reference that does not allocate another tag.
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
supports symbolic relation keys, captured results and shared logical contexts,
including parameterized composition/overlay constructors, but not general
parameterized application bodies. `higher-order-tests` records
the required successful behavior as real failing tests, rather than enshrining
these limitations as language rules. See [validation status](development.md#validation-status).

The public `Exfol.Evaluator` module delegates to package-private layers described
in [the evaluator module map](evaluator-architecture.md). The table kernel owns
canonical construction; the runtime owns allocation, effect reuse, and checkpoints.
The evaluator uses private tables and first-order rules instead of producing
unchecked `Core.Association` values. Nested scoped constructors preserve enclosing references. Applying a constructor
specializes its captured values without executing a nested body. Logical captures
retain joint contexts and later refinement; see [captures](captures.md). Closed symbolic relation keys use
canonical literal comparison without executing their represented behavior. The
general Core representation remains a skeleton; the separate scoped constraint
library implements the structural solver described below.

A table stores either an empty background or one identity association, plus finite
input exceptions listing complete output sets. An exception with no outputs
removes that input from identity. Symbolic rules instead store normalized pairs of
finite patterns, including scoped nested constructor data. Supported composition constructs the resulting rules
immediately; it does not retain deferred operator ASTs. Rule inspection exposes
local parameter IDs and structure, separately from concrete-instance enumeration.

Table canonicalization makes equality exact within the ground finite/cofinite
fragment. Haskell `Eq`/`Ord` on symbolic values compare representation for storage
and deduplication; they are not a general semantic equality decision. Alpha-renamed
rules normalize identically, but other equivalent rule sets need not. Ordinary
lookup uses that representation comparison for closed relation keys. Caller
logical variables still use unification; diagnostic semantic equality remains
separate and conservative for nested symbolic tables. See
[the relation-value equality contract](relation-value-equality.md).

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
`same = { [?a, ?a] => true }`, because tuple values are finite. It retains each solved refinement alongside the corresponding output; it never
mutates the original unknown binding.

Run `./scripts/dev eval examples/structural-solver.exfol`, or inspect that example
with `same([unknown, 5])` to see a constrained result. See the
[solver contract](constraint-solver.md) for existence/completion distinctions,
termination, and the remaining constrained-result work.

## Finite domain exclusions

Symbolic-input lookup on finite/cofinite tables now preserves negative restrictions.
For example, `(unless { 1 => false })(unknown)` returns the unchanged unknown with
`unknown != 1`, and a later equality to 1 removes that branch. A finite table
combined with global identity using `else` retains its explicit outputs and a
complementary background branch. The relation itself is still constructed eagerly.
First-order rule complements and overlays use guarded associations and retain
unresolved absence tests. See [the contract](domain-exclusions.md),
[finite demo](../examples/domain-exclusions.exfol), and
[symbolic demo](../examples/symbolic-domains.exfol).

[Parameterized composition and overlay](parameterized-combinations.md) are implemented,
including nested capture and reconstructible construction snapshots. Parameterized
application and output mapping work within the documented call-free target
boundary; nested call-bearing targets stay residual. Supplied known nonrelation
operands refute template branches, while unknown operands remain symbolic.

Built-in `kinds [...]` domains retain positive masks on symbolic variables.
Primitive operand usage propagates these masks through joint contexts, aliases
and captures. See [kind constraints](kind-constraints.md) for explicit syntax,
reconstructible inspection, finite Boolean exhaustion and conservative tag solving.

The bounded higher-order milestone is complete for the admitted syntax. See the
[combined example](../examples/higher-order.exfol): relation builders are usable
as literal keys, output maps deduplicate results, and concordance with a free
input returns the matching joint constraints. Calls to call-bearing targets and
unsupported computations in explicit enclosing references remain reusable
suspensions; arbitrary relation-pattern synthesis and unrestricted execution are
outside this milestone.

## Functional and injective relations

Ordered `function` and `injective` literals, and the positive property
domains `functions` and `injections` are implemented. Property constraints follow
joint refinements and converse exchanges their requirements. Finite/cofinite
checks are exact; symbolic checks are conservative and can remain suspended.
See [semantics, source examples and termination](functional-relations.md).

## Fixed-arity relational wiring

[Relational wiring](../examples/relational-wiring.exfol) defines binary and ternary
fan-out and binary product as ordinary higher-order relations. Fan-out sends one
shared input to several relations; product sends separate tuple fields to separate
relations. Multivalued calls produce compatible output combinations, with shared
input constraints retained. Failure of a component eliminates that combination;
a successfully returned empty relation remains a tuple element.

The example contrasts one shared intermediate choice with independent choices in
the two components. Functional distribution laws do not automatically extend to
multivalued relations. Explicit application demonstrates this within the current
bounded evaluator: eager composition with these call-bearing constructor results
can remain suspended. Builder values and constructed results have reusable-source
regressions, and the builders can themselves be literal relation keys.

Generalized fan-out, product, finite map and folds belong in a future relation
library. Arbitrary-length versions need suitable finite data encodings and explicit
recursion schemes; these fixed-arity examples add no primitives or recursion.

## Symbolic recursion and optional reduction

The generic `reduce` expression interprets application, self and literal request
tags supplied by the caller. Refused reductions remain successful inspectable
request data with explicit scope and saved bounds. The core need not normalize
every request; it must terminate. See [protocol and policy](inductive-evaluation.md).

The [list example](../examples/inductive-lists.exfol) defines `foldList` as an
ordinary Exfol relation describing a recursive computation. There is no list-fold
primitive. General induction proofs, tree schemes and result collection remain
planned; no specialized assertion forms are added.

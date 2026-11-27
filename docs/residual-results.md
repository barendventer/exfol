# Residual-result contract (priority 2a)

The evaluator distinguishes successful symbolic values from computations whose
success or outputs have not been determined. The residual-aware API and CLI
inspection command implement this contract; shared residual formulas and solving
are subsequent objectives.

## Completion and existence are separate

`inspectOutcome` exposes one of three forms:

- `ProvedFailure`: no successful results and no unresolved branches.
- `CompleteResults`: a nonempty collection of known successful values. These can
  be symbolic values, including unrestricted output-only logical variables.
- `IncompleteResults`: known successful values, if any, and a nonempty collection
  of stopped computations. The result set is not yet complete.

`outcomeExistence` reports `CertainlyEmpty`, `CertainlyNonempty`, or
`ExistenceUndetermined`. An incomplete result with a known successful alternative
is certainly nonempty; uncertainty about other alternatives does not erase that
success. Conversely, a stopped lookup with no known output is not success and is
not evidence of failure.

For example, in the environment:

```text
free = { 0 => ?x }
x = free(0)
accept = { 1 => true }
choices = { 0 => 1; 0 => ?other }
```

- `x` completes successfully with an unrestricted logical variable.
- `accept(1)` completes successfully with literal true.
- `accept(2)` proves failure.
- `accept(x)` stops with undetermined existence.
- `accept(choices(0))` is certainly nonempty, with true already known, but retains
  the lookup on the other symbolic alternative as pending work.
- A returned `{}` is a successful empty-relation value, not proved lookup failure.

Private outcome construction and nonempty public views prevent fabricated empty
successes. A stopped child is retained within its enclosing lookup, tuple, or
relation operation. A proved failed tuple component can eliminate a combination
without resolving another component; no successful tuple can contain a missing
component.

## What a residual preserves

A residual has three inspectable parts:

1. A finite computation description: an unresolved lookup, unary/binary relation
   operation, or a tuple containing stopped components. Operands are resolved
   values or nested descriptions, not source names or executable Haskell thunks.
2. The shared logical context. The current context is an unrestricted assignment
   space for the session variables occurring in that computation. Repeated IDs
   preserve correlations; rule-local bound IDs are not free session variables.
   Scoped equality/conjunction/disjunction descriptions are available in
   `Exfol.Constraint`; installing them in evaluator contexts and exclusion solving
   remain later work.
3. Nonsemantic stopping diagnostics, containing reasons and source locations.

`residualEnvironment` retains the lexical environment and latest UUID state and logical
allocation context. The provider's own state must also be retained by the caller.
This snapshot is a scope/effect boundary, not a claim that a solver can already
resume the work. Raw evaluator values may only be reused within the same threaded session; no
checked cross-session evaluator-value transfer API is exposed. Do not merge or
compare session-local IDs merely because their numbers coincide. Scoped constraint
bundles have a separate checked import operation, described below.

Resolved `new` operands are evaluated once and retained as tag values. Returning
an inspection result does not rerun them, regenerate their identities, or retry
the stopped computation. Invalid known operations, unbound names, and malformed
scope are errors rather than fabricated residuals.

These descriptions are not lazy relation values: unsupported `then` or `else`
construction stops before producing a relation. Supported operators still eagerly
construct their results. Symbolic guarded association tables are a later step.

## Representation equality and diagnostics

`equalResidualRepresentations` and `equalOutcomeRepresentations` compare stored
work and its current semantic context, ignoring diagnostic reasons, source
locations, and unused lexical bindings. They do not establish that a lookup
succeeds, that an obligation is satisfied, or that two computations have equal
behavior. These comparisons require logical IDs from the same session.
`stripOutcomeDiagnostics` illustrates that explanations can be removed without
changing represented results or their existence classification.

Source `assert` still requires its operand computations to complete before it can
compare values. It does not accept a pending computation as a successful operand.
There is not yet an Exfol value-level quotation form for these residual capsules;
the explicit comparison helpers currently expose their representation equality
through the library. Semantic diagnostic equalities and strict/permissive policies
remain separate from literal comparison.

## APIs and CLI

- `evaluateExpressionOutcome` evaluates a parsed expression in an existing
  environment, with UUID allocation disabled, returning an inspectable outcome.
- `evaluateExpressionOutcomeWith` injects a UUID provider and returns both the
  outcome and updated environment; thread the environment and provider state
  when continuing the session.
- `evaluateExpression` / `evaluateExpressionWith`, source bindings, `assert`, and
  `empty` retain strict behavior: pending work is an error, not dropped from the
  result set or accepted as a proof. Strict evaluation stops before later effects
  following an unsupported child. Residual-aware evaluation can instead retain
  the child and evaluate subsequent operands once.

```sh
./scripts/dev inspect examples/residuals.exfol 'x'
./scripts/dev inspect examples/residuals.exfol 'accept(2)'
./scripts/dev inspect examples/residuals.exfol 'accept(x)'
./scripts/dev inspect examples/residuals.exfol 'accept(choices(0))'
```

The underlying command is `exfol inspect FILE EXPRESSION`. Inspection can succeed
with an incomplete outcome; its process exit status says inspection succeeded,
not that the inspected computation has an output. Known invalid operations still
produce a diagnostic and a nonzero exit. `verify` and `eval` do not gain permissive
binding behavior.

## Limits and termination

Structural symbolic-input lookup completes universally matching rules and removes
proved mismatches, including conditional patterns whose structural equations
have no finite solution. It retains only still-conditional rules in a residual target,
so known branches are not unnecessarily repeated there. Shared logical IDs remain
unchanged; output-only rule parameters receive fresh IDs. Matching and equality
comparison descend through finite patterns/values; no assignment search is added.
The argument variables remain unrestricted: required refinements are preserved
as stopped lookups rather than installed as a general constraint store.

This pass captures stopped work for conditional input/target lookup, symbolic domain
guards/overlay, and compositions requiring residual exclusions. It propagates
these through tuples and relation operations. Parameterized association bodies,
nested symbolic captures, and residual construction inside relation literals
still encounter their existing unsupported diagnostics. General membership
solving, conditional association tables, context refinement, solver selection,
and actual resumption remain later objectives.

Traversal descends through finite source syntax, operands, and concrete tables;
stopped work is never automatically evaluated again. Branch products and
deduplication are finite, though they may grow substantially. The injected UUID
provider must itself terminate. This gives the mandatory pass a termination
argument without claiming completeness of its reasoning.

## Scoped constraint construction (2b foundation)

`Exfol.Constraint` is an implementation library, not a new Exfol primitive. A `Builder s a` creates variables and finite terms/formulas in one scope.
The `s` parameter plays the same protective role as the state token in Haskell's
`ST`: `build` introduces it locally and seals the result in an existential
`Bundle a`. Constructors are private and scope roles are nominal, preventing
`coerce` from changing variable ownership. No unchecked Core association is used.

A bundle retains its roots and the complete joint formula, including variables
mentioned only in constraints. `importBundle` allocates fresh destination
variables, consistently renames every occurrence, and preserves conjunctions
and disjunctions intact. Importing the same bundle twice creates two independent
copies; import once when several values should share variables. Terms and
constraints built in one scope can be combined directly. Atoms are opaque closed
payloads: binders inside an atom belong to that payload, not this context. Adapters
must represent shared context variables as parameters, never hide them in atoms.

`substituteTerm` and `substituteFormula` apply simultaneous substitutions once.
They do not chase replacement chains, interpret recursion, solve equalities, or
prove consistency. Empty conjunction and empty disjunction describe unrestricted
and inconsistent contexts respectively. These construction operations do not simplify constraints. A separate
`simplifyWith` operation now provides the [2c structural simplifier](constraint-solver.md);
no general constraint normal form is claimed. Inspection assigns canonical first-occurrence IDs across all roots and
the formula, so unused allocations and binder spelling do not affect the view.
This is alpha-normalized representation equality, not logical equivalence:
reordering constraints can still change their representation.

The evaluator uses an opaque allocation-only supply built from these bundles.
Every allocated variable remains a root, so extension preserves its existing ID;
the allocation frontier is derived from those roots rather than stored separately.
Nontrivial formulas are not yet installed in evaluator sessions. This avoids
claiming conditional success before the simplifier and constrained lookup exist.

Termination: construction and inspection traverse finite terms/formulas; import
performs one allocation per distinct variable and one finite renaming traversal.
Substitution visits each original node once without traversing its replacement.
No operation searches possible assignments or retries to a fixed point. Supply
extension reconstructs its finite context; this favors correctness and can be
optimized if profiling establishes a problem. As with other Haskell APIs, callers
must supply finite data and terminating builder actions.

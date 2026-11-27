# Results, constraints, and stopped work

The evaluator distinguishes successful symbolic values, constrained results, and
computations whose success or outputs have not been determined. The library and
`exfol inspect FILE EXPRESSION` expose the same contract.

## Completion and existence

`inspectOutcome` exposes four forms:

- `ProvedFailure`: no successful results and no unresolved branches.
- `CompleteResults`: a nonempty collection of unconditional successful values.
  Values can contain unrestricted output-only logical variables.
- `ConstrainedResults`: unconditional values, a nonempty collection of constrained
  values, and any remaining stopped computations. Each constrained value includes
  the joint restrictions that govern its existence. It is not stopped work.
- `IncompleteResults`: unconditional values, if any, and nonempty stopped work,
  with no already established constrained alternatives.

`outcomeExistence` reports whether the joint solution space is certainly empty,
certainly nonempty, or undetermined. An unconditional or proved-satisfiable
constrained alternative establishes `CertainlyNonempty`, even if another branch
remains stopped. This is existential: it does not prove that a constrained lookup
succeeds for every assignment of its caller's variables. Always retain its
restrictions. A stopped branch alone proves neither success nor failure.

For example:

```text
free = { 0 => ?x }
x = free(0)
accept = { 1 => true }
```

- `x` succeeds with an unrestricted variable, not stopped work.
- `accept(1)` succeeds unconditionally; `accept(2)` proves failure.
- `accept(x)` yields true with the restriction `x = 1`.
- `[accept(x), x]` yields `[true, 1]` with the same restriction.
- `x(1)` remains stopped: lookup on an undetermined target is not implemented.
- A returned `{}` or false is a successful value, including when constrained.

Private outcome/result constructors prevent fabricating proved successes. The
public read-only `ConstrainedView` exposes the value and equations over session
variable IDs. Each branch has its own context; tuple products conjoin those
contexts, eliminate contradictions, and preserve complete correlated alternatives.
Repeated calls sharing a variable therefore cannot combine incompatible inputs.

## Constraint propagation

For a conditional first-order rule match, the evaluator constructs a scoped
structural equality between the rule input and actual input. Rule-local binders
and caller variables have separate handles. It solves the joint formula with the
[structural simplifier](constraint-solver.md). A contradiction removes the branch;
a solved formula specializes the output and retains the restrictions on the
caller. Unknown atom obligations keep the original lookup as stopped work.

Solved caller roots are decoded together, retaining original session IDs when
possible. Output-only and newly exposed structural parameters receive fresh IDs
once, preserving aliases. A private refinement context is a normalized acyclic
substitution; substitutions through values terminate and never update the lexical
environment. For example, discovering `x = [z]` retains that equation and a fresh
unrestricted `z`, rather than choosing one arbitrary element.

Tuple construction, subsequent lookup, unary operations, and eager relational
composition combine operand contexts before consuming specialized values. A
relation-valued constrained output can itself be the target of a later lookup.
These operations do not introduce new higher-order rule-body execution or lexical
symbolic captures. Ground value categories remain distinct from relations.

If combining solved contexts exposes an undecided atom equality, the complete
joint equations remain attached to stopped work, including repeated left-hand
variables. They must not be collapsed into a map that drops conflicting or
unresolved requirements. An already stopped computation is specialized as data;
this pass does not automatically retry it. General resumption remains 2f work.

## What stopped work preserves

A residual retains its finite operation/operand description, lexical environment
and latest allocation state, joint context, and nonsemantic stopping diagnostics.
`RefinedComputation` retains equations governing nested stopped work;
`RefinedVariables` exposes them in the residual context view. Unrestricted residuals
use `UnrestrictedVariables`. Shared IDs retain aliases; local rule binders are not
session variables. Diagnostic provenance never changes the represented equations.

Effects in resolved operands run once. Retained tag values and logical IDs are
not regenerated when contexts combine or diagnostics are stripped. Retain the
updated environment and the injected provider's own state when continuing a
session through the `With` APIs. Raw evaluator values/IDs cannot be transferred
between independent sessions. See [module boundaries](module-boundaries.md) for
the accepted future policy; imports/exports remain unimplemented.

## Strict source checking and representation equality

The current source-binding, assertion, and value-only evaluation APIs remain
strict. They reject stopped work and constrained results whose context they
cannot retain, even when the joint solution space is proved nonempty. Otherwise a
constant output could erase the restriction governing its success. They never
accept an unknown as proof or mistake a constrained empty-relation value for
absence of outputs. Supporting context-carrying source bindings requires a later
binding representation; this pass exposes constrained results through inspection.

Strict checking still stops before executing later operands after a rejected
child. Residual-aware inspection instead retains stopped children and evaluates
later operands once. Thus an inspectable whole-expression contradiction need not
be discoverable by the current strict child-by-child interface.

Bare assertions compare completed stored representations, not semantic
interpretations. `equalOutcomeRepresentations` includes constrained values and
their contexts, while ignoring residual diagnostics and unused lexical bindings.
Comparison requires the same session. It does not claim logical equivalence;
alpha-normalization of scoped bundles is separate from session identity.
`stripOutcomeDiagnostics` leaves constraints, existence, and represented results
unchanged. Diagnostic partial equalities remain distinct from bare assertions.

## Scope safety and termination

`Exfol.Constraint` uses a rank-2 builder, nominal scope roles, private constructors,
and existential bundles. Import freshens an entire joint context, preserving
correlations. Atoms are closed opaque payloads; adapters represent shared variables
as parameters and tuples as products. See the solver contract for supported
formulas and its occurs-check termination argument.

Evaluation traverses finite syntax and products of finite branch sets. Every
context merge is a finite conjunction solved by terminating structural unification.
Decoding traverses finite roots, and value specialization follows only acyclic
substitutions. No stopped work is automatically replayed, no symbolic recursion
executes, and no solver fixed-point loop is introduced. Branch products may grow
substantially despite termination. Injected providers must themselves terminate.
Domain exclusions, symbolic guarded association tables, general constrained
source bindings, higher-order captures, and automatic resumption remain pending.

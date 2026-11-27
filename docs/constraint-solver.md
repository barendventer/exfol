# Structural constraint simplification

The 2c first pass is a library operation over `Exfol.Constraint.Bundle`, with a
small evaluator integration for rejecting impossible matches. It does not yet
install refinements in evaluation sessions or resume pending computations.

## Contract

`Constraint.simplifyWith` takes a sound, terminating comparison for closed atoms
and returns an opaque `Simplification`. Its `solutions` contain every surviving
alternative as a sealed scope. Repeated variables and tuple components are
specialized jointly; alternatives are never split into independent candidate sets.

The roots of each alternative correspond positionally to the original roots.
For example, roots `[x, y]` with `(x = a and y = 1) or (x = b and y = 2)` produce
`[a, 1]` and `[b, 2]`, not their Cartesian product. Roots specialized by equality
are patterns describing allowed values, not one arbitrarily selected model.
Unrestricted variables remain shared parameters. Variables occurring only in the
formula are existential; eliminating a solved constraint does not require
retaining its unused local witness. Import each alternative as a whole using the
scoped import API before combining it with another context.

The supplied atom comparison returns `EqualAtoms`, `DifferentAtoms`, or
`UnknownAtoms`. Unknown comparisons remain equalities in the residual formula.
The generic simplifier treats atoms as opaque and distinct from tuple products;
adapters must consistently represent tuples as products and context variables as
parameters. Closed relations can be atoms, including the empty relation. It is
not valid to turn differing symbolic relation representations into a
`DifferentAtoms` answer without a semantic inequality proof.

`satisfiability` reports existence:

- `Inconsistent`: all branches were disproved.
- `Satisfiable`: at least one branch is proved satisfiable.
- `Undetermined`: surviving branches all have unresolved obligations.

`Satisfiable` does not mean all branches were discharged. Always retain the full
`solutions` list, including branches whose atom equalities are unresolved. No
result claims universal membership or semantic equality of relations. Bare
representation assertions and diagnostic equality procedures remain separate.

## Algorithm and termination

The first-order unifier in `Exfol.Pattern` is shared with rule composition and
concrete matching. Its comparison-aware entry point accepts an acyclic
substitution. It decomposes equal-arity tuples, rejects constructor conflicts,
eliminates variables with an occurs check, and retains unknown atom equalities.
Bindings propagate transitively through the roots. An equation such as `x = [x]`,
or an indirect equivalent, is inconsistent over finite tuple values.

Conjunction threads each branch's substitution through successive constraints.
Disjunction forks that state for each alternative. Contradictory branches
vanish; successful and unresolved branches retain their own correlated roots and
obligations. The output formula is a conjunction of remaining atom equalities.
This is a supported output form, not a promised general constraint normal form.
Re-simplifying an unresolved atom equality leaves it unresolved.

Termination follows from finite formula traversal and finite branching. Within
unification the lexicographic measure is the number of uneliminated variables,
then the size of the remaining equation trees. Binding eliminates a variable;
structural decomposition decreases equation size without introducing variables.
Occurs checks keep substitutions acyclic, so substitution traversal terminates.
There is no automatic fixed-point retry or symbolic recursion execution. The atom
comparison and caller-supplied input must themselves be terminating and finite.
Branch expansion may be exponential; termination does not imply a small resource
bound. Provenance remains outside the semantic constraint representation.

## Evaluator integration and demo

The evaluator retains its existing universal structural match first. For a
conditional match, it constructs a scoped equality between the rule input and
actual input. Caller and rule-local variables get distinct handles; repeated
occurrences share their respective handles. A proved inconsistent result removes
that rule. A satisfiable or undetermined result leaves the conditional lookup
pending. Neither result is permission to assign the caller's variable or discard
conditions controlling a constant output.

`examples/structural-solver.exfol` demonstrates the improvement:

```text
free = { 0 => ?x }
unknown = free(0)
same = { [?a, ?a] => true }
assert same([unknown, unknown]) == true
assert empty same([unknown, [unknown]])
```

Inspect `same([unknown, 5])` for a still-pending refinement. The native CLI and
browser playground use the same evaluator. Integration tests cover successful
assertions and output; residual tests verify that satisfiable refinements remain
pending and impossible branches do not remove other successes. Solver tests
compare complete correlated root sets against a finite reference interpreter.

## Next boundary

2d must retain branch constraints alongside results, preserve caller identity
through specialization, and define how subsequent lookup consumes them. Merely
proving that an assignment exists cannot turn a strict source check into a
universal proof. Domain exclusions, guarded control flow, and general resumption
remain later objectives.

External solvers may consume supported residual obligations after the mandatory
pass. Exfol retains its own representation and semantics; unsupported translation,
unknown results, and exhausted external resources must leave obligations intact.
No external solver dependency is introduced by this milestone.

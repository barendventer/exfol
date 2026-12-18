# Beta reduction: prospective minimum acceptance criteria

Status: proposal, recorded 2026-12-16. These are candidate minimum
requirements for the evaluator, not a description of current behavior.

Beta reduction here means applying an association to an argument and
substituting the argument for the association's bound variable. The
criteria below state when the evaluator must not residualize the redex,
and what it must preserve when it reduces. Resource exhaustion can still
produce reusable stopped work; these are capability targets, not permission
to exceed invocation limits. Strict application describes current behavior, not a final semantic commitment.
Before implementing workflow builders, decide between an infallible parameter
expression and non-strict default application; two pipeline forms remain an
alternative. Criterion 7 must be revisited if application semantics changes.
See [application and pipeline decisions](../docs/spec/application-and-construction.md#pipeline-decision-and-alternatives).

## Must-reduce cases

1. **Concrete value arguments always reduce.** Atoms, finite clouds,
   tuples, and extensional assemblies can be substituted without
   duplicating suspended work.

   Acceptance test: `(?x => [x, x]) 5` gives `[5, 5]`, with no residual
   application.

2. **Single-occurrence arguments always reduce**, in an ordinary
   evaluated position. Substitution neither duplicates nor discards the
   argument, so failure and multiplicity are preserved.

   Acceptance test: `(?x => x) ...{1; 2}` gives `1` and `2`; a failing
   argument makes the whole expression fail.

3. **Unconstrained variable arguments reduce by renaming.** There is no
   constraint work to duplicate or lose. Multiple occurrences must remain
   the same variable, not independent copies.

   Acceptance test: `(?x => [x, x]) ?y` gives `[y, y]`; constraining
   either component constrains the other.

4. **Ground partial application discharges ground constraints.**
   Specialization must not leave behind a large unevaluated constraint
   term when the supplied argument already settles it.

   Acceptance test: a partially applied relation such as `load "goat"`
   (from the farmer-puzzle example) carries no unevaluated
   `inCloud cargoTypes "goat"` constraint in its residual.

5. **Demanded redexes reduce before matching or precipitation.** If
   evaluation needs the result's shape to proceed, suspending merely
   transfers the problem to the matcher.

   Acceptance test: matching against `(?x => [x, "done"]) 5` succeeds as
   matching against `[5, "done"]`.

## Semantic invariants

6. **No duplication of nondeterminism or suspended work.** Textual
   substitution is wrong when the argument represents several correlated
   possibilities.

   Acceptance test: `(?x => [x, x]) ...{1; 2}` gives only `[1, 1]` and
   `[2, 2]`, never `[1, 2]` or `[2, 1]`.

7. **No silent discarding of argument-existence obligations.** An unused
   argument can still cause refutation if it has no results. This does not
   mandate eager evaluation or full enumeration: an existence proof can
   suffice where no remaining observation depends on its alternatives.
   Unresolved existence remains a conditional obligation, not unconditional
   success or proved failure. Preserve any correlations and alternatives
   relevant to surrounding uses; set semantics does not require enumerating
   duplicate derivations solely to count them.

   Acceptance test: `(?x => 5)` applied to a failing expression is
   refuted, not reduced directly to `5`.

8. **Constraints are preserved and intersected.** Reducing must not drop
   constraints attached to a variable, or duplicate them as independent
   copies. A constrained variable substituted into two positions remains
   one jointly constrained variable.

   Illustration:

   ```text
   (f ?a a) (?x: c x)  -->  (f ?x x): c x
   ```

   Both occurrences of `a` become the same `x`, and the constraint
   `c x` is carried once, jointly. The incorrect reduction would
   duplicate the argument into independent variables, as in
   `f ?x1 x2` constrained by `c x1` and `c x2` separately, losing the
   requirement that the two positions hold the same value.

   This distribution of a constraint outward is specific to
   associations. Constraints cannot distribute out of clouds or
   modules: a constraint inside a cloud stays attached to that
   element's context rather than becoming a constraint on the whole
   cloud, and a constraint on an individual binding inside a module
   stays attached to that binding.

   A whole module can itself be constrained, and importers can see its
   frozen constraints when they import it. But refutation inside a
   module happens per binding, as with elements of a cloud: one
   refuted binding does not refute the module. Only a constraint on
   the whole module can refute the module. Current behavior in which
   one refuted binding refutes the whole module is a bug.

   Budget exhaustion is a separate issue, and a bug in the design
   rather than necessarily in the implementation: a single global
   evaluation budget for a module, spent depth-first on one binding
   until nothing remains for the rest, makes one expensive binding
   block the module. Evaluation budgets need a scheduler that
   iteratively deepens a module: allocate work in rounds across
   bindings, suspend and resume individual bindings, and focus effort
   on commonly reused bindings whose results unblock many others.
   Minimum expectations: a trivial binding solves while an expensive
   sibling remains suspended; a reused binding is evaluated once and
   shared; raising the budget resumes from suspended state rather than
   restarting; and no binding starves indefinitely while others deepen.

   Budget exhaustion on a module does not suspend the entire module;
   it suspends individual bindings. Clouds are similar: exhaustion
   suspends individual elements, not the cloud. A suspension can still
   appear in a position expecting a module or a cloud, since modules
   and clouds can be solutions or return values of a computation. But
   a cloud or module written directly in source code never suspends
   as a whole: its elements or bindings may individually suspend or
   be refuted, while the literal construction itself is always
   available as a value.

9. **Reduction does not cross quotation.** Quoted code is data;
   beta-reducing inside it changes the represented program unless
   quotation semantics explicitly permit normalization.

10. **Collect contexts remain intersecting.** Substitution inside
    `collect ... from {...}` must not turn shared variables into fresh
    variables or lose the surrounding constraint context. Collecting a
    pair built from one constrained variable yields only jointly
    satisfying pairs.

11. **Capture is impossible.** Freshening must preserve the distinction
    between argument variables and variables introduced in the body.
    Nested associations reusing the same source name must not accidentally
    identify distinct variables.

## Summary

The sharpest minimum set:

1. Value arguments always reduce.
2. Single-occurrence arguments always reduce outside quotation.
3. Unconstrained variable arguments always reduce by renaming,
   preserving sharing.
4. Ground constraints created by partial application are discharged.
5. Reduction preserves failure, multiplicity, correlation, and
   constraint identity.

The first four say when beta reduction must happen. The fifth says what
counts as having performed it correctly.

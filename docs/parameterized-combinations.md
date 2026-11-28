# Parameterized composition and overlay

The first slice of higher-order operations constructs relations from operands
supplied as association parameters:

```text
compose = {[?first, ?second] => ?first then ?second}
overlay = {[?first, ?second] => ?first else ?second}
```

See [the executable example](../examples/combination-builders.exfol).
Applying `compose` to two known relations immediately constructs their composite.
Applying `overlay` immediately constructs left-biased overlay. There is no implicit
lifting or piping of ground values. A known scalar operand is an error, including
when clause refinement exposes it. If composition has no matching path, its
result is the empty relation value: it is distinct from a failed builder lookup.
An ordinary definition naming that result still requires `empty` acknowledgement.

Multivalued results, duplicate removal, cofinite identity operands, structural
symbolic rules and guarded exclusions use the existing relation kernels. Nested
constructors capture outer operands normally, so curried composition builders
work. Closed operations in association expressions are evaluated immediately;
parameter-dependent operations retain finite operand templates until specialization.
Template equality is canonical literal equality of scoped data, not semantic
comparison of the represented functions. Templates remain usable as relation keys.

## Scope and residuals

Private `Pattern.Combine` terms distinguish an operand template from a constructed
relation value. All occurrence collection, substitution, simultaneous renaming,
capture specialization, atom traversal, literal rendering and inspection traverse
both operands while preserving nested binders. Input patterns containing an
undetermined operation remain undecided rather than becoming mismatches.

Applying a template allocates any output-only parameters once, substitutes those
IDs into the snapshot, and attempts construction. Incomplete construction retains
a lookup whose specialized rule contains those same IDs. Replaying the original
uninstantiated rule would hide the variables from refinement and allocate new IDs
on each retry. Supplied caller variables and shared guard contexts are retained
as well. Explicit resumption can refine these operands; reconstruction preserves
the snapshot through ordinary source and explicit supporting bindings.

Invalid construction and incomplete construction are distinct private outcomes.
Neither becomes a guessed value or a proved empty relation. Guarded nonemptiness
checking can use identity as an additional finite witness candidate, but never
replaces an output variable or its solution space with that witness.

## Termination boundary

This slice does not execute represented rule bodies as calls. Materialization
visits a finite operand-template tree. Each operation uses finite existing table,
guarded-rule and occurs-checked structural composition algorithms. A composition
whose operands contain unresolved captures or nested/operation intermediates that
the kernel cannot safely compose stays residual. In particular, passing a builder
back into composition does not recursively expand its body. Existing guard targets
remain references to finite, previously constructed relations.

The additional guarded witness candidate is one already constructed identity
relation; candidate traversal remains finite. Output substitutions are finite and
acyclic. No retry-to-fixed-point loop, self-application evaluator, or recursive
execution primitive is introduced. Large finite products remain possible.

Parameterized application and output mapping remain subsequent work. Their
termination boundary must address self-application explicitly before executing
arbitrary higher-order bodies; absence of recursive source names is insufficient
to prove those calls terminate.

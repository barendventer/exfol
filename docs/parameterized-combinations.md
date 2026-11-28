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
lifting or piping of ground values. A supplied known nonrelation operand refutes that computation, including
when clause refinement exposes it. The impossible association is removed.
For example, `curried = {?f => {?g => ?f then ?g}}` gives `curried([]) == {}`:
the outer call returns a relation value with no surviving inner associations.
In contrast, `compose([[], {}])` has no outputs at all. If composition has no matching path, its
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

Refuted primitive domains, malformed scope errors and incomplete construction
are distinct private outcomes. Unknown operands stay residual; known nonrelation
operands cannot survive as successful computed branches. Guarded nonemptiness
checking can use identity as an additional finite witness candidate, but never
replaces an output variable or its solution space with that witness.

## Termination boundary

Structural materialization does not execute represented rule bodies as calls. It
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

## Bounded parameterized application

Parameterized bodies can apply a supplied relation and construct output-mapping
relations. The private `Pattern.Invoke` node preserves scope like `Combine`.
A template call executes only if its target contains no further executable call
templates. Calls into call-bearing relations remain residual; an ordinary
association wrapper preserves this boundary when reconstructing source. This
prevents both direct and growing self-application from acquiring another execution
layer on each round trip. Opaque returned relation values are data, not calls.

The evaluator traverses a finite template tree; every executed target is call-free
and uses finite matching and construction. Finite witness enumeration can establish
nonemptiness but never replaces the symbolic result with a witness. Domain tests
on call-bearing relations remain undecided because an input-pattern match does not
prove that the output computation succeeds. Broader call execution remains future
work, requiring its own termination argument.

## Operand-kind propagation (required, not yet implemented)

Known nonrelation operands are refuted today. Unknown operands are still retained
as computations without a positive relation-kind constraint. The next solver
extension must retain that requirement in the branch's joint solution space,
propagate it through aliases and captures, reject incompatible assignments, and
reconstruct it as usable source. Merely knowing that an operand is some relation
does not make its unknown composition or lookup a completed result.

Use finite allowed sets of built-in value kinds. “Not a relation” is the set of
nonrelation kinds; narrower ground-kind constraints use the same mechanism.
Logical variables are holes over these categories, not another category.
Function/injectivity requirements will be additional properties of relations,
with converse exchanging them. Their negations must not be confused with
nonrelation membership. Concrete constraint syntax remains to be settled.

# Binding inference within a module

Next implements [dependency-scoped refinement](dependency-scoped-refinement.md):
contradictions remove dependent contributions while independent branches survive.
Whole-context logical module exports remain a separate parity gap. The original
first-order implementation described below has a global module context; its
global annihilation behavior is not a rule for Next to preserve. Nonemptiness
checks and diagnostics remain separate from value propagation.

The first-order evaluator stores each eager binding's successful alternatives
with their constraints. The module context is a disjunction of compatible joint
assignments. A required definition conjoins its success condition with that context;
matching alternatives contribute disjunction, not simultaneous requirements.
Names and aliases retain logical identity. The solver never substitutes a single
satisfiability witness for the whole solution space.

For example, in [binding-inference.exfol](../examples/binding-inference.exfol),
`selected = choices(alias)` admits two correlated branches. The later required
`accepted = onlyTwo(unknown)` restricts `unknown` and `alias` to 2 and the earlier
`selected` to `"two"`. A use requiring 1 instead would contradict this requirement
and cause a static error. Earlier values are specialized from stored data; their
source expressions and allocation effects are not rerun.

Ordinary nondeterministic ground outputs remain result sets: if `x` has outputs
1 and 2 without a shared logical variable, `[x,x]` still has four outputs. Binding
inference shares logical variables and their conditions, not an implicit selection
of one output from every multivalued relation.

## Local and escaping variables

`x = free` introduces an unrestricted named result without a helper relation or
arbitrary input convention. Each `free` occurrence is independent and allocated
once across alternative contexts; aliases share it. A fresh variable can later
unify with another, unlike the inequality guarantee of nominal `new` tags.
Inside associations, `free` is an anonymous local parameter, instantiated freshly
on application. Attached declaration constraints such as `x = free where x != 0` pre-restrict
the result and participate in subsequent required-use refinement.

`f(?local)` introduces a variable local to that enclosing source expression.
Repeated occurrences of `?local` in that expression share it. Another expression
using the same spelling introduces a fresh variable. Association patterns retain
their independent rule-local scopes. Solved equations for call-local input names
are hidden after substituting their results; retained disequalities remain
inspectable rather than being projected with an unsupported rule.

If an output contains a variable and is assigned a name, subsequent uses of that
name share it. Distinct calls with output-only parameters still allocate distinct
variables. Inspection queries refine copies; they do not impose new requirements
on the compiled module. Each executed source `new` occurrence allocates once even
if several module contexts evaluate it; its resolved identity is reused across
those alternatives.

## Checked emptiness

- `empty no` binds the single value `{}`. `empty no = expr` checks that returned
  empty-relation value.
- `assert empty expr` checks absence without declaring a name. Successful `{}`,
  false, output variables, and stopped work do not establish absence.

There is no declaration for naming an empty result set. An ordinary binding with
no valid assignment is a static error. Solution spaces are not first-class values
in this implementation; inspecting constraints does not turn failure into a value.

A possible future experiment would forbid branch contributions by passing a
parameter required to be ignored later. Its syntax and semantics are undecided.
Any irrelevance check must account for both returned values and success conditions;
a constant output alone does not imply that a parameter is irrelevant. An
inconsistent parameter eliminates a branch, whereas an irrelevant input should
remain unrestricted.

For the comparison with using Haskell's `Void` to remove a sum constructor, see
[subtracting sum branches](data-and-codata.md#subtracting-sum-branches-comparison-with-haskells-void).
Branch-local inconsistency already eliminates alternatives; explicit domain
relations may parameterize future builders without introducing an empty value.

## Checks and support boundary

Definitions and required assertions are checked in source order; forward names
and recursive definition execution remain unsupported. An assertion does not
refine its operands to force success. Accepted representation equalities save
their evaluated operands and are rechecked against final module constraints;
ordinary bindings are rechecked so later elimination of their nonempty alternatives
cannot hide an unacknowledged empty relation. No assertion effects are replayed.
An assertion written before the definitions that would justify it may still fail
at that point; assertions are not deferred inference goals.

All accepted binding branches must be determined and proved satisfiable. Pending
work remains available through expression inspection but is rejected by required
source definitions, even alongside known successes. Value-only queries/exports
reject retained restrictions they cannot represent; inspect such bindings to see
values and conditions. Established module substitutions may be discharged after
specialization, but a returned variable with negative restrictions cannot be
presented as unrestricted.

The unit of inference is a source file and its lexical namespace blocks. Sealed
module artifacts instantiate an independent joint logical context per ordinary
import, retaining dependencies through captures. Within the importer, requirements
refine that instance without mutating the artifact or another instance. Exact-input
artifact caching is implemented; source bindings retaining stopped work remain
future work. See [module boundaries](module-boundaries.md).

## Termination

A finite source-order pass evaluates every definition eagerly and processes finite
branch products. Each merge invokes the terminating structural constraint solver.
Later definitions retain additional contexts and specialize earlier finite values;
they do not schedule earlier source for execution. A finite final checkpoint pass
conjoins final contexts with saved operands. No solver fixed-point iteration,
recursive unfolding, or replay of unchanged residuals is introduced. Branch counts
can grow substantially; termination is not a small-resource guarantee. Injected
effect providers must terminate as before.

# Core reduction, interactive refinement and source replacement

This is the accepted direction for the next solver work, not a claim that the
current implementation already satisfies it. Clouds are the language-level collection abstraction; their mathematical foundations remain open.

## Migration boundary

Apply this reduction contract together with [#3](https://github.com/barendventer/exfol/issues/3), [#5](https://github.com/barendventer/exfol/issues/5) and the [selected application contract](spec/application-and-construction.md). Preserve named identity and captured dependencies under substitution; unused ordinary arguments impose no existence obligation. Explicit required matches and guards remain binding. Distinguish irreducible intensions from unfinished work; [cloud cycle research](proposals/cloud-self-membership.md) is not an established matching law.

## Core work versus specialist descriptions

Associations are inspectable data with reduction rules understood by the core.
They are not opaque symbolic syntax merely because evaluation is unfinished.
Core comparison must respect justified association application, capture-safe
substitution and relational construction. A structural difference that those
rules can eliminate is not by itself a proof of inequality. If unfinished core
work prevents deciding unification, retain that obligation as a suspension;
do not report proved mismatch merely because evaluation could not finish.
A genuine distinguishing observation can still establish inequality.

Materialization is always a permitted reasoning step, including during comparison
and in association key positions. There is no policy boundary prohibiting core
association reduction there. An evaluator may refuse work because of resource
limits or defer it while seeking refinements that shrink the search; neither
choice establishes inequality. Every produced extension must remain correct.
Complete behavioral normalization is not guaranteed: a partial equality judgement
is honestly represented by a symbolic suspension carrying the remaining obligation.

Canonical literal equality of relations targets their extensional representation,
not the unreduced syntax used to construct them. Under set semantics, redundant
associations that add no behavior cannot distinguish otherwise identical relations.
A finite table over base values is not the only admissible proof: comparison may
establish equality from the joint constraint contexts of symbolic extensions.
If it cannot establish equality or a genuine difference, it must retain a
suspension. Different symbolic coverage, association counts, or unfinished normal
forms alone do not prove inequality. This requirement also applies to relation-valued
keys and to reductions needed to compare those keys.

A diagnostic may highlight an association proved redundant or overlapping without
introducing new inputs/outputs. Such provenance is outside the semantic value;
it cannot make two equal set-valued relations unequal.

This does not identify every symbolic expression with its interpretation.
Quotations and arithmetic, I/O, induction and recursion descriptions remain
literal data to the core. Their specialist interpreters/evaluators can establish
additional reductions and comparisons under their own contracts, even when the
vocabulary is blessed. No specialist execution is implicit in literal comparison.

Replacement by an established extension must preserve admitted observations,
including use as a key, application, precipitation, constraints and captures.
Do not interchange a bare association and a cloud of associations without proving
that change valid. Neither equality of materialized tables on a selected domain
nor printer idempotence alone proves equivalence of the original expressions.

## Substitution and unfinished dependencies

Capture-avoiding substitution into a known simple binder is a finite operation;
an unresolved argument is not itself a reason to prohibit that step. Preserve
shared identities, correlations, constraints and resolved nominal generation.
Substitution must not duplicate an independent search or replay `new`.
This is distinct from finding matches for a general input pattern and from
repeated reduction to a normal form. An unknown callable has no known body to
substitute into. Recursion descriptions need not be unfolded to substitute them.

Matching against refused work retains a matching/reverse-solving continuation.
Application with a refused or unknown callable retains that dependency and the
argument. Reduce independent arguments incrementally within the budget to expose
information, retaining any unfinished argument work and its context. No required
nesting order of suspension records is imposed: reusable meaning and dependency
sharing are the requirements.

Evaluation is interactive: new constraints can narrow variables, eliminate
branches, reduce search and resume matching or application. This applies within
a single expression/module context, not only when an importer refines exported
work. A suspension remains connected to shared variables and joint constraints;
its deductions must participate in solving instead of appearing only in diagnostic
text. Later information may discharge part of the obligation, enable evaluation,
or refute its dependent contribution while preserving independent alternatives.

The solver must reconsider affected pending work when its supported rules can
exploit a changed context. Blindly propagating the original suspension can lose
provable results and contradictions. No fixed scheduling order, complete proof
search or retry loop on unchanged work is required: mandatory analysis still
terminates, and budget exhaustion reifies the updated remaining work. Refinement
remains monotone and branch-local; discovery order is nonsemantic. Do not require
each operand to finish in isolation or fully expand a large domain before
propagating useful constraints. Crossing evaluator boundaries reifies the remaining
work and its context; internal mutable solver state is not an exported artifact.

For example, `f = free; foo = f 5;` retains the call and any justified restriction
on `f`. Refining `f` to `5 => 7` can resume `foo` to `7`; an incompatible atomic
callee refinement can refute the dependent call. The call result's kind is not
thereby constrained to be callable. Existing unknown-callee restriction propagation
has required failing [acceptance tests](agents/work/unknown-callable-narrowing.md).

Constraint scope remains explicit. In `value : not (f 5)`, the guard restricts
the alternative of `value` on its left; deductions inside it must not escape as
unconditional module-wide restrictions on `f`. Preserve the conditional joint
context instead. A programmer can bind a module value and constrain that value
to select a wider scope. Top-level constraint contexts applying to a whole module
remain a possible convenience, not syntax required or introduced by this work.

For `f = free; domain = eq f ...{{}; 5 => 7}; value = 99 : not (f 5);`,
inspecting `f` must retain both domain alternatives. `value` can retain `99` with
the joint condition `f = {}`; the other world has no `value`. If the condition
cannot yet be resolved or represented completely, retain reusable suspended work
for that uncertainty, independently of budget exhaustion. A representable
conditional value is instead a successful constrained result. Using it in another
expression carries its context into the dependent result, not into unrelated
bindings. In clouds, contexts remain attached to the affected members. Neutral
`let` or association/application wrappers cannot change this scope.

Products remain sugar over indexed relations. Before considering a separate
primitive product category, improve the solver's ability to infer product
structure and use it internally. Syntax can supply a hint but must not determine
meaning; equivalent hand-written relations have the same contract. Primitive
products are a last resort if this approach proves impractical. See the
[product-aware solving guidance](spec/application-and-construction.md#product-aware-solving).

## Optional refinement-aware resource allowances

A driver may grant additional work when genuine new information refines an
obligation. Replenishment is optional; it is not part of relation meaning and
refusal at an exhausted budget remains valid. Use changed semantic constraints,
not alpha-renaming, rediscovery of an existing fact or merely revisiting the same
suspension, as evidence of progress. Budget extension does not broaden variables,
drop obligations or justify either success or absence.

Repeated genuine refinements and distinct downstream obligations blocked on a
suspension can inform scheduling priority and its share of the remaining budget.
Resolving a shared dependency may unlock many uses. These are heuristics, not
proofs that the work is tractable: duplicate facts and repeated visits do not
earn additional allowance, and dependency fan-out cannot override a hard limit.

The mandatory pass must still terminate. Strict refinement alone is not a
termination argument: an infinite domain can admit an infinite descending chain
of solution spaces. Automatic replenishment therefore needs a finite invocation
ceiling, bounded extra grants, another valid termination argument, or a separate
explicit resume invocation. Per-obligation allowances may improve allocation of
work, but any enclosing explicit hard limit remains authoritative. No particular
global/per-binding scheduling or replenishment algorithm is required.

Current Next tracks one shared reduction allowance for source loading and query
solving/evaluation in an inspection invocation, not separate automatic budgets
per binding. Reconstruction actions have their own allowances. The checkpoint
resume API accepts new options and grants the paused continuation a new reduction
allowance without replaying completed work. Refinement-triggered automatic grants
are not implemented. Explicit nested evaluation quotas are distinct from binding
budgets and must not be silently bypassed by a global allowance increase.

## Large extensions

Keep access to extensions independent of an in-memory list representation.
A persistent indexed database, for example a disk-backed B-tree, may store an
already materialized extension. A compact symbolic description instead retains
work needed to expose its members. Do not conflate these cases or require either
to expand entirely into RAM. Solver obligations may demand further expansion,
but exhaustion preserves unfinished work rather than establishing absence.
Storage design and implementation are deferred; this adds no database primitive.

## Source replacement tooling

An explicit “replace with partial evaluation” action may materialize completed
work into the user's source so a later invocation can spend its budget on the
remaining work. It must replace with an equivalent full computation, including
all known alternatives and unfinished remainder. A known-output preview or one
satisfying assignment is not an equivalent replacement. A separate candidate
selection may intentionally narrow possibilities, but must be presented as such.

Required safeguards:

- Anchor the exact expression and source revision that were probed; refuse stale
  edits. Keep enclosing lexical/module and nominal dependencies applicable.
- Preserve captures, joint constraints, alternative correlations, remaining work
  and resolved effects; never replay nominal generation or execute described I/O.
- Validate through the shared semantic APIs using justified core transformations
  or a supported equivalence certificate. Unproved validation must not become a
  successful equivalent replacement. Reparse and canonical round trips are
  additional checks, not substitutes for semantic preservation.
- Apply one explicit, undoable edit with a preview. Keep the original source
  until the edit succeeds. A resource stop without a faithfully reconstructed
  remainder, or unavailable reconstruction, disables replacement. A cooperative
  budget stop with certified full residual reconstruction remains eligible; no
  stop authorizes dropping the remainder.

Current desktop support includes selection probing, asynchronous bounded native
probes, source freshness tracking, copyable reconstructed values and reusable
residual expressions, and undoable buffer edits. The desktop has selection-aware replacement actions using the shared evaluator,
parser-derived lexical declarations and simple association parameter scopes.
Existing shared variables retain source references during action reconstruction.
Core-only actions leave specialist operations opaque. No-op and stopped outcomes
are explicit non-edit rows; there is no closed-expression UI rejection policy.
It has no general equivalence certificate or complete source-goal context API;
complex patterns, comprehension scopes and introduction-bearing subexpressions
can still retain the original expression with a specific stopped explanation. See [the implementation record](agents/work/editor-code-actions.md).
Declaration/module/nominal checkpoints and general combined-result coverage remain
acceptance gaps where recorded in the checkpoint documentation.

## Next acceptance work

1. Capture-safe immediate beta reduction, including outer logical arguments,
   nested binders, sharing and retained constraints.
2. Core comparison that preserves unresolved reduction/matching obligations;
   audit occurrence-consuming cloud matching against set unification.
3. Reconstruction/reapplication tests for the full stopped computation and an
   incremental replacement/resume test with additional budget or refinement.
4. Revisit `outcomes` versus `outcomesSimple` using explicit valid core reductions.
   Establish a common representation or a distinguishing observation; do not
   predetermine equality from eight selected input checks. Keep the genuine
   accepted-input distinction of `converse` versus `converse converse`.

No runtime behavior is changed by this document. The current literal-comparison
implementation and its limitations are described in
[relation-value equality](relation-value-equality.md).

# Solver and evaluator conformance rules

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Scope and terminology

These are obligations on implementations of the language family. **Must** denotes
a requirement; **may** denotes an implementation choice within the declared semantic
profile. Solving and evaluation may be interleaved and share machinery. Their
correctness is judged by the meaning they preserve, not a required pass order.

A semantic profile fixes the meaning of partial computation, logical quantification,
constraint complement and interpreted equality. It also states optional execution
policies. Implementations of the same profile may differ in proof strength, scheduling,
representation and enumeration order; they must not silently change that meaning.
An interpreter is relation data describing reductions; an evaluator is the mechanism
and policy applying them. Merely expressing a reduction as a relation does not
prove that repeated reduction terminates.

## Component boundaries and reified intermediate work

Internal solver/evaluator state must not cross component boundaries. Whenever a
component returns or yields unfinished semantic work to a caller, another engine
or a tool, it must reify that work as a symbolic suspension. The representation
must retain the continuation and all scope, joint constraints, correlations and
established identities needed to preserve its meaning. A receiving component must
not require access to private engine state or a host-language continuation.
Ordinary constrained values remain distinct from suspended computation.

Quotations are first-class expression data whose structure programs may match and transform. A residual is an evaluator-level representation of a pending computation, not an additional Exfol value kind. Its possible results are ordinary Exfol values (or no results). Programs may match, compare and constrain those possible results; they must not observe the residual representation, stopping reason or fact of suspension. Matching must retain and propagate semantic obligations rather than reject a suspended operand merely because it is suspended. Components and external tools may inspect, transfer, refine and resume residuals. Compatible evaluator improvements must preserve justified conclusions. Constrained free variables are ordinary underspecified values; reconstructing residual source reconstructs the computation, not a quotation.

Opaque in-process checkpoints may be used internally for efficient resumption,
but do not satisfy this boundary contract by themselves. A hard process kill may
prevent a usable return altogether; it must not be reported as semantic absence.
Driver-owned live resources remain outside the pure solver/evaluator: symbolic
effect requests do not serialize operating-system handles or execute effects.

Transactions and nested savepoints are a likely common implementation pattern
for branching reasoning. Speculation must isolate sibling contexts and respect
the caller-provided root as its rollback floor. Rollback may discard a child
branch; it must not broaden variables in a surviving context, forget established
identity or observations, or undo/replay committed external effects. Savepoints
are not required surface syntax or a mandated implementation data structure.

### Refusal of recursive evaluation

The supported recursion schemes and recognition/proof procedures may be
implementation-dependent. An implementation must document its supported fragment;
recognizing a scheme does not by itself justify executing it without a termination
argument or the explicitly selected execution policy.

When recursive evaluation is refused, the evaluator must retain a reusable residual identifying the recursive description or scheme, its
arguments/current state, and the continuation needed to resume it. Captures,
nominal identities, joint constraints and correlations must survive reconstruction.
Completed partial work may replace the original description only through a
meaning-preserving transformation; unfinished branches remain explicit.

Refusal must be distinguishable from a completed result, proved absence, a returned
empty cloud and certified divergence. Constructively proved divergence is a
positive symbolic result under the selected divergence-detection contract, not a
refusal carrying unfinished work. Its verified claim and symbolic identity must be
preserved; diagnostic provenance alone is not the proof. A general runtime
evaluator may choose how to handle such a result under its declared execution
policy; panic is a plausible default, not a family-wide requirement. This runtime
handling does not reclassify the core result as refusal or proved absence.
An unsupported scheme,
missing termination proof or exhausted budget does not establish any of those
outcomes. Reasons and
resource measurements are diagnostics outside the semantic request. A receiving evaluator or external tool
may retain, meaning-preservingly transform or resume that residual under further refinement or another
evaluator without access to private producer state. In particular, the residual
must retain enough computational meaning for an explicitly selected general runtime
evaluator to execute it as unchecked, unrestricted recursion, even when the core
could not recognize a supported scheme or prove termination. It must not consist
only of a failed proof obligation, an unsupported-scheme label or a diagnostic.
Such execution may diverge; core refusal does not authorize it automatically.
The runtime evaluator remains subject to the selected semantic profile, established
constraints and explicit resource limits. This contract does not mandate
a new source keyword, one concrete suspension encoding, or support for every
recursion scheme; the shared request vocabulary and reconstruction examples must
be specified before interoperability is claimed.

## 1. Soundness and preservation of solutions

Let `Sol(C)` denote the joint assignments admitted by context `C`, under its
specified scopes and quantification. Adding a required constraint `P` must mean:

```text
Sol(C with P) = Sol(C) intersect Sol(P)
```

This is a semantic statement, not a demand to enumerate those sets. Solving may
simplify, substitute, specialize or retain a symbolic conjunction. A representation
change must preserve the same joint solution space, up to scope-respecting renaming
and projection of genuine private existential machinery. It must not replace that
space by one satisfying witness, a minimal relation or independent per-variable
approximations presented as exact solutions.

A solver must not discard a possible assignment without justification or admit
an excluded assignment as an established solution. Internal approximations are
permitted, but unresolved obligations must accompany them whenever needed to
preserve exact meaning. A satisfiability witness establishes existence; it does
not replace the constrained space with the witness.

Requirements narrow a variable's space. Rewriting a finite domain may filter it,
not restore eliminated possibilities. Constructing a different value by union,
complement or another explicit operation is not refinement of the old variable.

### Inferred relations and symbolic remainders

An inferred relation must retain functionality that the accumulated requirements
have not excluded. Known associations do not implicitly close its domain or make
them its only outputs. Use logical variables and attached constraints to represent
the unresolved remainder, rather than choosing a minimal satisfying relation or
requiring enumeration of complete candidates.

For example, if `f` contains only `1 => 2` and the complete equation `P.then(f, g) = h` (a mathematical equality obligation, not Next declaration syntax; `P` denotes an explicitly imported `Standard.Prelude`)
requires exactly `1 => 3`, inference requires `2 => 3` in `g` and excludes other
outputs at input 2. It leaves associations at other inputs unspecified. Their
possible inputs and outputs remain represented by variables and constraints;
they must not silently disappear because no observation required them.
This example uses mathematical composition/equality notation, not a new source
operator. A membership-only observation would not justify excluding other outputs
at input 2.

The remainder denotes possible still-admissible associations or subsets, not a
completed relation containing every permitted pair. A permitted pair is not thereby
proved present; lack of established membership is not proof of absence. Retain
joint presence/absence obligations across uses of the same inferred relation.
Fresh association-local match parameters must not be mistaken for one captured
unknown pair, or allowed to erase those cross-use obligations.

Further requirements narrow this symbolic remainder within its bounded refinement
context. Sealing closes and retains that context; an import refines a fresh
instance rather than reopening the original. Materialization and inspection must
preserve the remainder whenever it is still unresolved. They must not merge
alternative possible relations into a single relation containing their union.

This is a semantic preservation requirement, not a claim that general higher-order
synthesis is decidable or implemented. A solver without the requisite refinement
rule may retain the original lookup/equation as residual work. Any variable-based
remainder representation must justify its subset semantics, scope, correlations
and terminating transformations; freshness alone does not provide that proof.
See [the synthesis decision and reasoning](../relation-synthesis.md#accepted-direction-constrained-symbolic-remainders).

### Refinement of suspended obligations

Matching a pending application against a pattern constrains its possible results,
not its residual encoding. For example, if `f a` is pending, a match against `3`
may introduce a scoped logical result variable `x` with the joint obligations
`x in Results(f a)` and `x = 3` (metanotation, not new source syntax).
Preserve result existence, alternatives, correlations and all input dependencies.
A fresh unconstrained variable is not a sound replacement for a pending lookup.
The match may establish success, refute the branch, refine the pending work or
remain suspended. Refutation need not execute the pending application. Do not
categorically reject matching on suspended operands or require full resumption
before propagating a justified constraint.

Evaluation need not reach a computational normal form. A serializable ordinary
value with logical variables and joint constraints may be returned where its
existence and represented possibilities are justified; otherwise retain the
pending obligation as residual work, including any conditional existence.
Serialization preserves meaning, not necessarily reduction progress. This does
not require admitting arbitrary active redexes as first-class value structures.
The precise constraint encoding and extent of partial reduction remain research
and implementation questions.

Conformance cases must cover a pending match that remains unresolved, one refuted
by a later constraint without resumption, one enabled by refinement, and one
refined through a freshened imported joint context without mutating the exporter.
Independent alternatives must survive branch refutation. Compare justified
semantic outcomes across compatible evaluator capabilities, not residual shapes.

Pending work remains part of its enclosing refinement context, including within a
single module. Shared variables, joint constraints and justified information from
the pending obligation must remain available to other uses. A later refinement may
permit resumption, reduce the remaining obligation or establish dependent absence.
Suspension is neither a barrier to propagation nor permission to retain a stale
answer after a supported deduction establishes otherwise. Preserve independent
contributions when refuting one dependency.

Reconsider affected work when supported rules can exploit a changed context,
subject to the mandatory termination/resource contract. No particular worklist,
scheduling order, exhaustive reasoning or repeated retry without progress is
required. If work still cannot finish, export its updated symbolic obligation and
correlated context, not hidden live state or diagnostic-only restrictions. The
same requirement governs local solving and resumed imported contexts; crossing a
module boundary adds sealing/freshening, not the ability to refine for the first time.

Refinement-aware budget replenishment is permitted but optional. A policy may
increase an affected obligation's allowance after genuine semantic refinement,
while honoring explicit enclosing hard limits and mandatory termination. Strict
narrowing alone does not prove that replenishment terminates; infinite descending
constraint chains are possible. Bound automatic grants, retain a finite total
ceiling, supply another termination argument, or use separately requested resume
invocations. Global and per-obligation accounting are implementation choices.
Resource policy must not change which conclusions are justified; unresolved work
may still be returned at any exhausted allowance. See
[the implementation and policy notes](../core-reduction-and-replacement.md#optional-refinement-aware-resource-allowances).

## 2. Truth, existence and completion

Implementations must distinguish these observations, whether or not represented
as distinct host-language constructors:

| Observation | Required meaning |
| --- | --- |
| Established successful result | A value or joint constrained result whose existence is justified |
| Proved failure | No successful alternative exists under the stated context |
| Unresolved work | A represented computation or obligation has not been discharged |
| Proved divergence | Nontermination is established under the specified interpretation |

An unresolved obligation is not true, false, empty or divergent merely because
reasoning stopped. Exhausted fuel, cancellation, resource limits, unavailable
proof support and a repeated rule name do not alone prove failure or divergence.

One successful alternative establishes existential success even if others remain
unresolved. It does not establish completeness or success for every assignment.
A successful constrained result must retain its restrictions. An unrestricted
logical variable is a legitimate symbolic value, not intrinsically pending work.

Existential lookup success means at least one output exists. It does not establish
output uniqueness, complete domain coverage or equality of entire result sets.
Finding no outputs so far does not establish exhaustion. Invalid inputs and static
errors must not be reported as logical proofs about otherwise valid queries.

## 3. Branching, clouds and demand

The selected [application contract](application-and-construction.md) and issue
[#5](https://github.com/barendventer/exfol/issues/5) supersede prototype strictness.
Ordinary unconstrained binding does not impose argument existence. Required
structural matches, explicit guards and independently required constraints remain
obligations even if a bound parameter is unused. Demand must preserve shared
identity and correlated constraints without replaying allocations.

An empty cloud is a value; `any {}` has no results. Clouds are not callable.
Covariant `any` exposes inhabitants and `all` collects an exact extension;
contravariant behavior follows the selected variance contract, not implicit
strictness. Intensional clouds need not be enumerated or treated as suspensions.

Complete bracket products require jointly successful fields by their ordinary
guarded cloud elaboration. Sparse indexed association clouds may omit absent
fields. Neither construction implies uniqueness or implicit Cartesian distribution.
Contravariant bracket behavior derives from ordinary matching, not a special rule.

Where computations are jointly required, their contexts are conjoined and
inconsistent combinations are removed with justification. Shared variables must
preserve correlations; branch-local reasoning must not mutate sibling alternatives
or the source context during inspection. An unresolved required observation is
not proved absent or an unconditional success.

Concrete alternative collections admitted by the core must be finite. A relation
may have an infinite symbolic domain or range, but its representation and each
core evaluation's alternatives must remain finite symbolic data. Unrestricted
variables are retained as variables, not expanded into an infinite concrete stream.
Recursion can return a symbolic continuation rather than execute a generator
indefinitely. Merely bounding the number of observed elements does not certify
that an arbitrary generator has a finite remaining result set.

Enumeration order is implementation-dependent and does not determine relational
meaning or literal equality. Exhaustive enumeration of a finite, fully resolved
choice must expose all alternatives according to the specified duplicate policy.
An interrupted or incomplete observation must retain its residual and completion
status rather than claiming exhaustion. An implementation unable to establish or
materialize a finite result must preserve symbolic work or report the applicable
unsupported boundary; it must not silently truncate a relation. No non-symbolic
infinite-generator facility is required or admitted by this core contract.
An explicitly separate runtime extension may offer one, without using it as an
unbounded mandatory solver operation or pretending it is a completed core value.

For fixed admitted values, the selection-based construction law is:

```text
{ x => any {y; z} } has the same relational meaning as { x => y; x => z }
```

Distribution preserves guards, shared variables and local/captured scope. It must
not independently freshen captures or change correlated alternatives. In contrast,
`{ x => {y; z} }` returns a choice value, and `{ x => {} }` retains an association
returning the empty choice. The law establishes relational meaning, not a promise
that every intermediate expression tree is literally identical.

Explicit precedence operations such as left-biased overlay use their own stated
laws; they must not acquire meaning from incidental enumeration order.

## 4. Constraints and complement

Constraints act as selectors over values or joint assignments. When testing an
arbitrary relation as a guard, its output existence matters, while its inferred
restrictions remain part of the result. Outputs cannot be ignored in a way that
drops correlated requirements.

For a specified universe `U` of assignments and a logical selector `P`:

```text
Sol(not P) = U minus Sol(P)
```

The universe, quantification and interpretation must be specified. The definition
does not grant a complete procedure for proving membership or nonmembership.
Unknown membership must retain a symbolic constraint, not be accepted by negation
as failure to prove the positive case. There is no core laxity operator that
silently discharges unresolved guards.

For logical constraints whose interpretation admits ordinary complementation,
implementations may use double-negation elimination and De Morgan laws. Such
rewrites must preserve joint contexts and quantification. They do not automatically
justify reordering operational effects or replacing a partially defined computation
by an empty result. A profile with observable bottom must specify how that bottom
interacts with these guards before extending logical equations to partial programs.
A symbolic constraint may remain as compact syntax; full distribution is not required.

## 5. Scope, freshness and closure

Association-local parameters are fresh per match. Captured logical variables retain
their identity. Traversals and substitutions must respect nested binders, shadowing
and sharing, including captures inside relation-valued inputs and outputs. Formal
parameters must not be confused with escaping output variables or caller variables.
Occurs checks or an equivalent sound representation discipline must prevent invalid
cyclic substitutions; intentional symbolic recursion is expression data, not a
license for unchecked cyclic host values.

Each evaluation of `free` allocates a fresh variable in a bounded module context;
aliases retain that variable. Local requirements are collected in that context,
which must have an established closure point. Static namespaces retain no open
logical captures. Module sealing and instantiation follow the
[whole-context rules](sealing-and-instantiation.md), including caller arguments,
re-exports, independent instances and dependency-owned symbols.

Fresh nominal identities remain unequal except where aliases intentionally share
one. Structural equality, cache reuse and specialization must not merge distinct
allocations. Rechecking, probing and restoring an established instance do not replay
resolved allocations. Runtime effects are not executed simply by inspecting or
loading an interface.

I/O requests remain data during solving and evaluation, including backward
solving, narrowing and explicitly unrestricted reduction. Only an explicitly
selected runtime driver realizes them. Its contract governs external ordering,
branch commitment, transactions and observation reuse; incidental reduction or
search order does not establish those guarantees. Solver/evaluator improvements
must preserve the selected semantics and retained obligations without realizing
requests or replaying completed interactions. Driver responses can supply data
for further refinement within the remaining branch's context. See
[the effect boundary](../effects-and-self-hosting.md#solverevaluator-and-runtime-driver-boundary).

## 6. Termination and residual computation

Mandatory analysis, solving and core evaluation must terminate on finite admitted
input representations. An extension must have a termination argument, using finite
structural traversal, a decreasing measure, explicit bounds or another justified
method. Detecting repeated states alone does not bound computations with continually
changing states. No unbounded retry-to-fixed-point loop may be hidden in mandatory
checking, module resolution or normalization.

Core evaluation should perform reductions it can justify under its supported
terminating policy. It need not decide every terminating computation. When it stops,
it must retain a faithful ordinary expression for the remaining work, including
scope, joint constraints, supplied arguments and resolved effects. Saving and
reconstructing that expression must not silently restart completed effects or
reset limits whose persistence is part of the chosen execution policy.

Explicitly constructed symbolic requests are values, unlike residuals of their evaluation. Constructing a self request succeeds even
if interpreting it indefinitely would diverge. Proven-divergence expressions may
be exposed through the prelude; implementations need not recognize every divergent
case. Mapping such an expression to bottom, data or a failed branch is a profile
choice, not an arbitrary per-query implementation fallback. Productive infinite
enumeration is distinct from nonproductive divergence; previously produced results
must not be confused with an empty stream. No particular driver policy is selected
by this contract.

An explicitly selected runtime policy may permit execution without a termination
guarantee, or impose stricter fuel limits. Scheduling, laziness and speculative
execution are separate from semantic strictness. Strictness specifies bottom
propagation in a position; it does not mandate full recursive evaluation of every
component or a particular execution schedule. Speculation must not destroy a
result obtainable under the selected semantics. A runtime result alone is not
proof that a mandatory static obligation has been discharged.

## 7. Equality, normalization and proof stability

Core association computation is not an opaque specialist interpretation.
Comparison must respect justified core reductions; unresolved association
application, matching or reverse solving retains its obligation rather than
failing solely because it could not be evaluated. This does not implicitly
interpret quotation, arithmetic, I/O, induction or recursion descriptions.
See the accepted [core reduction and interactive replacement direction](../core-reduction-and-replacement.md)
for the boundary and current implementation gaps.

Canonical literal comparison of core relations targets their extensional
representation, including set semantics, alpha-renaming, nested scope, sharing,
product order and nominal identity. Materialization is always permitted when sound,
including during comparison and in key positions. Resource limits may cause refusal;
seeking further refinements may justify deferral. Neither is a prohibition on
association reduction or proof of inequality. Redundant associations contributing
no new behavior cannot distinguish relations under set semantics. Joint symbolic
constraint contexts may establish equality without finite base-value enumeration;
otherwise unfinished core comparison retains a symbolic suspension. It is distinct from interpreted
semantic equality. A profile must specify both rather than presenting derived
host structural equality as either one without justification.

Interpreted comparison reports equal, not equal or unproven. Different residual
representations do not alone prove semantic inequality. For unchanged operands,
context, nominal identities and interpretation, compatible improvements preserve
previously justified equal and not-equal conclusions; unproven may become either.
Changing the query or correcting a soundness defect is a different situation.
The [normalization compatibility contract](../normalization-contract.md) provides
the detailed precedent; prototype-specific assertion forms there do not add a
family laxity operator.

Meaning-preserving normalization may change stored syntax. No requirement of
complete semantic normalization follows from canonical literal comparison.

## 8. Inspection, diagnostics and tooling

For scoped reconstruction `N = read after show`, require:

```text
N(value) has the same meaning as value
N(N(value)) has the same canonical representation as N(value)
```

These laws apply to higher-order relations and constrained values. Analogous reconstruction laws apply to residual computation descriptions at component boundaries, not as value equality or program-visible structure. They may assume the extraction scope's existing nominal bindings;
they do not require durable cross-version serialization. A proved failed evaluation
has no result value that must be printed as an expression.

Materialization is presentation, not selection of a solution. A renderer should
attempt full relation expansion when it can establish that the complete canonical
source fits within a configurable default of 30 lines. It must stop the attempt
when the bound is exceeded or unsupported symbolic work remains. Define the layout
used for line counting independently of editor width. Preserve shared constraints,
canonical second round trips and the distinction between associations in one
relation and alternative possible relations. Large or unresolved structures stay
compact and reusable; the threshold does not affect language semantics.

Diagnostics and source provenance remain outside semantic values. Suppressing a
warning does not override associations or change constraints. Probes use immutable
snapshots; they do not refine the required source context or reopen sealed modules.

## Conformance evidence

Each supported solver rule and evaluator reduction must document its semantic
justification and, for mandatory work, its termination argument. Validation should
include finite reference comparisons, correlated and contradictory constraints,
alpha/capture cases, nominal identity, empty versus failed results, incomplete
negative queries, scoped round trips, sealing, and retained symbolic recursion.
Adding proof power must not regress established sound conclusions. Unsupported
cases must remain symbolic or be diagnosed as unsupported where a boundary requires
resolution, not be encoded as successful or failed results by convenience.

A profile must explicitly settle duplicate semantics, partial-function/bottom laws,
negative observations of partial computations, required proof boundaries and
optional execution/progress guarantees. These are declared semantics, not hidden
choices made by a solver's implementation algorithm.

## Replaceable solvers and heuristic proposals

Solver replacement changes implementation strategy, not the selected semantics
or preservation obligations above. Trusted conclusions require validation justified
by the implementation's soundness boundary; a candidate proposed by an untrusted
backend is not automatically a solution. Bounded heuristic search may return
candidates or unresolved work but may not certify exhaustion from a failed search.

Prefer predictable, verifiable symbolic solving and synthesis wherever practical.
Agent/LLM proposal search is an optional fallback for work the evaluator has
refused to resolve, not a prerequisite for compilation or ordinary evaluation.
Refusal here means retained unresolved work, not proved failure or absence of
solutions. Refusal makes that work eligible for delegation; it does not itself
invoke an agent, authorize an external request or change the work's meaning.
Delegation requires an explicitly selected driver policy and applicable external
service authorization. Ordinary compilation and evaluation must remain usable
without an agent backend.

A delegated problem must reify the remaining obligation, its joint constraints,
scope, sharing and necessary dependencies as reusable symbolic data. Private
solver/evaluator state does not cross the boundary. The agent receives a closed
problem description and may propose candidates or checked refinements, but it
cannot reopen the producer's sealed context. Candidate validity and claimed
refinements require independent checking at the selected soundness boundary;
the agent's assertion of correctness is not evidence. Unverified proposals must
remain distinguishable from established restrictions and accepted solutions.

An agent may refuse a problem or exhaust its budget and return suspended symbolic
work. Such a result must preserve the original obligation together with any
justified refinements and remaining subproblems; it must not discard unchecked
possibilities or silently assert success, failure or search exhaustion. Search
history, budget reports and explanations are diagnostic metadata, outside the
semantic representation. Explicit witness selection remains distinct from
refining a solution space: one verified candidate does not eliminate its other
possible solutions.

Agents may call symbolic tools to explore branch-local candidates. Logical
savepoint rollback does not require erasing the agent's exploration history, but
remembered branch-local conclusions do not become assumptions of the restored
context. Tool results must identify their supporting context/assumptions; reuse
requires checking applicability or justified transport. Savepoint controls are
session-local machinery, not exported semantic state.

Tooling may materialize results into source through an explicitly selected edit.
An equivalent replacement must preserve meaning, constraints, captures and
remaining work under the selected interpretation, with reusable reconstruction.
Inserting one verified candidate is a distinct, explicit selection that may narrow
possibilities; candidate validity alone does not establish replacement equivalence.
Neither operation authorizes execution of described I/O effects. See the
[agent-assisted synthesis proposal](../proposals/agent-assisted-synthesis.md).

Explicit witness enumeration may maintain a separate, monotonically narrowed
search context that excludes prior joint answers. It must not replace or mutate
the original symbolic solution space. The [candidate-search architecture](implementation-architecture.md#replaceable-solver-backends-and-candidate-search)
details the separation, including an optional GenAI proposal demonstration.

# Implementation roadmap

This roadmap starts with a small boolean demo and grows only after the relational
semantics are explicit. Syntax in these notes is illustrative. The phases below
track the design milestones; some finite-fragment work is already implemented,
as summarized below. Remaining generalizations are planned.

Implement the initial prototype in Haskell with Nix-provided GHC/Cabal and HLS,
GADTs where appropriate, qualified imports, documented algorithms, and executable
doctests. Provide a reproducible developer environment and build/test entry points;
include `vscodeWithExtensions` packaging and common-task launch scripts. See the
[implementation approach](implementation-approach.md) for teaching, testing, and
tooling expectations. The source-located parser and example fixtures are implemented;
a terminating structural solver and constrained-result inspection are implemented.
A finite/cofinite evaluator implements eager relation operations
and named exits, with injectable UUID allocation for `new`. First-order symbolic
matching, eager composition, reversal, positive guards, and output-only results
are implemented through a separate scope-safe rule kernel. Residual inspection
preserves stopped computations and solved branch restrictions. Guarded symbolic
domains, explicit one-pass resumption, and nonsemantic elimination explanations
complete the first-order residual milestone; richer solving remains incremental. See
[evaluation support](evaluation.md). See the parser contract in
[syntax and examples](syntax-and-examples.md).

Hard constraint for every phase: the static analyzer terminates on every input.
Definitions cannot execute recursion; symbolic recursive expressions are data.
Every analysis and normalization algorithm must have a termination argument, and
unsupported cases must produce a terminating diagnostic rather than unbounded
evaluation. Separately selected program evaluators may diverge.

## Resumable build scheduling and module allowances

Bring durable intermediate build artifacts, a sequential fair scheduler and
per-module-instance allowances forward into the remaining declaration/module
checkpoint milestone. Finite work quanta are resumable scheduling boundaries,
not a permanent fixed reduction ceiling on the whole build. Complete the shared
context/guard correctness prerequisite, then deliver scheduler and allowance
experiments with atomic, versioned restartable artifacts. Independent bindings
and modules must progress while expensive siblings remain pending.

Keep work quanta, module allowances and hard user invocation limits distinct.
Start allowances in build-driver configuration. Delay explicit import/export
fueling and override syntax until scheduler and per-module experiments have been
tested and reviewed. Parameter-dependent module requests need a terminating,
bounded interpretation; they cannot override user limits. Parallelism is later.
See [the implementation sequence and acceptance contract](build-scheduling.md).

Refinement-aware prioritization remains an optional scheduling investigation;
strict narrowing can occur along infinite chains and cannot justify unlimited
budget resets. Each core invocation terminates. An automatically continuing build
driver requires a separate explicit execution policy; finite quanta alone do not
make an unbounded whole build terminate. Current shared source/query budgeting
remains implemented behavior until replaced. See [existing resource-policy details](core-reduction-and-replacement.md#optional-refinement-aware-resource-allowances).

## Unknown-callable narrowing acceptance

A suspended call retains semantic information about its callee, not only a
human-readable diagnostic. For `f = free; foo = f 5;`, an atomic refinement
`eq f 5` must be refuted; the result `foo` itself can still be atomic. Preserve
dependency-local elimination, independent bindings, shared identities and usable
reconstruction. Concrete compatible refinements resume the call in either
refinement order. Required acceptance tests run via `./scripts/dev next-callable-test`;
see [the audit and implementation gap](agents/work/unknown-callable-narrowing.md).

## Immediate guard-existence dependency repair

The new paired association-input/output coverage includes `(w : ?x) => x`
and `?x => (w : x)` across ten value structures, with reconstruction and call-local
freshness. Those checks pass. Separate required regressions expose that
`gate = free; guarded = 7 : gate;` incorrectly retains 7 after later required uses
refute `gate`, including after joint reconstruction. Prioritize preserving this
constraint-operand existence dependency within the current guard-ownership work,
before broader inverse exclusions or scheduling. `7 : {gate}` must still survive:
the cloud itself is a successful value even if its member disappears. Preserve
independent bindings and branch-local ownership, without coercing variables to
Booleans or making guards module-wide demands. See
[the examples and support boundary](next-constraints.md#free-variables-used-as-constraints).

## Planned any/all duality and non-strict application

Include as-patterns in this syntax iteration: an alias names the already matched
value and its existing context, introducing no fresh logical variable, equality
obligation or additional correlation. Alias elimination must preserve sharing,
captures and nominal identity; it must not duplicate `free`/`new` introductions.
Choose concrete syntax using whole-input aliases alongside inverse collection.

Decision (2026-12-22): use declarative `any`/`all` terminology, adopt non-strict
application and remove implicit cloud callability in the upcoming redesign.
`any` exposes individual cloud members as alternatives; `all` collects alternatives
as a cloud, including the empty cloud. Neither implies enumeration order or selecting
only one candidate. Clouds must be explicitly exposed before their callable members
are applied. Keep `match` and `collect` reserved; also reserve `anything` and
`infallible` without assigning either additional semantics.

These are selected design directions, not implemented parser/evaluator behavior.
Design the coordinated grammar and non-strict matching/refinement contract before
migration; preserve inspectable residuals, sharing and correlations throughout.

Requirement for the selected unary `any`/`all` design (not implemented
syntax): their input-position behavior must respect reversal of their
expression-position meaning. `(any ?x) => g x` gathers the supplied alternatives
into a cloud for `x`, including `{}` when there are no alternatives. This is an
irrefutable input form and requires explicit integration with application
strictness; it is not merely a spelling change for existing precipitation.

`(all ?x) => g x` expresses an exact cloud match: solve for alternatives whose
collection is exactly the supplied cloud under set semantics. Do not implement
this as independent member selection or subset matching. Retain joint correlations
and all restrictions on the alternatives; no ordering or multiplicity is implied.
A known atom cannot match a collected cloud. Unknown inputs or inverse collection
that cannot yet be solved must retain constrained symbolic work, not prove failure.
A call to `all` alone is not grounds for suspension: an undetermined cloud may
be represented by a cloud-valued logical variable with exact collection constraints.
Keep a successful constrained solution space distinct from unfinished evaluation;
suspend only actual remaining computation or solving obligations, preserving those
alongside any established result information. Lack of a concrete enumeration alone
does not establish unfinished work. Specify empty-cloud behavior and
introduced-variable scope before implementation.

Acceptance must cover empty, singleton and multiple-member clouds; reject known
atoms; preserve exact coverage and correlations under later refinement; and
reconstruct unresolved inverse collection as usable source. The `any`/`all` syntax,
non-strict application and removal of implicit cloud callability remain a
coordinated syntax/semantics change, not a claim about the current parser.

## Immediate reconstruction requirement: correlated individual bindings

Complete this in the current guard-ownership and constraint-reconstruction work,
before declaring that work complete or proceeding to resumable build scheduling.
Materializing a variable's finite alternatives must not erase their dependency
on other bindings in the extraction scope. Probing one binding is not an implicit
request to project away those dependencies.

For the joint alternatives `(x,y) = (1,10)` or `(2,20)`, reusable source for `x`
may be equivalent to
`...{1:((?v=>v=>{}) y 10);2:((?v=>v=>{}) y 20)}`. Equality may be inlined; no
standard-library dependency or new syntax is needed. The reference to `y` must
identify the existing correlated binding, not an independently refreshed copy.
An equivalent explicitly shared context is also acceptable.

For inline replacement, preserve all restrictions and shared logical identity
needed for later refinement or refutation. The schematic form may need
`(...{1:eq y 10;2:eq y 20}):x` if those guards omit support, but this is not a
mandatory dependency on an old representation. If the extension faithfully
represents the same shared solution space, filtering it already preserves
refutation and no extra `:x` is necessary. This applies inside modules as well as
at boundaries; a module binding name alone does not establish context sharing.
Reify any necessary support without introducing recursive definitions. A separate
code action may request a detached snapshot. Sealing may discharge support only
when equivalent restrictions and sharing survive in the sealed artifact.

Acceptance must reconstruct `x` alone in its extraction scope, then refine `y`
to 10 or 20 and obtain only 1 or 2 respectively. Incompatible refinements remove
the corresponding contribution; unrelated branches survive. Cover aliases,
captures, module import freshness, stopped work and stable repeated reconstruction
in the same scope. Joint `(x,y)` tests remain necessary but do not substitute for
this check. The current native probe returns bare 1 and 2 for `x`, while joint
probing and live refinement preserve correlation; this is an active correctness
gap. See [the round-trip contract](inspection-round-trip.md#correlations-with-bindings-in-the-extraction-scope).

## Core extensional comparison priority

Canonical relation equality targets extensional set representations. Sound core
materialization is permitted everywhere, including comparison and key positions;
there are no hard position-based restrictions. Refuse under resource limits or
defer to gain narrowing information without deriving inequality. Eliminate the
current structural-comparison gaps: redundant associations adding no behavior
cannot distinguish equal relations, and joint symbolic constraint contexts may
prove equality without a finite base-value table. Otherwise preserve an explicit
comparison suspension. Proven redundant overlap can be an IDE diagnostic outside
semantic data. See [the accepted contract](core-reduction-and-replacement.md).

## Immediate diagnostic policy follow-up

Routine refutation traces are now opt-in in Next. Completed empty outer bindings
receive bounded summaries; deeper contextual/module loss reporting remains
incomplete. Before claiming the full policy, implement nonsemantic export
expectation metadata and importer-scoped intentional acknowledgements. Preserve
metadata through sealing, independent imports, source reconstruction and merging
semantically equal alternatives without affecting equality or solutions. No
annotation handler is currently advertised for this. See the
[policy](diagnostics-policy.md), [current slice](agents/work/selective-diagnostics.md)
and [metadata design](agents/work/selective-diagnostics-design.md).

## Planned shared parser/editor grammar

The user selected a Haskell-defined shared grammar on 2026-12-11 when
comprehension syntax triggered the earlier reminder. Plan a representation that
generates the Haskell frontend and editor parser definitions (including
Tree-sitter JSON if appropriate), with precedence, staging, semantic parser
parity and generation reproducibility tests. Migration is deferred to a dedicated
milestone; do not couple it to comprehension implementation. Keep current
parser/highlighters aligned and retain parity tests meanwhile.

## Shared variable parity progress

Dependency-scoped declaration refinement now eliminates dependent contributions
while preserving independent constants, alternatives, partial relation rows and
closed module exports. Saved captures retain that behavior through inspection
and reconstruction. See [dependency-scoped refinement](dependency-scoped-refinement.md)
for the algorithm, termination argument and remaining logical export gate.

The next evaluator now propagates finite joint substitutions and disequalities
through aliases, calls, guards and required declarations. Constrained inspection
returns one reusable expression preserving shared identities across alternatives;
strict I/O refuses contexts it cannot retain. See [support and boundaries](next-constraints.md).
Stopped lookups and their surrounding applications now have a structured
inspection path and reusable source; see [the exact boundary](next-stopped-lookups.md).
Query-local introductions are implemented in shared native/browser probe APIs.
Structural continuations, mixed outcomes and ordinary logical module contexts
are implemented; see [stopped work](next-stopped-lookups.md) and
[module contexts](next-module-contexts.md). Budget checkpoints, generative imports,
separate Next compilation and full symbolic relational solving remain parity work.

## Current priority: next-version parity sprint

Tests now run serially with hard per-suite memory/time containment and identifiable
resource failures; see [development](development.md). A native `next-constraint`
process reached approximately 25.2 GiB resident memory before the kernel killed
it. Recursive substitution into completion-cache snapshots caused the regression;
snapshots now remain immutable and are resolved on demand. The existing
unused-capture regression passes under a 128 MiB heap limit. The evaluator's reduction counter alone does not
bound intermediate data, environment traversal or host allocation. An explicitly
budgeted test evaluator should expose configurable work limits and report
interrupted/undecided work, never absence or a passed assertion. Keep this separate
from the eventual conservative evaluator's termination obligations.

Structural stopped work and mixed-result aggregation now include exporting
stopped computations whose shared variables are further refined by an importer,
then resuming from saved work without replaying resolved allocations. Separate
successful/pending binding stores and whole-context ordinary import freshening
support this behavior. See [module contexts](next-module-contexts.md) and
[the work record](agents/work/structural-stopped-work.md).
Allocation sharing and reconstruction now pass the bounded native acceptance
suites, including newly completed leaves in mixed work and independent import/call
activations. Guards now use finite existential coverage over known answers,
without discarding unfinished membership or conditional branch constraints.
Conditional positive and negative guard reconstruction and shared allocations
have regressions; general coverage remains conservative. This is not full parity.
Qualified captures of another module's pending binding now reconstruct through
structural saved-work projection. Tests preserve incompatible refinement worlds,
nested namespace paths, shared allocations and canonical second reconstruction.
Generated rule/product binders avoid the helper names introduced by source sharing.

Canonical literal equality now compares supported closed callable structures with
association-local alpha-renaming, unordered idempotent clouds and preserved
captures, sharing and nested scope. It performs no application or specialist
reduction. Semantic set consumers share a positive duplicate proof, preserving
captured applicability through reconstruction. General open higher-order solving
remains separate. See [literal equality](relation-value-equality.md) and its
[validation record](agents/work/next-canonical-equality.md).

The [dependency-scoped local refinement correction](dependency-scoped-refinement.md)
and ordinary logical module sealing/freshening are implemented. Further work must
preserve independent-branch survival and the distinction
between direct existence dependencies and ambient proof facts.

The current priority order follows [the project feedback](../user_inputs/dec4_3pm.txt):

The immediate development-enabling task is [bounded evaluator profiling](agents/work/evaluator-profiling.md),
ahead of further speculative parser/solver optimizations. Start with shared
phase/reduction measurements and a machine-readable CLI report, then reproduce
the self-parser budget gap on controlled inputs. Add native GHC allocation/time
profiling and targeted workload comparisons as needed. Attribute source/binding
costs after the basic counters establish useful boundaries; editor visualization
and debugger transports follow later. This tooling supports parity rather than
replacing required solver acceptance. Refactor measured bottlenecks or audit seams,
not the whole evaluator in advance of evidence.

[Solver feedback and reusable checkpoints](agents/work/solver-feedback.md) has
completed the allocation-free query slice. Declaration/module/nominal source
checkpoints remain required work; diagnostics and profiling must not be mistaken
for completion of those semantic capabilities. The milestone now also includes
[sequential fair scheduling, module allowances and durable intermediate artifacts](build-scheduling.md).
Do not wait for import/export fuel syntax or editor parallelism to begin it.

The next focused solver objective is [core reduction and interactive refinement](core-reduction-and-replacement.md):
capture-safe beta reduction, retained matching obligations, comparison consistent
with core reductions, and a set-matching audit. Specialist descriptions remain
literal data. Revisit the island equality example after these improvements.
Explicit equivalent source replacement should reuse certified full residuals;
UI scaffolding does not complete semantic replacement validation. Large indexed
extension storage is a later implementation investigation, not required eager
RAM materialization.

1. Recover solver/evaluator parity with the original demo, including materializing
   concrete relations from the prelude composition and overlay examples. Passing
   lookup tests alone does not establish materialization parity.
   Guarded whole-input field refinement through finite cloud inclusion is
   implemented, preserving all inferred alternatives and allowing extra fields; see the
   [parity acceptance case](parity-sprint.md#guarded-whole-input-patterns-and-cloud-inclusion).
2. Improve playground inspection alongside each recovered capability, preserving
   variables, joint constraints and reusable representations.
3. After full parity, remove superseded implementation, documentation, tests and
   other legacy artifacts. Correct misleading foundation claims as encountered:
   primitive atoms remain distinct from relations in the accepted design.
4. Add explicitly requested bounded exploration of potentially unbounded work,
   then assess printer conventions and bidirectional syntax improvements.

### Query-local variable introductions (implemented)

Inspector expressions may introduce named logical variables using `?name`
without adding declarations to the source editor first. The native probe and
actual browser evaluator share the same scope-aware elaboration.

- `cond(false, ?x, ?y)` in the partial-evaluation example returns the symbolic
  variable `y`; the unused `x` contributes no restriction to that result.
- Query-owned introductions allocate distinct variables once per query. Ordinary
  lexical references to their names preserve identity, including repeated uses
  across calls, alternatives and constraints. Respect existing name-collision
  rules and keep nested association binders and quotation stages separate;
  their introductions must not be hoisted into the query scope.
- Exercise successful narrowing, contradictory refinements and independent
  variables. Query-local refinement must not mutate source bindings or leak
  into a subsequent probe. A new query establishes a fresh local context.
- Successful constrained outputs and stopped computations retain their local
  variable scope and joint constraints in reusable source. Require meaning
  preservation and stable canonical source on the second round trip.
- Tests cover the shared probe API, actual CLI process and browser WebAssembly
  engine. The partial-evaluation demo includes the motivating query. Required
  cases are passing integration tests, not expected refusals.

Elaboration traverses finite surface syntax and allocates once per query-owned
introduction before hygienic indexed lowering. Query scope covers the whole
expression, so `(x, ?x)` and `(?x, x)` share the same meaning. Explicit source
associations, modules, quotation stages and inert annotation arguments remain
separate scopes; generated array rows do not create source binder scopes.
Reconstruction binds query variables explicitly and retains canonical source.
See [scope and lowering](next-desugaring.md#query-local-introductions).

The default core must not reject work it has established terminates merely because
an arbitrary fuel allowance ran out. Explicitly selected budgeted evaluators remain
useful for tools. The current bounded bootstrap evaluator does not yet meet this
target; removing a cap without a termination argument is not a solution.

The feedback's printer rules are candidates, not adopted serialization rules.
Inspection should expose useful structure, group outputs sharing a key, and
simplify constraints while preserving meaning. Partial tuple rendering must respect
the distinction between ordinary indexed relations and complete `[]` products;
missing fields cannot be reprinted with sugar that eliminates the whole value.
Context-sensitive interactive views must remain separate from canonical round-trip
stability. Workflow/comprehension sugar is deferred pending tractable,
unambiguous reconstruction in both directions. No new sugar is committed here.


The [parity sprint](parity-sprint.md) prioritizes explicit modules, inverse solving,
reusable relations, nominal I/O protocols and a shared-Wasm next-version browser
mode so existing demos can be adapted. The [transition gates](next-transition.md)
remain the criteria for retiring the original prototype.

## Exfol-written parser and general evaluation

The [Exfol parser milestone](exfol-parser.md) now parses expressions, declaration
files and its own source using grammar relations written in Exfol. General
relation/association matching and a bounded symbolic-recursion interpreter support
it. Array and complete-product sugar is eliminated before execution; see
[the desugaring boundary](next-desugaring.md).
Prioritize literal elaboration, useful parse diagnostics, scoped elaboration and
reverse/joint solving next. Pause new application-specific I/O features. The host
XML implementation remains a runtime harness, not a working Exfol application.

## Required next-version prelude acceptance

The [explicit prelude import policy](spec/standard-library.md) and real candidate
definitions in `library/next/relations.exfol` now anchor `next-prelude-tests`.
Prioritize making these integration cases pass through general module, inverse
solving and reusable inspection support. Do not add host implementations of
`then`, `else` or `converse` to satisfy the library tests. Lookup-only success is
not completion when a returned relation cannot round-trip. Finite-table materialization
now derives candidate domains from the ordinary library bodies; exhaustive
composition/overlay/converse tests check the resulting tables and second source
round trips. Finite downstream selectors also bound structural preimages, including
repeated fields, closed captures and cloud duplicate collapse. Unrestricted inputs
and unsupported structural work remain symbolic; finite witness selection cannot
replace the unresolved remainder. Broader symbolic-domain and shared-context parity
remain open. See [the finite preimage work record](agents/work/symbolic-preimage-materialization.md).


## Agent process and authoring tools

Use [role ownership and capability handoffs](agent-workflow.md) for substantive
work. Exfol application algorithms remain in Exfol; missing general capabilities
are delegated to a different runtime owner and independently reviewed. The
[pure JSON probe and tooling queue](agent-tooling.md) support the current
parser/solver priorities. LSP/MCP adapters and bounded debugging depend on shared
semantic APIs; they must not introduce a second implementation of the language.

## Language-family iteration (started)

The independent [family frontend](next-iteration.md) starts alongside the existing
prototype. Its grammar, reconstructed examples and syntax round-trip suite are
implemented and validated in the pinned Nix environment. Annotations and the
pure check protocol are implemented; annotated example assertions await the
new evaluator and are not yet executed as semantic tests. Scoped elaboration and the
new evaluator follow. Existing prototype acceptance tests remain in place.

## Console effect-driver experiment (started)

The next iteration now has [native and simulated terminal/file I/O](terminal-io.md).
The first runner requires one determined request per step. The final console
execution experiment must add branch-local snapshots, nested savepoints,
rollback, explicit commit and external-observation policy. This is intended
work, not a claim that the first runner already supports transactions.
Use cat, echo and tee-style integration tests; consider Linux ps after directory
listing and race/error handling are available. The simulated handler is reusable
by a future playground terminal/filesystem adapter.

## Browser tooling foundation (implemented)

A mobile CodeMirror playground compiles the shared parser/evaluator to WebAssembly
and exposes strict checking and residual-aware inspection. It provides lexical
highlighting/completion, located diagnostics, local drafts, and source download.
This is editor infrastructure, not additional solver power or an implemented LSP.
The optional pinned browser toolchain and reproducible commands are documented in
[the playground guide](../sites/exfol-playground/README.md).

## Immediate priorities

The numbered sections below organize the design milestones; the current execution
order is:

1. **Equality assertions — first pass complete.** `assert left == right` checks
   supported equalities in Exfol integration programs. The CLI can check files
   without an exit binding. `assert empty expr` also checks proved absence of
   outputs without defining a name. Bare assertions compare stored representations;
   semantic partial equalities and their strict/permissive source assertion forms
   are separate follow-up work. See milestone 3a.
2. **Residual constraints and resumable solving — first-order pass complete.**
   Scoped contexts, binding inference, guarded symbolic domains, explicit
   resumption, and elimination explanations are implemented. Unknown membership
   and witness searches remain residual, not a completeness promise. See the
   smaller objectives and [resumption contract](resumption.md) below.
3. **Constrained reusable inspection — first-order pass complete.** Attached
   `where` clauses, pre-restricted `free` declarations, readable closed values,
   and CLI `source` reconstructible solution spaces are implemented. Round-trip
   tests cover admitted higher-order values, joint kind constraints and refused
   computations too. The same invariant applies to future extensions. See 4b.
4. **Higher-order closure — bounded milestone complete.** Admitted values can
   occupy either side of associations, including symbolic relations and builders.
   Scoped captures, literal keys, composition/overlay, bounded application/output
   mapping, positive kind constraints and combined demonstrations pass their
   acceptance and round-trip tests. Unsupported execution retains symbolic work;
   this is not unrestricted higher-order evaluation or relation-pattern synthesis.
   See the completed objectives below.
5. **Functional relations — first pass complete.** `function` literals construct
   input exclusions; `injective` constructs output exclusions. Both preserve
   within-row multiplicity and can be combined. Positive property
   domains refine joint contexts and converse propagates the dual requirement.
   Table checks are exact; symbolic checks remain conservative and reconstructible.
   See [support and limitations](functional-relations.md).
6. **Inductive data and structural evaluation — list/tree first pass implemented.**
   Exfol-defined visitor folds construct application/self request data; the generic
   driver evaluates checked decreasing arguments under bounded call expansion.
   Lists and branching trees have examples and tests, including malformed input,
   unresolved structure, backward refinement, returned relations and reconstructed
   symbolic work. This is not a general induction prover. Incremental all-result
   collection remains an acceptance follow-up: determined heads, proved exhaustion
   before nil, and a symbolic tail for unfinished work. It needs an explicit
   association-observation/enumeration contract; do not pretend one arbitrary
   lookup result enumerates all results. See [structural evaluation](inductive-evaluation.md).
7. **Modules — ordinary and generative sealed imports implemented.** Versioned artifacts jointly
   reconstruct selected exports, hidden constraints and captures. Each import has
   fresh logical variables; ordinary imports preserve nominal identities. The CLI builds source-dependency graphs, reuses unchanged source/interface
   inputs, and invalidates affected dependents. Source-only dependency edits that
   preserve the sealed interface leave importers unchanged. Cycles are rejected. Tests cover
   diamond re-exports, cross-export alternatives, reconstruction and clean versus
   incremental builds. Generative imports freshen owned tags consistently while
   preserving dependency tags. Persistent declaration identities across edited-source
   rebuilds remain deferred. See
   [commands and boundaries](module-boundaries.md).
8. **Infer library-defined relation operators — next after ordinary modules.**
   Materialize higher-order definitions of composition and overlay to match the
   current primitives, rather than merely wrapping equivalent lookups. Complete
   stages 8a–8d below before considering removal of either primitive. This is a
   nontrivial relation-inference demonstration, ahead of basic arithmetic and
   Unicode/string processing. Generative imports are not a prerequisite.
9. **Data sugar — gated by the representation checkpoint.** Keep manual list/tree
   encodings and structural reduction experiments moving, but postpone committing
   to declaration syntax until bootstrap sequences and compact inspection are
   settled. Elaborate sugar to relations and declaration-scoped fresh tags.
10. **Inspection and diagnostics.** Improve eliminated-branch explanations
   alongside the representation and data work. Diagnostics remain useful now;
   they need not wait for the foundation migration. Coinduction and general codata
   reasoning remain later work.

Inductive data support is important to Exfol's usefulness and is an immediate
experimental objective, not merely a speculative extension. These priorities may
share implementation work. Equality assertions are available without waiting for
completion of a general symbolic solver. The bounded higher-order milestone
extends the reconstruction guarantee. The functional-relation first pass is complete; list/tree structural evaluation and ordinary module artifacts are implemented;
library-defined operator inference is next, followed by basic arithmetic and
Unicode/string processing.

## Evaluator maintenance foundation (implemented)

Before extending solver behavior, the evaluator was separated behind the unchanged
public `Exfol.Evaluator` API. The private table kernel enforces canonical construction;
allocation/effect/checkpoint updates have one runtime owner; expression traversal,
joint constraint refinement, and source binding validation occupy separate layers.
Public-boundary contract tests protect variable freshness, correlated alternatives,
effect timing, residual snapshots, and final checks. Existing exhaustive table and
solver tests remain in place. See [the module map](evaluator-architecture.md).
This is a behavior-preserving refactor, not completion of pending solver features.

## Priority 2: smaller objectives

Solver-interrogation primitives such as `isFree` are deferred. Focus on relational
construction, composition, application, and inspectable results. The internal
constraint machinery below still supports those operations; it does not require
introducing programmer-facing solver predicates at this stage.

### 2a. Define the residual-result contract (implemented first pass)

- Distinguish proved failure, successful concrete/constrained results, and an
  undetermined computation. An unconstrained output variable is already a valid
  symbolic result, not necessarily a stopped computation.
- Specify an inspectable residual description containing the unresolved operation,
  its operands, and the shared logical context. Attach the stopping reason and
  source information as separate nonsemantic diagnostics.
- Keep domain membership and solution existence distinct from representation
  equality. Library residual comparisons compare stored representations; source
  assertions still require completed operands. Neither infers that a residual
  lookup succeeds or fails.

Completion: documented result examples and acceptance tests distinguish all
outcomes without choosing branches or accepting unproved required checks.

Implemented: opaque completed/incomplete outcomes, separate existence status,
resolved-operand residual descriptions with shared-session contexts,
nonsemantic diagnostics, library inspection/comparison APIs, and CLI inspection.
Source bindings retain proved-satisfiable contexts; stopped work is still rejected. See [the contract and limits](residual-results.md).

### 2b. Introduce scope-safe shared constraint contexts (foundation implemented)

- Preserve logical identity across tuples, alternatives, captured values, and
  successive evaluation calls. Freshen rule-local variables on instantiation.
- Support equality, conjunction, disjunction, and explicit inconsistent/unrestricted
  contexts. Preserve correlations instead of independent variable candidate sets.
- Encapsulate construction, substitution, and context combination; validate scope
  rather than relying on the unchecked Core constructors. Establish the policy
  for moving values between independent sessions.

Completion: scope, aliasing, capture-avoidance, and correlated-alternative tests
pass; equivalent binder renamings do not alter the represented constraints.

Implemented foundation: `Exfol.Constraint` provides scoped variables, tuple/atom
terms, equality, conjunction, disjunction, unrestricted/inconsistent formulas,
simultaneous substitution, sealed bundles, and capture-avoiding whole-context
import. Inspection numbers binders canonically by first occurrence. Hspec tests
cover sharing, independent imports, destination capture avoidance, constraint-only
variables, correlated alternatives, alpha renaming, and cyclic substitutions.
The evaluator's allocation supply now uses this scoped machinery instead of an
independently maintained next-ID counter.

Evaluator lexical environments retain successful conditional alternatives and a
shared disjunction of module contexts under 2d.1. Inspection refines immutable
copies rather than updating those environments. Lexical symbolic captures now retain
shared contexts; explicit residual resumption is provided under 2f.

Transfer policy: a constraint bundle is a sealed scope. Import its complete joint
formula and roots into a destination builder to freshen variables; import once
and share the resulting terms when aliases must remain aliases. Independent
imports are independent copies. Raw evaluator values and inspection IDs are
session-local and must not be merged or compared across independently evaluated
sessions. There is no checked evaluator-value transfer API yet; it must import
all associated constraints and retain nominal tags before that boundary opens.

### 2c. Extract a small terminating constraint simplifier (first pass implemented)

- Reuse first-order unification for structural equalities and propagate its
  substitutions through the shared context. Simplify finite alternatives and
  explicit contradictions without discarding unresolved obligations.
- Return proved inconsistent, proved satisfiable, or undetermined with residual
  constraints. Record a termination argument for every simplification rule.
- Keep explanations outside the semantic context. An unchanged residual is a
  legitimate fixed point, not a reason to retry indefinitely.

Completion: concrete cases agree with the current evaluator; unsupported cases
retain their meaning and stop. Do not promise a complete constraint normal form.

Implemented: `Constraint.simplifyWith` shares the occurs-checked first-order
unifier with rule composition/matching, propagates substitutions through joint
roots, distributes finite alternatives, removes contradictions, and preserves
unknown atom equalities. Results distinguish existence from branch discharge.
Tests include finite reference enumeration and stable residual simplification.
See [the solver contract and termination argument](constraint-solver.md).

The evaluator now removes conditional matches proved inconsistent, including
finite occurs-check contradictions. Solved caller refinements are retained by the
2d constrained-result interface. The
[structural solver demo](../examples/structural-solver.exfol) shows this boundary.
External solver adapters may consume later residuals without defining Exfol's
semantics; no external solver dependency is needed for this first pass.

### 2d. Resume lookup on symbolic inputs (first-order inspection pass implemented)

Implemented: conditional first-order lookup produces inspectable values with
solved caller restrictions. Tuple products conjoin those restrictions, preserve
correlated alternatives, and remove contradictions. Subsequent lookup and eager
relation operations consume specialized values without losing their contexts.
Output-only parameters remain fresh and shared correctly. Unknown atom equations
and unsupported operations retain their joint context in stopped work. See the
[constrained-results demo](../examples/constrained-results.exfol) and
[result contract](residual-results.md).

Source bindings now preserve proved-satisfiable constrained results under 2d.1.
Assertions do not impose constraints to make themselves true, and value-only APIs
still reject restrictions they cannot retain. Retrying already stopped work is explicit under 2f; ordinary expression
traversal never retries it automatically.

- Match relation rules against constrained inputs, combining each branch's
  constraints with the caller's context. Preserve correlations and output-only
  parameters; eliminate only branches proved inconsistent.
- Return conditional results where success remains undetermined. Keep actual
  empty relation values distinct from absent lookup results.
- Apply the existing required-binding policy when nonemptiness is unproved;
  expose residuals through inspection/evaluation APIs without silently accepting
  the binding or treating them as failure.

Completion: symbolic lookup produces concrete answers, proved failure, or a
faithful residual, with regression tests for repeated variables and alternatives.

### 2d.1. Infer binding constraints across a module (first pass implemented)

`free` now introduces anonymous logical variables directly. Source occurrences
allocate once across alternatives, aliases share identity, and association-local
anonymous binders freshen per application. Examples use this instead of dummy
input calls to an output-only-variable helper relation.

This is a core use of the solver: usages describe what a binding can be, providing
inference without separately declared value-classifying types. It must work within
one module independently of sealed import instantiation; it does not depend on the
optional external-solver or interactive-resumption APIs in 2f.

- Replace the value-only source environment with bindings that retain their values
  and complete joint contexts. Aliases and repeated uses share logical identity;
  rule-local parameters still freshen per application. Keep alternative branches
  correlated rather than conjoining mutually exclusive choices.
- Propagate requirements from later uses back through the shared binding context.
  A fresh variable introduced in a call remains local unless retained in its
  result; named results containing free variables share those variables across
  subsequent uses. This does not require making every call module-global.
  Retain all satisfying assignments symbolically instead of selecting one witness.
  A constrained result is acceptable when the required existence check is proved;
  being constrained alone must no longer trigger the current strict diagnostic.
- Check required bindings against the accumulated module context. If no compatible
  assignment exists, report a static failure. `assert empty` checks absence
  without introducing a binding; `empty` checks a returned empty relation.
  Eliminating one alternative does not invalidate surviving alternatives.
  Returned empty-relation values remain distinct from an empty solution space.
- Keep unproved required checks distinct from proved inconsistency: retain residual
  obligations for inspection and apply the provisional error policy for required
  checks. Do not turn failure to find a contradiction into proof of satisfiability.
- Specify a terminating constraint-collection/propagation pass over the finite
  module, including dependency handling and final check points. Preserve the ban
  on recursive definition execution; do not iterate unchanged residuals forever.
  Seal the resulting contexts at future module boundaries under the existing
  [module policy](module-boundaries.md).

Completion: source-to-CLI tests accept a constrained binding, refine it through
later uses and aliases, retain correlated alternatives, and reject incompatible
requirements on the same variable. Equivalent independent-use orderings produce
the same solution space. Diagnostics identify conflicting uses without affecting
semantics.

Implemented first-order pass: eager bindings retain alternatives and shared
contexts; later required definitions refine earlier names and aliases. Call-local
parameters are fresh per expression; escaped output variables remain shared.
`assert empty expr` checks absence without contributing a failed requirement to
the module. `empty` names a returned empty relation. Checks retain the provisional
error policy for stopped work.
Assertions check at their source position and accepted equalities are rechecked
against final contexts using saved operands; ordinary bindings are rechecked for
unacknowledged emptiness. No source effects are replayed. See
[the binding contract](binding-inference.md) and
[example](../examples/binding-inference.exfol). Lexical captures are implemented;
ordinary and generative sealed imports are implemented; richer interfaces remain follow-up work. Explicit saved-work resumption is
implemented under 2f; retaining stopped computations in source bindings is separate.

Possible later experiment: explicitly forbid branch contributions using a parameter
that must be ignored downstream. Establish its meaning and a terminating check
before adding syntax; impossible assignments and unrestricted, irrelevant inputs
must remain distinct. This is not part of the current binding implementation.

### 2e. Represent domain exclusions and symbolic control flow (implemented first-order pass)

- Give `OutsideDomain` exact semantics over already constructed relations. Retain
  unresolved exclusions as constraints; support decidable finite cases first.
- Construct symbolic `else` by constraining right-hand associations to inputs
  outside the left domain. Express `unless` using the same machinery, and combine
  symbolic rules with identity exceptions without choosing an unresolved branch.
- Simplify known membership cases using the terminating kernel. Treat a successful
  symbolic output as defined only when its branch's existence is established;
  otherwise preserve the existence condition.

Completion: finite reference tests agree with eager tables; unresolved guards and
overlays preserve both possibilities with complementary constraints.

Implemented finite/cofinite slice: scoped disequalities and finite-domain
exclusion, substitution through negative constraints, and satisfiability witnesses
that do not replace symbolic roots. Unknown-input lookup on identity-exception
tables retains explicit rows and a complementary identity background. Thus finite
`unless` and overlay with global identity expose their restrictions rather than
stop. Positive/negative constraints propagate jointly through result composition.
See [the domain-exclusion contract](domain-exclusions.md) and
[demo](../examples/domain-exclusions.exfol). First-order symbolic overlay and
complement additionally construct guarded associations, preserving complementary
conditions and whole binder scopes through composition and converse. Concrete
membership is decided where supported; quantified/output-only or unresolved
inputs can retain an explicit absence computation. Finite witness checks establish
relation nonemptiness without changing stored binders, and unknown checks remain
errors for required bindings. See [the symbolic demo](../examples/symbolic-domains.exfol).
This is a terminating partial solver, not complete quantified negation.

### 2f. Add explicit refinement and resumption APIs (implemented first pass)

- Accept a residual and compatible refinements, invoke the selected solver, and
  return the remaining context/results. Preserve variable scope across steps.
- Define how external solvers communicate assignments, residual constraints, and
  claims. Specify which claims the core checks or explicitly trusts; an external
  result must not silently become a core proof.
- Allow fuel-limited or stronger optional solvers without weakening termination
  of the always-run solver. Do not automatically drive optional solvers to
  completion or retry an unchanged residual indefinitely.

Completion: a test starts with an unresolved lookup or guard, supplies additional
information, and resumes to a concrete result or proved failure. Staged and
one-step solving agree on the cases supported by both.

Implemented: `resumeResidual` accepts session-scoped equations expressed as parsed
expressions, rechecks them with the core, and visits saved work once. Resolved
effects are values and cannot replay. Staged/joint refinement, inconsistent
assignments, unchanged fixed points, domain guards, and scope errors are tested.
Optional solvers may propose hypotheses through this API; no external proof or
unsatisfiability flag is trusted. Completed-constrained-outcome refinement and
source bindings retaining stopped work are separate extensions. See
[the API and optional solver boundary](resumption.md).

### 2g. Integrate provenance and end-to-end examples (implemented first pass)

Future module-aware diagnostics follow the [draft provenance policy](diagnostics-policy.md):
bound inherited elimination history at imports, but retain caller-facing
explanations for specialization driven by supplied module parameters. Group and
budget local diagnostics without discarding semantic constraints. This policy is
not yet implemented.

- Explain where solving stopped and which refinements eliminated branches.
  Diagnostic metadata and partial-match acknowledgements cannot affect behavior.
- Add Exfol programs and API integration tests covering residual inspection,
  refinement, resumption, and an unexpected empty result explained through its
  eliminated branches. Compare results with provenance enabled and disabled.
- Keep diagnostic equality procedures and their assertion policies separate from
  literal equality of residual representations.

Completion: the supported cases are demonstrated end to end, remaining unsupported
cases have precise diagnostics, and each mandatory pass has a termination argument.

Implemented: `outcomeDiagnostics` reports failed lookup, structural/occurs-check
conflicts, incompatible joint equations, and rejected domain guards, separately
from semantic alternatives. `stripOutcomeDiagnostics` preserves existence and
representation equality; regression tests verify this. `explain` displays the
records, and source/CLI examples plus finite reference checks cover construction,
lookup, refinement, and elimination. Minimal unsatisfiable cores and complete
source dependency chains remain diagnostic improvements, not solver semantics.

## 1. Specify the finite relational core

- Add primitive reversal (`converse`, provisional name), swapping each
  association's input and output. Cover multivalued inverses, double reversal,
  reversal of composition, and the empty relation.
- Evaluate `then` and `else` immediately at compile time, constructing the resulting
  inspectable association tables. Do not introduce deferred composition or overlay
  evaluation in the first pass. Supported symbolic rules remain association data.
- Define literal values, pairs, associations, relations, and `empty`.
- Specify relation equality extensionally, with duplicate associations removed.
- Specify `else` as left-biased overlay by input domain, independently of the
  `function` keyword.
- Specify `then` as relational composition, including existential intermediate
  matches and deduplication of resulting associations.
- Record associativity, the two-sided identity of `empty` for `else`, and its
  two-sided annihilator behavior for `then`.
- Implemented: ordered `function` and `injective` literals accumulate input and
  output exclusions before canonical storage. They preserve within-row
  multiplicity without automatically checking uniqueness. Separate property
  constraints support scoped captures and reusable source. Exact table
  checks and conservative symbolic proofs retain the termination boundary. See
  [functional relations](functional-relations.md) for remaining proof limitations.
- Define a lookup result that distinguishes failure from success returning the
  empty relation as a value.

Completion criterion: small finite examples have unambiguous lookup, overlay,
composition, and equality results.

## 2. Add symbolic associations and identity

Closure milestone: relations must accept and return any admitted value, including
other relations and singleton relations representing associations. The executable
acceptance cases in `test/higher-order/` cover relation keys/results, higher-order
application, lexical capture, composition builders, and output mapping. Missing
support remains ordinary failing tests. Reduce eager expression-language power if
needed to preserve closure and terminating mandatory analysis, rather than remove
relation values from either association position.

### Higher-order implementation objectives

The closure requirement is unified, but these capabilities have separate tests
and completion criteria:

- **4a. Scope-safe nested associations — evaluator slice complete.**
  Existing private rules derive and canonicalize local binders jointly across
  input, output and constraints. Nested terms represent
  local versus enclosing references explicitly and scope-aware transformations
  preserve their distinction. Tests cover dangling references, accidental capture, shared captures,
  output-only/constraint-only binders and freshening. Direct kernel tests verify
  simultaneous parent-ID permutation and specialization of captured guards while
  preserving child locals. The general Core remains
  unchecked. Transport of already closed values need not wait for captures.
- **4b. Relation-value transport — admitted-value slice complete.** Return,
  duplicate and pass symbolic relations through identity without evaluating them
  or requiring semantic equality. Preserve their nested binder scopes and the
  source round-trip invariant, including shared captured logical contexts. Tests
  include compound values containing kind domains, guarded rules, empty relation
  values and operation builders, through identity, converse and composition.
- **4c. Relation-valued keys — literal closed-value slice complete.** Use total
  literal comparison of constructed canonical representations. Associations are
  unordered and duplicate-free; alpha-renaming is association-local; tuple order
  and sharing matter. No semantic proof is required for a key mismatch. Caller
  logical variables still unify. Test symbolic/guarded keys, nesting, nominal
  identity, converse/composition and reconstructed-key lookup. Kind-mask order
  and duplicates canonicalize; operation-builder binders alpha-normalize even
  after transformations, while tuple key order remains significant. See
  [the equality and scope decision](relation-value-equality.md).
- **4d. Parameterized operations — bounded milestone complete.**
  - **4d.1. Relation constructors:** supplied operands work with `then` and `else`,
    including multivalued/cofinite/guarded operands, nested captures and resumable
    output-only operands. Results are constructed eagerly when operands are known.
    See [the scope and termination argument](parameterized-combinations.md).
  - **4d.2. Application:** supplied call-free relations execute inside templates;
    call-bearing targets remain faithfully reconstructible residuals, including
    direct and growing self-application.
  - **4d.3. Output mapping:** nested captures support output mapping, including
    deduplication, failed branches and multivalued results.
  - **4d.4. Positive primitive-domain constraints — implemented.** Store and propagate
    an unresolved operand's relation membership, rather than only refuting known
    nonrelations. Use finite allowed built-in value-kind sets; relation complement
    is all nonrelation kinds. `kinds [relation]` supplies a first-class domain restriction; direct
    `value in relation` clauses express positive membership and inspection prints
    inferred kind masks in that form. See
    [kind constraints](kind-constraints.md).
    Preserve joint branch contexts, aliases, captures, import freshening and both
    round-trip laws. Explicit declarations and inferred primitive requirements
    must use the same representation. Membership alone does not complete a lookup
    or determine a relation's associations. Keep function/injectivity
    requirements as relation properties; converse exchanges the two.
    Regression cases: successful unknown relation constraints; equality/alias
    propagation; later ground assignments refuted; disjoint kind intersections;
    alternative branches retaining different restrictions; nested captured
    operands; inspection/resumption and canonical source reconstruction. Include
    the distinction between a failed call and a returned empty relation.
    Termination: finite kind-set intersection and checks on resolved outer value
    constructors, integrated with the existing finite scoped substitution pass.
    No search over all relations or retry-to-fixed-point evaluation is allowed.
    Function/injectivity checking needs a separate conservative termination argument
    when implemented; a value-kind check alone cannot establish either property.
  Every slice retains faithful reconstructible residuals for unsupported work;
  do not introduce unrestricted recursive execution.
- **4e. Lexical capture construction — admitted slice complete.** `constant`,
  nested constructors and independently specialized returned relations preserve
  captured identities and joint contexts. Explicit `^(expression)` references
  and lexical `let` supporting bindings preserve source reconstruction, including
  correlations across later calls and retained kind masks. Child shadowing cannot
  capture an ancestor's kind requirement. Explicit enclosing call expressions
  retain their evaluation boundary during reconstruction; unsupported capture
  computations remain residual rather than executing on read. General relational
  pattern synthesis remains separate work. See [captures](captures.md).
- **4f. Combined demonstrations — complete.** The executable
  [higher-order example](../examples/higher-order.exfol) combines builders as
  data/keys, composition, output mapping, converse and inferred concordance
  inputs. It includes a deliberately refused call-bearing target. Multivalued composition,
  output-map deduplication and pointwise agreement pass their acceptance cases. Each earlier
  slice includes its own round-trip tests and termination argument; serialization
  is not postponed until this final integration step.

The current implementation passes all current higher-order acceptance tests within the
bounded execution slice. This does not enable unrestricted higher-order execution.

Binder-safety milestone for the general Core representation: the current raw `Association` permits incorrect binder
sets. Before implementing producers or transformations (substitution, composition,
overlay, reversal, and normalization), replace unchecked construction with a
scope-safe representation or a validated, encapsulated construction API. Prefer
deriving redundant occurrence information rather than caching it independently.
Traversal must include input, output, and constraints, respect nested binders, and
distinguish local parameters from captures; simply binding all encountered IDs
would change lexical meaning. Cover dangling references, accidental capture,
freshening, output-only parameters, and variables appearing only in constraints.
Unused local binders are not automatically dangling references; specify whether
they are allowed or normalized away. Correctness takes priority over traversal
cost until measurements demonstrate a problem.

The evaluator already uses a private canonical representation for its finite/identity
fragment; this milestone concerns extending the general symbolic Core safely.

The representation skeleton is in `src/Exfol/Core.hs`: GADT terms and recursive
constraint formulas, shared solution spaces, and separate diagnostic provenance.
It is representation only, not an implemented solver or normalized relation API.
See [development instructions](development.md) for the Nix environment and checks.

Accepted first-pass direction: represent identity using one association with a
locally bound abstract parameter, rather than enumerating a universe of values:

```text
identity = { ?x => ?x }
```

- Distinguish bound parameters from fresh tags and strings. Scope each rule's parameters
  to that association for the initial implementation.
- Represent bindings independently of names, using de Bruijn indices, abstract
  binding trees, or another canonical binding representation.
- Recognize alpha-equivalent definitions as equal: `{ ?x => ?x }` and `{ ?y => ?y }`
  have the same internal definition.
- Implement input matching and capture-avoiding substitution with parameters as
  constrained logical variables, including output-only variables. Preserve shared
  variable identity and correlations across input/output structures.
- Start the terminating solver with structural equality, finite alternatives,
  and supported exclusions needed by overlay and guards. Conjoin simultaneous
  requirements and disjoin alternative association matches. Give each algorithm
  a termination argument; relation application uses already constructed rules.
- Use recursive constraint formulas to represent mixed intensional and finite
  extensional restrictions without a separate mixed-state datatype. Preserve a
  variable's identity separately from the shared formula. `AllOf []` represents
  unrestricted assignments and `AnyOf []` no assignments. Constraint normal form
  is explicitly deferred; document that raw syntax is not semantic equality.
- Implement symbolic composition through matching/unification of intermediate
  expressions, with fresh rule-local variables and explicit failed matches.
- Extend the representation for reversal of symbolic rules: reversing
  `{ ?x => "fixed" }` gives `{ "fixed" => ?x }`, whose output is not determined
  by input matching. Specify constrained output parameters and their lookup and
  enumeration behavior; do not silently reject or misinterpret this consequence
  of reversing a supported relation. There is no blanket restriction requiring
  output variables to be determined by input matching.
- Establish `identity then f = f` and `f then identity = f` for the supported
  fragment through normalization.
- Enumerate identity's symbolic definition as one association. Keep enumeration
  of concrete instances separate; it is not required for this phase.
- Specify how finite exceptions shadow or are shadowed by symbolic input patterns
  under `else`. Preserve exclusions symbolically where necessary, or report an
  explicitly unsupported case rather than silently changing the relation.

Completion criterion: identity lookup returns its input; renaming its parameter
does not change equality; composing identity with finite boolean relations
preserves those relations; overlay examples obey input-domain precedence.

## 3. Build the boolean demo and exact static checks

- Express boolean identity, negation, and binary boolean operators using the
  supported association forms and pair inputs.
- Add parallel predicate examples using restricted identities: success/failure
  rather than literal boolean results, `else` as OR and `then` as AND on this
  fragment, and complement initially relative to an explicit finite universe.
  Test successful returns of literal false and symbolic requests separately from
  lookup failure. Global complement works for finite tables and finite modifications of identity;
  first-order symbolic complement retains undecided exclusions as stopped work.
- Implement `unless` as domain complement and provide redundant `if` as the
  positive domain guard, equivalent to double `unless`. Cover guard-preserving
  input behavior, ordinary fallback, and complementary guarded branches for
  committed conditionals. Establish a terminating symbolic exclusion algorithm
  for the supported fragment before promising general guards.
- Provide an inspectable representation of composition and its normalized result.
- Compute exact domains and ranges for finite boolean cases, propagating matching
  constraints both forward and backward through composition.
- Reject ordinary definitions yielding empty. Implement `empty name` as an empty
  declaration and `empty name = expr` as a statically checked assertion of
  emptiness. Provide prelude `yes` and `no` with the appropriate declarations.
  Document `if` as an input-preserving existence test, including successful returns
  of false and `{}`. Explain why `yes` is global identity and contrast the useful
  unit-domain singleton `{ {} => {} }`, whose domain is only `{}`; see the
  [guard explanation](syntax-and-examples.md#positive-and-negative-domain-guards).
- Apply the checked-binding rule to independently named parameter solution spaces
  and let bindings. No valid assignment is a static error; `assert empty` checks
  absence without naming it, while `empty` names an empty relation value.
  Parameter/let declaration syntax remains undecided. Unsatisfiable rule-local branches disappear;
  surviving branches keep the enclosing relation nonempty. Test equality to the
  empty relation as a valid value, separately from absence of any satisfying value.
- Demonstrate functionality, overlapping cases, shadowed alternatives, and empty
  composition checks with explanations grounded in actual associations.
- Propagate constraint-based branch elimination into the final constructed
  relation. Omission and retained diagnostic records must be semantically
  indistinguishable. Optionally retain provenance and conflict explanations for
  programmer feedback, including witnesses/counterexamples where available.
  Compare lookup, association iteration, equality, guards, overlay, and further
  composition against a relation constructed without the eliminated branch.
- Evaluate the usability hypothesis behind outward domain refinement: can a
  programmer identify an unexpectedly missing branch by inspecting the composed
  relation, with and without explanatory provenance? Include examples where a
  partial match causes failure only at a later caller. Inspection must expose
  actual surviving behavior; explanations must not restore eliminated branches.
- In that same optional provenance pass, retain explanations for inconsistent
  variables and joint constraints, including originating refinements and conflict
  evidence. Show a concrete witness/counterexample when appropriate, or a
  contradiction/unsatisfiable core otherwise. Compare solving with provenance
  enabled and disabled: solution spaces, substitutions, branch elimination,
  equality, and static acceptance must be unchanged.
- Distinguish an analysis result of unknown or unsupported from a proof of empty
  or nonempty. Apply the provisional policy that undetermined required checks are
  errors, not warnings, and explain where analysis stopped. Keep this policy open
  to revision without treating an unproved property as established.

Completion criterion: the demo explains both successful compositions and static
errors without requiring separately declared value-classifying types.

### Equality and concordance demos

- The standalone `eq` demo returns the closed `yes` relation on successful repeated
  parameter matching. See [the executable example](../examples/equality-relation.exfol).
- Satisfy the active `pointwise-agreement` acceptance fixture and query tests:
  `agreeAt([f, g, x])` returns `yes` for agreeing single-valued outputs and fails
  when either lookup fails or the values differ. Rule-body calls remain planned.
- Extend this to the unsupplied-input `concordant` proposal: refine the joint solution
  space for its input and retain unrestricted, constrained, inconsistent, or
  unresolved results. Do not turn this into implicit universal quantification or
  reduce it to a Boolean existence test that loses the inferred constraints.
- Demonstrate restrictions to shared inputs and matching output alternatives.
  Neither common-domain agreement nor one equal output pair establishes equality
  of the original relations. Genuine relational equality remains a separate task.
- Preserve mandatory termination and residual obligations when refinement stops.
  See [the proposal and boundaries](requirements.md#concordance-proposal).

## 3a. Equality and output-emptiness assertions (first passes implemented)

Implemented: `assert left == right` compares stored representations, complete
alternative-set comparison, located mismatch diagnostics, CLI check mode, and
integration examples. Eager construction and alpha-normalization precede the
literal comparison. Bare assertions do not invoke semantic equality procedures.
See [support and limits](evaluation.md#equality-assertions).

- Preserve literal symbolic-expression comparison as the meaning of bare assert.
  Different representations fail without claiming different denotations.
- Extend diagnostic partial equality procedures separately. Each states its
  interpretation and returns true, false, or unprovable with useful explanations.
  The current library API supplies one conservative procedure and strict/permissive
  acceptance policies; structural
  differences alone must not be presented as semantic inequality by that API.
- Add source assertion forms selecting a diagnostic equality and a strict or
  permissive policy. Strict accepts only true; permissive also accepts unprovable
  but preserves that status and rejects false. Choose syntax separately.
- Keep failed lookup distinct from a returned empty relation, and do not select a
  favorable alternative or substitution to make a required check succeed.
- Keep equality of logical variable representations distinct from comparisons of
  their possible assignments. Extend semantic comparisons with joint residual
  constraints as those are implemented, preserving correlations.
- Diagnostic table comparison now retains unproven when differing tables contain
  symbolic relation keys or outputs. Regression cases cover nested keys, outputs
  and cofinite exceptions. Extend interpreted equality separately; ordinary key
  matching remains literal.
- Test representation differences between behaviorally equivalent symbolic
  relations, and test strict/permissive handling independently of bare assertions.
- Every mandatory procedure must terminate. Diagnostic metadata cannot change
  relation membership or equality of stored values.

Completion criterion for the bare-assert pass: source programs compare their
constructed values and symbolic representations directly in integration tests.
General semantic equality and diagnostic assertion syntax remain separate work.

## 3b. Add unbiased union and relational comprehensions

The [cloud-comprehension draft](proposals/cloud-comprehensions.md) unifies
scoped collection of multiple returns with relation generation. Its proposed
`collect head from { condition; ... }` form uses existing constraint-context
requirements and comprehension-local introductions; there is no `for` form.
`collect` and `from` are reserved. The initial Next parser, finite solver and
reusable quantified suspensions are implemented; see the
[capability record](agents/work/cloud-comprehensions.md) for tests and remaining
computed-key grouping, inverse and allocation support gaps. The user brought
this feature forward before further solver/evaluator expansions. All-satisfying-assignment semantics was selected by the user:
collect the head's image over all satisfying local assignments, not one witness
or merely the answers enumerated so far. Unrestricted/incomplete collections
remain symbolic; lack of an operational rule is not failure. Preserve completeness,
correlations, reverse-solving obligations and usable source reconstruction.

- Add set union of associations, without `else`'s input-domain precedence.
  Overlapping inputs retain all distinct outputs, so union need not preserve
  functionality. Deduplicate associations according to the supported equality
  rules. Choose concrete syntax and precedence before extending the parser.
- Design relational comprehension syntax for matching associations from source
  relations, imposing constraints, and constructing output associations. SQL-like
  `from`/`where`/`select` is a starting proposal, not an implemented grammar.
- Specify lexical scope for introduced variables, outer captures, and repeated
  variable occurrences. Preserve correlated assignments across source matches;
  avoid independent per-variable candidate sets.
- Demonstrate `then`, intersection, projection/rearrangement, and parallel
  composition as comprehensions. The historical SQL-style sketch below is an
  alternative to the linked proposal, not selected syntax. This schematic query
  denotes `f then g`:

  ```text
  from x => y in f
  from y => z in g
  select x => z
  ```

- Evaluate comprehensions into inspectable relations at compile time, with set
  semantics and the existing checked-empty-definition rules. Start with finite
  sources and supported symbolic constraints; establish terminating algorithms
  before expanding the accepted fragment.
- Investigate correlated existence/absence tests separately. Association
  difference tests absence of an entire pair, unlike `unless`, which tests domain
  absence. Do not assume unrestricted correlated negation is already supported.
- Add source examples, parser tests, highlighting, and semantic tests alongside
  each implemented syntax form. Keep SQL-style NULL, bags, ordering, numeric aggregates,
  and recursive queries outside this milestone. Scoped set collection is included;
  numeric aggregates remain outside it.

Completion criterion: examples distinguish union from overlay and construct the
listed derived operations through comprehensions, preserving correlations and
duplicate elimination. Required analysis terminates; syntax and support limits
are documented explicitly.

## 4. Normalize and optionally content-address definitions

- Add scope-preserving beta-reduction under association inputs and outputs,
  including the [nested-converse-shaped acceptance case](parity-sprint.md#scope-preserving-beta-reduction-acceptance).
  Preserve outer captures and inner binders; validate behavior and reusable source.
  This is post-parity unless a required parity case establishes a dependency.

- Define a terminating normalization procedure for the supported fragment,
  including alpha-equivalence and agreed relational laws.
- Separate canonical-definition equality from broader semantic equivalence;
  do not promise a decision procedure for arbitrary relation equivalence.
- Preserve `else` ordering and its domain exclusions during normalization.
- Implement the accepted [comparison stability protocol](normalization-contract.md):
  preserve equal/not-equal answers across compatible improvements for the same
  semantics and context; refine unproven without treating different residual
  forms as inequality. Keep comparison, normalization, and assertion acceptance
  separate. Add cross-version decisive-result regression cases and explicit
  strict/permissive policy checks. Canonical encoding/hash stability is a separate
  versioning concern, not implied by comparison stability.
- Consider content hashes of canonical definitions for sharing and storage, with
  human-readable names stored separately. Hashing is optional infrastructure,
  not a prerequisite for symbolic identity or a proof of behavioral equivalence.

Completion criterion: supported equivalent forms normalize consistently, and
different parameter spellings cannot affect their canonical identity.

## 4a. Add lexical scope, namespaces, and modules

- Support fresh module tags via declarations such as `Maybe { some = new; ... }`.
  Preserve practical uniqueness across modules and against other fresh declarations, and
  retain identity through aliases and ordinary imports. Prevent structural deduplication of
  distinct fresh declarations. Unchanged artifact reuse preserves identity;
  persistence across edited-source recompilation remains an explicit follow-up.
- Define lexical name resolution, shadowing, qualified names, exports, and imports.
  Implement the [sealed-context module policy](module-boundaries.md): fresh
  logical contexts at import and explicit re-export boundaries, including diamond
  dependency paths; preserved sharing within an instance; immutable refinements;
  independent explicit import instances; shared references/aliases; ordinary
  imports preserving nominal tag identity. Retain dependencies from exported
  relations to free variables so instance refinements specialize calls too.
- Implemented: `import new Alias from "path"` generative imports. Allocate
  fresh identities for local `new` declarations once per instance, consistently
  across private values, captures, and exports. Preserve dependency-owned tags
  unless those dependencies are explicitly instantiated generatively. Specify
  declaration ownership and stable instance identity under rechecking and caching.
  Test ordinary-import compatibility, generative separation, shared protocol-tag
  dependencies, and explicit constructor-aware bridges. Do not add literal labels
  or a second freshness primitive without a demonstrated need; see the
  [architectural guidelines](module-boundaries.md#architectural-guidelines).
- Implemented first pass: separate and incremental compilation using sealed dependency interfaces,
  without whole-program constraint collection. Importer refinements affect only
  its instances, never the compiled exporter. Specify interface serialization,
  dependency fingerprints, cache reuse/invalidation, and preservation of logical
  scope and nominal identities. Test clean/incremental equivalence, unchanged
  module reuse, relevant interface-change invalidation, and independent importer
  refinements. See the [compilation policy](module-boundaries.md#separate-and-incremental-compilation-ordinary-first-pass-implemented).
- Distinguish fresh tags, strings, relation values, and explicit binding references.
  Imported exported references retain their meaning without mandatory runtime
  parameter passing between modules.
- Design explicit lexical reference-capture syntax; avoid a value-level
  `symbol-of` that attempts to recover a binding from its value.
- Let builder parameters forward their supplied targets directly. For expressions
  that capture local bindings, specify environment capture or capture-avoiding
  substitution, preserving alpha-equivalence.
- Decide whether application targets identify bindings or canonical definitions;
  separate names for identical definitions need not imply identical bindings.
- Specify symbolic self-reference and module dependency handling without executing
  recursive definitions or compromising analyzer termination.

Completion criterion: examples cover renamed parameters, shadowed names, imported
targets, and escaping symbolic expressions; all retain lexical meaning and the
analyzer terminates. Syntax design can begin earlier, alongside the boolean core.

## 4b. Reusable inspection expressions (first-order pass complete)

Inspection must provide an expression a programmer can use to define the inspected
value. The first-order pass is implemented: attached `where` clauses, declaration
pre-restriction, closed-value rendering, and `source FILE EXPRESSION` for complete
joint solution spaces. All initial round-trip acceptance cases pass; tests also
cover declaration constraints, output constraints, strings and joint alternatives.

Structural equations use `=`, disequalities `!=`, and domain absence
`outside(relation, argument)`. Declaration clauses bind the declaration name to
the completed initializer's result; association clauses share the whole row's
local scope. `tag "UUID"` restores identity without allocation. Finite/cofinite
and guarded representations remain eager; diagnostics are not serialized. Stopped computations are emitted as computations,
never as successful values. See [the detailed contract](inspection-round-trip.md).

Source reconstruction now includes captures and explicit supporting lexical bindings.
Parameterized application must preserve the same invariant when implemented.

Requirements:

- Support pre-restricted variable declarations of the proposed form
  `x = free where ...`, using result-name references and the implemented
  structural constraint operators. Preserve joint constraints and the ordinary required-binding policy.
- Implement the accepted proposal 1: attached `where` clauses with implicit
  whole-association scope across input, output, and constraints. Include
  output-only and constraint-only parameters. Express identity exclusions as
  constrained associations. Keep operators and clause/result binding explicit; higher-order work must add
  capture encoding, and each mandatory constraint operation must terminate. See
  [the decision](inspection-round-trip.md).
- Render values as parsable expressions, with explicit supporting bindings when
  needed. Reconstruct the same relation behavior and joint solution space,
  preserving alternatives, alpha-equivalent binders, aliases, and nominal tags.
  Specify how existing fresh tags are referenced or restored without allocating
  different identities. Include necessary supporting bindings in the emitted
  reusable source; do not require manual reconstruction of missing context.
  Identity-preserving nominal encoding is an obligation, not an exception.
- Retain constraints on symbolic outputs with their complete binding scope.
  Printing only a specialized output must not erase its success conditions.
  Distinguish no outputs from returning `{}` or `[]`. Finite descriptions of
  symbolic associations must not enumerate an infinite concrete domain.
- Keep source locations, eliminated-branch explanations, and stopping diagnostics
  outside the reusable expression. A stopped computation is not a successful
  value; its reusable expression must preserve its undetermined meaning and must not implicitly execute symbolic recursion.
- Test inspection-to-parse-to-definition round trips for ground values, finite
  and cofinite relations, constrained parameters, sharing, and nominal references.
  State the supported equality/normalization used for each round-trip check;
  this does not require deciding arbitrary semantic equivalence.

Completion: value inspection supplies complete reusable source, including
higher-order results. Round-trip tests establish meaning preservation and stable
canonical scoped representation after one round trip: `N(v) ≅ v` and
`N(N(v)) = N(v)` for `N = read ∘ show`. Partial implementation fragments must be
identified explicitly; a stable serialization is not a complete semantic normal form.
General association traversal/transformation remains a related interface goal;
source rendering alone does not implement that API.

## 5. Explore nested relations and curry/uncurry

- Keep relations on pairs and relations returning relations distinguishable until
  their equality and observation rules are decided.
- Implement explicit experimental curry/uncurry conversions.
- Compare canonical flattening with lossless encodings that preserve the outer
  domain and, when needed, inner grouping identifiers.
- State and check round-trip laws, especially for `no` versus `{ "a" => no }`.
- Determine whether the chosen structure supports an adjunction; do not assume
  an invertible encoding alone establishes one.
- Add a higher-order finite adjunction-checking demo: supply a proposed left and
  right operation and finite ordered domains, then check the adjunction law over
  every admitted pair. Begin with direct relational image and its universal
  preimage under cloud inclusion, with an explicit input universe. Check vacuous
  success for inputs with no outputs. This is planned library/test work, not a
  primitive or a claim that general adjunctions are decidable.
- Retain deriving a curry-like operation from `uncurry` as a later higher-order
  synthesis use case. General converse would describe all preimages, including
  distinctions erased by uncurrying. A canonical representative or an adjoint
  requires additional representation/order constraints; do not choose one
  silently. See [the synthesis goal](relation-synthesis.md#future-higher-order-use-case-deriving-a-conversion).

Completion criterion: each conversion states what information it preserves and
whether it preserves intermediate lookup success.

## 6. Extend symbolic computation deliberately

- Keep `then` exclusively relational composition, with no implicit lifting of
  primitive values. Design any piping syntax separately. `this` is reserved for
  possible self-reference; define its lexical binding and symbolic execution
  semantics before adding any expression form. Open recursion remains a candidate,
  not a committed milestone: investigate whether object-style relation interfaces
  need it. If pursued, enforce checked or bounded expansion even through captures
  and higher-order application; branch-repeat detection is only an early-stop
  heuristic. Include the large-finite-domain feasibility concern and faithful
  residual continuations from [the discussion](open-questions.md#open-recursion-and-the-mandatory-termination-boundary).
- Use relations over the fixed built-in value categories for programmer-defined
  data families. Preserve finite inductive constructor encodings as well as
  candidate codata observation encodings; do not equate relation representation
  with coinductive semantics. See [data and codata](data-and-codata.md).
- Implement first-pass data sugar as visitor-accepting relations capturing tagged
  constructor payloads, with one fresh tag per constructor declaration. Test
  visitor dispatch, identity-visitor payload recovery, independent captures, and
  recursive fields kept as values. Define prospective codata sugar separately
  through observation selectors and explicit suspended successor requests; do
  not implement it as an unexplained converse of a constructor relation.
- Define explicit symbolic recursion schemes and the boundary between constructing
  an expression and asking the runtime to evaluate it.
- Support symbolic self-application requests, built as `selfExpr([p, ...])` in the syntax proposal,
  as ordinary matchable, consumable, transformable output values. Fix their syntax,
  self-reference binding, and argument-expression rules before implementation.
- Base recursive-relation definedness on the successful one-step output, not on
  termination of repeated evaluation. Demonstrate a relation returning a symbolic
  self-request forever while each step remains defined; keep evaluator divergence
  distinct from lookup failure and a returned empty relation.
- Explore parameterization across multiple associations only with explicit scope
  and justified distribution laws. Do not interpret binding implicitly as union
  over every possible value.
- Investigate restricted identities as descriptive domains, including the
  singleton domain of the preferred unit value `[]`, polymorphic definitions,
  and effects. Global identity's composition-unit role is a separate notion.
- Extend constraint solving with new data types, including experiments with
  inductive constructor structures and constraints over arbitrary depths. Record
  supported fragments and limits as experimental results. Finite structural
  matching and general inductive-domain reasoning are separate milestones; neither
  licenses recursive execution during analysis or a nonterminating solver.
- For every extension, revisit decidable lookup, symbolic enumeration, equality,
  and the guarantees available to static analysis.
- Prototype evaluator relations in Exfol, starting with explicit one-step
  transformations and a runtime driver. Identify which primitives are actually
  required rather than assuming evaluators cannot be self-hosted.
- Explore alternative concrete, partial, and abstract evaluators over the same
  symbolic expressions, documenting their policies, residual outputs, and any
  soundness guarantees. See the [evaluator design questions](open-questions.md#evaluators-as-relations-and-alternative-execution-semantics).

### Recognition and emission of explicit recursion schemes (planned)

Extend specialist evaluators to recognize supported recursive descriptions and
emit inspectable catamorphisms, paramorphisms, hylomorphisms and other justified
schemes over known finite data. These are candidate recognition targets, not a
requirement that every implementation support every scheme. A catamorphism may
encode primitive recursion by carrying original structure alongside results;
recognizing paramorphisms directly may avoid that reconstruction. Hylomorphisms
require justification that unfolding terminates, not merely a finite seed.

Separate recognition, sound scheme construction and execution. Preserve
nondeterministic alternatives, joint constraints and captures; no generic recursion
keyword or automatic execution is implied. Supported fragments and proof methods
may differ between family implementations. Refusal must follow the
[recursive-work boundary contract](spec/solver-and-evaluator-contract.md#refusal-of-recursive-evaluation).

Acceptance: construct and reconstruct a finite fold; retain branching accumulators;
recognize or symbolically retain a variadic cloud builder terminated by a fresh
symbol; resume a refused recursive request after useful refinement or an increased
explicit budget. Unsupported recognition must retain the original request rather
than invent a scheme, return an empty cloud or claim divergence. Include a handoff
case where the conservative evaluator refuses but its reconstructed residual can
be executed as unrestricted recursion by an explicitly selected general runtime
evaluator; retaining only the failed termination/recognition obligation is insufficient.

### Verified recursion solving and symbolic hangs (planned)

Accepted specialist ambition: normalize symbolic recursive descriptions into
ordinary relations where finite completion can be established, and recognize
selected nonproductive recurrences as ordinary symbolic results. This is not
implemented by the current bounded reducer. The
[execution-driver plan](proposals/execution-drivers.md) records the selected
behavior, and the [literature review](proposals/observable-divergence-literature.md)
distinguishes relevant precedents from the additional Exfol proof obligations.
It does not establish universal divergence detection or change the language-family
specification's allowance for different semantic profiles.

1. **Define the first recognition contract.** Specify a named interpreter/evaluator,
   its relevant request state and logical context, a finite recognition rule,
   and stable symbolic result construction. Begin with supported nonproductive
   demand cycles: bounded unfolding can expose a recurring dependency that a
   finite certificate describes. Repeated syntax alone is insufficient. Identify
   the affected path or remainder, productive steps, alternatives and the
   interpretation under which the recurrence is certified. Return an ordinary
   symbolic self-reference/certificate to the core; internal closure or graph
   reasoning does not require recursive unification values or an occurs-check
   exception.
2. **Verify at production and reuse checked evidence.** The solver immediately
   submits a generated certificate to the verifier. A successful check populates
   a trusted cache keyed by the complete claim, relevant assumptions,
   interpretation/version and certificate. Consumers may reuse it only when
   those assumptions match or a justified transport applies. Preserve aliases,
   correlations and import freshening. Invalid or unresolved evidence cannot
   discharge obligations or authorize transformations. Ordinary proof data may
   be constructed or modified by programmers; issuer tags do not authenticate it.
3. **Materialize finite closure selectively.** Use incremental unfolding,
   simplification and duplicate elimination to obtain an ordinary completed
   relation when exhaustion/fixed-point completion is established. Never require
   full transitive closure in every case: it may be infinitary. Finite work so
   far is not proof of a finite closure. On a justified stop, retain known
   associations and the exact scoped, correlated symbolic remainder, including
   possible overlap. Mandatory execution remains terminating; an explicitly
   unrestricted policy may continue without that guarantee.
4. **Return hangs as ordinary symbolic values.** Preserve proof method, divergence
   kind, computation/context, identity and semantic provenance through matching,
   transformation, literal comparison and canonical reconstruction. A hang is
   not an exception, a universal bottom atom, or implicit branch failure. Normal
   matching can nevertheless fail on an unhandled hang, and constraints can
   observe that failure. No special propagation rule makes `eq` hang on already
   returned symbolic operands. Diagnostics may flag a recognized hang; an
   intentionality annotation may suppress diagnostics without changing meaning.
5. **Broaden supported cases over time.** Add further proof techniques and
   contracted detection classes, potentially including changing-state/non-looping
   recurrences. Expand the verifier alongside each class. Exact observable
   recognition behavior, overlapping-proof selection and semantic provenance
   are part of the selected contract; extension requires a profile/detector
   revision or an observational compatibility argument. Certificate validity
   does not alone authorize changing the hang values a program receives.

Acceptance includes direct/mutual request recurrence; productive recursion;
terminating finite closures; preserved symbolic remainders; known answers beside
nonproductive paths; unreachable hung outputs; unresolved keys; ordinary
handling, equality and failed matching of hang values; forged/modified evidence;
verification cache reuse and assumption mismatch; import refresh; refinement-order
invariance; overlapping detectors; and semantic plus canonical source round trips.
Each mandatory detector needs a termination argument and each certificate class
a soundness/checking argument. Resource exhaustion is never a hang certificate.
Incomplete coverage of divergence is deliberate; unsupported required cases remain
visible acceptance gaps until their recognition class is implemented.

Completion criterion: extensions document their semantic and analysis boundaries
without weakening the boolean core's established guarantees implicitly.

## Bounded agent integration before unrestricted execution

After faithful reusable suspensions and joint constraint handoffs are reliable,
begin a small optional agent-assisted synthesis experiment before implementing
the unrestricted evaluator. Prefer practical symbolic synthesis; delegate only
unresolved work through explicit selection. Compilation and ordinary evaluation
must remain independent of an LLM. See the
[accepted workflow and testing plan](proposals/agent-assisted-synthesis.md).

- Define a closed symbolic problem handoff and bounded proposal/checking tools.
  Start with finite relation synthesis or a small expression hole. Keep unchecked
  candidates, verified solutions and remaining obligations distinct.
- Expose savepoints with context-qualified evidence. Preserve the agent's useful
  exploration history through rollback without leaking discarded assumptions into
  the restored logical context. Budget exhaustion returns unresolved work.
- Add reviewable source edits for equivalent evaluated replacements and, separately,
  explicit selection/insertion of one verified solution. Preserve capture,
  constraints, specialist contracts and canonical reconstruction.
- Consider an editor agent panel that can author initial source and invoke the
  same tools. Leave reuse/fork/fresh-context delegation strategy open, potentially
  agent-selected within authorized budgets. Context inheritance grants no logical
  assumptions or verification authority; explicit authoring is separate from
  automatic evaluation and its refusal-triggered delegation boundary.
- Use deterministic proposal backends in routine tests. Initial DeepSeek testing
  will use a user-supplied key when ready, through a separately invoked, budgeted
  live adapter. No routine test, CI job or normal build may require paid API calls
  or credentials. No live integration is implemented by this documentation task.

## Memory management research before unrestricted execution

Discuss and settle the following contracts before proceeding to the unrestricted
evaluator and its code emitter. These are research/design prerequisites, not a
selected collector implementation or a promise of bounded memory. See the
[recorded memory-management direction](memory-management.md).

1. **Roots, captures and backend references.** Define what running computations,
   suspensions, exports, alternatives and driver state retain. Specify complete
   dependency capture/projection across sealing and resumption. Determine the
   reference/root convention needed by the chosen generated-code target and its
   foreign-call boundary; using a managed target remains an option.
2. **Branch and transaction lifecycles.** Define when contexts, continuations,
   alternatives, caches and savepoints can be released. Preserve rollback floors,
   joint constraints, live effect occurrence identity and no-replay guarantees.
   Keep deterministic external-resource cleanup separate from heap collection.
3. **Space acceptance and measurements.** Establish workload-based retention
   tests for long tail-running computations, repeated failed branches, repeated
   suspend/resume and extracting small outputs from large modules. Include
   abandoned/cancelled transactions and retained shared captures. Measure live
   storage separately from total allocation and reserved process memory; do not
   treat intentionally retained alternatives as garbage or promise constant space
   for arbitrary unrestricted execution. Determine budgets and regression
   thresholds from measurements, rather than fixing a collector prematurely.

Automatic collection and immutable sharing are the initial direction. Assess
systems applications against end-to-end latency and resource needs; a
low-latency collector alone does not establish hard real-time suitability.
Programmer-visible ownership/substructural features remain outside the roadmap.

## Compact representation is now a semantic design dependency

The [relational-foundation investigation](relational-foundations.md) makes compact,
reconstructible descriptions necessary before large finite arithmetic relations.
A bit array bounds the size of a word value; it does not bound the expanded table
of a word operation. Specify compact composition, observation, canonical literal
comparison and round trips before relying on those operations. General semantic
equality is not a prerequisite, and difference lists/zippers alone do not solve
join expansion or symbolic reconstruction.

The implemented first pass still constructs `then` and `else` eagerly. Revising
that policy requires an explicit representation milestone with reference tests;
it is not an already implemented optimization. Preserve relational meaning and
overlay precedence. Keep enumeration distinct from materialization and ensure
mandatory analysis never requires exhaustive traversal of enormous finite domains.

Storage reuse remains an independent optimization justified by absence of
observable aliasing, including nested sharing and captures. Programmer-visible
ownership mechanisms remain outside the roadmap.

## Discussion backlog: use-case driven only

Programmer-defined rewrite rules are not a scheduled feature or implementation
milestone. Revisit their design only after a concrete motivating use case appears.
The discussion must distinguish transformations, justified equality rules, and
new semantic axioms, and address soundness as well as termination. See
[the backlog discussion](open-questions.md#discussion-backlog-programmer-defined-rewrite-rules).

## Starting references

- [Unison's content-addressed definitions](https://www.unison-lang.org/docs/tour/_big-technical-idea/):
  positional variable references and names separate from definition identity.
- [Harper, abstract binding trees](https://www.cs.cmu.edu/~rwh/pfpl/abbrev.pdf):
  binding structure and alpha-equivalence.
- [Open design questions](open-questions.md): identity, parameters, nested relations,
  and relevant database literature.

See [reusable stopped computations](residual-source.md): a refusal must expose
ordinary reconstructible source with saved operands, scope, constraints and
resolved effects. Single residuals and per-alternative output are implemented;
a single expression combining mixed completed/stopped alternatives remains open.

### Demonstration: finite relation template inference

The [encoding example](../examples/relation-synthesis.exfol) infers four output
holes from successor preservation and one observation. Tests retain all four
rotations before the observation and reject contradictory clues. This uses the
existing solver, not general synthesis from calls on an unknown target. See
[the capability and limits](relation-synthesis.md). Future general synthesis uses
[constrained symbolic remainders](relation-synthesis.md#accepted-direction-constrained-symbolic-remainders),
retaining unspecified subsets rather than enumerating completions. This records
the approach without adding a milestone or claiming backward composition solving
is implemented.

### Deferred: Git-based playground updates

Set up a canonical Git remote and a repository-driven update workflow so the
hosted playground can obtain new examples and evaluator builds without a manual
source upload for each change. This is requested future work; do not configure
a remote, polling, or deployment automation in the current publication task.
Decide whether example-only updates can be fetched directly or whether a build
and deployment pipeline should update the whole Site. Evaluator changes must
still build the shared Haskell WebAssembly engine and pass the browser tests;
keep example syntax compatible with the deployed evaluator version. Preserve
existing Site access controls and keep credentials out of browser code.

## Future relation library

Fixed-arity fan-out/product are implemented as ordinary higher-order examples with
tests ([relational wiring](../examples/relational-wiring.exfol)). Generalized
fan-out, finite map and folds belong in a later library over inductive data and
explicit recursion schemes, rather than new primitive combining forms.

## Effects and self-hosting direction

[Explicit requests and selected handlers](effects-and-self-hosting.md) are the
accepted effects architecture. Start later with simulated state, then text I/O;
stream transformers and higher-level handlers belong in libraries. Self-hosting
is eventual work over a small runtime, with independently specified host
accelerators. No effects implementation is added to the immediate induction work.

## Arithmetic and string operations backlog

Current prototype parity remains the immediate priority; symbolic algebra does
not expand its acceptance requirements. When arithmetic work begins, follow the
[numeric implementation direction](spec/numeric-symbolic-layer.md#direction-for-future-arithmetic-implementation):
start with supported forward reductions and faithful constrained symbolic
preimages, without requiring complete inversion or enumerating inverse spaces.

Specify concrete operations independently of host callbacks, including integer
bounds/overflow, division, string indexing units and failure domains. Keep their
symbolic representations inspectable and reconstructible. Concrete evaluation
can precede inverse/unknown-operand solving; missing solver rules retain symbolic
work. Host implementations should be replaceable by later Exfol library code or
runtime primitives with the same specified semantics. This is not an immediate
priority ahead of inductive data.

## Critical path after the foundation discussion

Use the current generic structural-reduction slice and module artifacts as the
working baseline. Resolve compact representation questions through small words
and source round trips alongside the next arithmetic experiments. It may
require revisiting eager construction and canonicalization, so committing to data
syntax or removing primitive kinds first would create avoidable rework. Keep the
current multi-kind implementation as a reference and possible intermediate
language rather than scheduling a wholesale rewrite.

Full symbolic algebra, IEEE arithmetic, fixed-point families and unrestricted
entry-point execution follow a successful representation experiment. They are not
prerequisites for Unicode scalar validation. Modules/prelude identity become a
migration dependency, but a full module system need not block reference examples.
Interpreters describe reductions; evaluator policies govern execution and its
termination guarantee. This terminology applies to future work below; existing
API/module names remain unchanged.

## Prototype completion and next-version boundary

Keep the existing kind system in this prototype. The next version retains primitive atoms distinct from relations. Relational
encodings and specialized representations remain experiments; eliminating all
primitive semantic kinds is no longer a migration objective.

List/tree structural reduction and ordinary separately compiled module artifacts
are implemented in their initial fragments. Complete library-defined operator inference next, then basic arithmetic and
Unicode string processing; richer decrease proofs and collection remain follow-ups. Compact bit encodings remain targeted experiments
alongside these features, not a demand to migrate every primitive now. Require
cross-feature reconstruction and a combined program before starting semantic
replacement. Full algebra solving, floating point and unrestricted execution are
not prototype exit requirements. See the [exit criteria](relational-foundations.md#version-boundary-and-prototype-exit-criteria).

Use those results to specify the next core and retain this implementation as a
reference. Extracting elaboration/artifact boundaries may begin earlier to support
modules; the relational-foundation checkpoint above informs the next version
rather than replacing the prototype kind system in place.

## Compact representation experiment (next-version input)

Keep small bit-level relational reference definitions and compact inspection as
experiments alongside basic arithmetic. Specify bootstrap bits, finite structure
and nominal interfaces before migrating any primitive kinds. Use the present
multi-kind evaluator as a reference/candidate specialized IR. Data sugar should
follow these results rather than lock in the next version's representation early.

## Priority 8: infer library-defined relation operators

This milestone follows ordinary sealed modules and precedes the arithmetic/string
prototype experiments. [Higher-order composition and guarded overlay](library-operators.md)
have active exhaustive comparison tests. Keep both primitives until parity is
established; this milestone does not change literal equality or permit unbounded
normalization.

Finite cloud-domain inference also has an active acceptance example: the
wolf/goat/cabbage `outcomes` relation must infer its eight subset inputs from the
guard and materialize the full table. Concrete lookup and reconstruction already
pass; exhaustive materialization remains failing. See the
[acceptance details](parity-sprint.md#finite-cloud-domain-inference-acceptance).
Do not implement this through special treatment of the example's names or replace
an unresolved domain with the finite witnesses discovered so far.

### 8a. Explicit-table composition

Infer composed associations from the library body `x => g(f(x))` when both
operands are known finite tables. Use application structure, not a distinguished
builder name, to join intermediate values. Match primitive construction, including
empty results, duplicate-path elimination, multivalued outputs and relation-valued
keys/outputs. Pass both the finite lookup and materialization properties.

“Explicit-table” describes the representation of the operands, not the cardinality
of every result covered later. Symbolic rules can have infinite domains while
remaining finite descriptions; narrowing such a rule can also yield a finite table.

### 8b. Scoped parameterized absence guards

Retain an enclosing relation parameter in an absence guard and specialize it when
its value becomes available. Preserve local/captured scope across substitution,
freshening, constraints, serialization and module boundaries. Undecided absence
must remain a faithful symbolic condition, not authorize fallthrough. Do not
silently accept invalid nonrelation operands.

### 8c. Explicit-table overlay

Materialize the proposed library overlay for known finite operands. Match the
primitive's left-domain precedence, including multivalued left outputs and a
successful returned empty relation. Pass finite lookup and materialization tests;
absence of a left output is distinct from a left output whose value is empty.
Stages 8a–8c establish explicit finite-table parity.

### 8d. Existing symbolic-fragment parity

Extend both definitions through the current primitives' supported cofinite,
structural symbolic and guarded cases. Include identity, exclusions, captures,
caller refinements and symbolic rules narrowed to finite results, for example
`{?x=>[?x,?x]} then {[3,3]=>9}` yielding `{3=>9}`. Extend round-trip and module
transfer coverage and check construction as well as lookup behavior.

Full parity here means parity with the primitives' existing supported fragment:
materialize where they materialize, and preserve equivalent constraints and
reusable symbolic work where they cannot finish. It does not require solving
arbitrary higher-order computations or proving general semantic equality.
Termination and faithful refusal are obligations in every stage, not a separate
stage requiring greater expressive power. Document decreasing measures or finite
work bounds for every new analysis rule.

Completion: the library definitions satisfy the comparison properties throughout
the agreed primitive fragment, preserve scope/correlations/effects and reusable
inspection, and retain the mandatory termination guarantee. Only then assess
prelude definitions, infix sugar and transparent acceleration as replacements for
primitive operator semantics. Required acceptance cases remain active failures
until their functionality is implemented.

### Module build-driver progress

`compile` now recursively builds imports naming `.exfol` source files and writes
adjacent sealed artifacts; explicit artifact imports remain source-independent.
Canonical-path cycle detection and per-build memoization bound traversal. Cache
keys use exact source/selected exports and sealed dependency interfaces, excluding
dependency build provenance. Integration tests cover diamonds, changed and
unchanged dependents, clean builds, symlinks, failed rebuilds and source protection.
Generative imports now carry declaration-ownership metadata and use explicit
`import new Alias from "path"` syntax. Native and browser tests cover consistent
replacement through nested values and constraints, dependency preservation,
legacy artifact rejection, collisions, and cached instance identity.

### Prototype scope-relative inspection decision

Reconstruction may assume the scope where a value was inspected, potentially as
the default for next-version interactive tooling as well. Whether inspection also
performs durable serialization or that belongs to a separate interface remains
deferred until versioning/serialization are designed. Use existing
qualified nominal bindings rather than requiring portable UUID literals. The
current renderer's raw identity syntax remains legacy implementation work; this
does not weaken preservation of nominal identity, sharing or constraints within
the same scope. Durable cross-version data/program serialization and versioning
are [backlogged](open-questions.md#durable-serialization-and-versioning-backlog),
not gates on module or solver milestones. Stable declaration identity across
edited-source rebuilds is part of that future policy, not unfinished basic imports.


### Literal representation decision

Literals remain opaque atoms. Module synthesis and materialization need no
support for implicit literal modules or their erasure. Explicit parameterized
module wrappers are an optional standard-library pattern; see the
[decision and illustrative interface](proposals/literal-modules.md). This adds no
work to the parity sprint.

## Future library projects: dataflow and weighted sampling

These are application experiments after current parity work, not new primitive
requirements or a claim that the present implementation can execute them fully.
Implement their transformations in Exfol, reporting missing general capabilities
rather than supplying application-specific host implementations.

- **Finite reactive dataflow:** begin with a small Rx-style event-processing graph:
  extract text from simulated input events, filter empty text and construct display
  update requests. Use explicit event identities or sequence positions so repeated
  identical events remain distinct under cloud set semantics. Express graph steps
  as relations over configurations; use a supported fueled driver, preserving
  branch correlations and reusable suspensions. Test branching, filtering,
  stop/reconstruct/resume equivalence and speculative sibling isolation. A later
  selected UI driver may consume updates and supply live events. Defer clocks,
  feedback cycles, cancellation and backpressure until the finite foundation works.
- **Weighted/non-uniform sampling:** explore a random-fu-style library of inspectable
  distribution descriptions and relational transformations, interpreted by an
  explicitly selected driver. Preserve weights or multiplicities as data: a cloud's
  set semantics does not encode probability by repeated equal members. Specify
  entropy requests, branching and observation/replay policy before claiming a
  sampling interpreter; pure solving does not draw random samples implicitly.

Both projects explore user-defined interpreters assembled from existing symbolic
protocols. Associations express transition direction; explicit drivers specify
strategy. They do not add implicit execution or expose private evaluator state.

## Application semantics checkpoint before workflow builders

The user selected non-strict default application on 2026-12-22, alongside the
`any`/`all` redesign and removal of callable clouds. The decision is settled;
its implementation and detailed matching/reversal rules remain pending. Exercise
recovery, correlated alternatives, symbolic programs and time/space to reusable
extensions when implementing it. Keep the current strict prototype behavior until
the coordinated migration; do not maintain two speculative engines. Workflow
builders remain planned. See [the decision and retained alternatives](spec/application-and-construction.md#pipeline-decision-and-alternatives).

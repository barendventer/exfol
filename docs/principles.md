# Core policies and principles

Read this with [requirements](requirements.md) before semantic changes. This is
the review entry point for cross-cutting invariants, not a replacement for the
specification or implementation support boundaries. Planned capabilities must
remain clearly distinguished from implemented ones.

- **Preserve meaning before optimizing.** Favor correctness and enforced invariants
  over shortcuts. A valid program must not be rejected because the analyzer cannot
  finish a proof; retain sound unresolved work. Explicit checks may separately
  report an unproved obligation.
- **Mandatory analysis terminates.** Every solver extension needs a termination
  argument. Resource limits and refusal do not prove absence. See
  [requirements](requirements.md) and [residual results](residual-results.md).
- **Invocations may impose hard resource limits.** Tools and runtime drivers must
  support invocation-specified resource containment, including memory and time
  limits and cancellation, as applicable to their host. This is separate from
  mandatory analyzer termination: a terminating computation can still be too
  expensive. Host process limits may enforce containment independently of the
  evaluator. A hard kill need not yield a checkpoint; report resource exhaustion
  or interruption, never semantic absence or proof of divergence. Preserve
  reusable stopped work when a cooperative stop supports it. The current Haskell
  test containment is documented in [development](development.md#test-resource-limits);
  it is not a claim that every tool or driver already exposes these controls.
- **Values remain closed under association.** Any admitted value may occur on
  either side. Primitive atoms remain distinct from relations; a representation
  convenience must not silently change their operations or equality.
- **Core reductions are not opaque symbolic syntax.** Association application and
  capture-safe substitution belong to core relational computation. Unfinished
  core matching/unification retains obligations rather than deriving inequality
  from inability to reduce. Specialist descriptions, including induction and
  recursion, remain literal data until explicitly interpreted. The accepted
  [core reduction and replacement direction](core-reduction-and-replacement.md)
  distinguishes this requirement from current implementation gaps.
  Sound materialization is always permitted, including during comparison and in
  association keys; resource refusal or refinement-driven deferral must not become
  a policy prohibition. Canonical relation equality targets extensional set
  representations: redundant associations cannot create inequality. Symbolic
  joint contexts may establish equality; unfinished comparison suspends.
- **Relations are data, not black boxes.** Functions and relations can be
  inspected, passed as inputs, returned, constrained and transformed within Exfol.
  A callable implementation or optimization must preserve that data interface.
  Modules are values too: they may be inputs and outputs of callable relations,
  transformed and subjects of solving, subject to their sealing and import
  contracts. This is not a claim that the current solver completes arbitrary
  higher-order or module synthesis; unresolved possibilities remain symbolic.
- **Cloud accumulation never silently selects a winner.** Clouds retain set
  semantics, including many-to-many associations. Explicit constraints and
  expressions perform selection. Property annotations may diagnose or reject a
  failed contract and request meaning-preserving processing; they do not discard
  alternatives to make the contract hold. Intentional export overlap may be
  acknowledged by diagnostic annotation, without changing exports or scope.
- **Infinite intensions have symbolic extensions.** A finite symbolic
  representation may describe an infinite domain or computation. Preserve that
  representation as inspectable data rather than requiring infinite enumeration
  or materialization. “Extension” here means the explicit symbolic data, not a
  completed enumeration of every denoted association. This does not identify
  productive generation, nonproductive divergence and unresolved work.
- **Logical uncertainty and alternatives are expressible data.** Logical variables
  and their joint constraints can survive in returned values, rather than being
  confined to internal solver state. Clouds make alternatives first-class:
  `{}` is an empty cloud value, while `...{}` produces no alternatives. Multiple
  returns participate in expressions and associations; collecting them as one
  value and precipitating that cloud remain distinct operations. Preserve shared
  variables and correlations when representing alternatives, not just each
  individual result independently.
- **Inspection is usable source.** Reconstruction preserves meaning in the
  extraction scope, and a second round trip preserves canonical representation.
  Preserve alternatives, constraints, correlation, captures, sharing and nominal
  identity. Parsing alone and printer idempotence alone are insufficient. See
  [inspection round trips](inspection-round-trip.md).
- **Sealed exports have reusable representations.** At module boundaries, sealed
  bindings include the symbolic context needed to reconstruct their meaning,
  including constrained variables and stopped work. No hidden live solver state
  may be necessary to understand the exported artifact. Serialization may depend
  on the specified extraction scope and nominal dependencies; this is not yet a
  promise of a standalone, cross-version archive. Expression syntax can be
  serialized as syntax, but an open expression alone does not serialize the
  meaning of its environment. Preserve that distinction when claiming that
  “every expression is serializable.”
- **Keep semantic distinctions explicit.** A lexical binding name is not an
  arbitrary string key. A lookup path is not necessarily a qualified name, nor
  necessarily a unique reference. Diagnostics are not semantic data; witnesses
  are not solution spaces; pending work is neither success nor absence. When a
  shared representation erases a distinction, document and enforce the invariant
  at its boundary, or use separate constructors. Never infer an invariant merely
  from the examples currently exercising the representation.
- **Refinement preserves dependencies and alternatives.** Eliminate dependent
  contributions without discarding unrelated ones. Preserve shared logical
  contexts and refresh them at import boundaries as specified. See
  [binding inference](binding-inference.md) and
  [module boundaries](module-boundaries.md).
  Constraint ownership may be internal bookkeeping, but every surviving
  dependency must be expressible through ordinary scopes, sharing and constraints
  in the reconstructed artifact. No private ownership identity may be required
  to recover its meaning. Once a condition is proved refuted, its dependent
  contributions may be erased without retaining their ownership; independent
  contributions and shared uses must survive. Unresolved conditions cannot be
  erased this way. Why-not provenance is separate from the semantic artifact.
- **Suspended work remains refinable.** Suspension stops progress, not constraint
  propagation. Within one module or expression context, pending work stays linked
  to its shared variables, joint restrictions and dependent uses. Information
  established by that work must be semantic context, not merely a diagnostic.
  Later refinements may enable resumption, simplify the obligation or prove a
  dependent branch impossible; independent alternatives must survive. A solver
  must reconsider affected work when its supported rules can use new information,
  within its resource budget, rather than blindly forwarding a stale suspension.
  This is not a requirement to retry unchanged work indefinitely. At a boundary,
  reify the updated obligation and shared context as reusable source; preserve
  established identities and never replay completed allocations or external effects.
- **Sealing closes a world; import refreshes it.** A sealed module carries a
  closed symbolic description of its surviving values, variables, constraints
  and suspended work. It can be serialized relative to its required nominal
  scope; durable cross-version identity is a separate deferred concern. Further
  refinement operates on a refreshed imported context, not the sealed artifact
  or another importer's variables. One may view import as thawing exported
  symbolic variables into new logical variables. Refresh the whole context
  together to retain its internal sharing and correlations. Ordinary imports
  preserve established nominal symbols; logical refresh is not generative symbol
  instantiation. See [module boundaries](module-boundaries.md).
- **Refinement is monotone and its discovery order is nonsemantic.** Additional
  constraints narrow the joint solution space; they do not reopen eliminated
  possibilities. A later refinement may refute an earlier dependent use or
  provide information needed to resume and materialize it. Earlier provisional
  results must not freeze a variable's meaning. For the same constraints and
  identities, discovery order must preserve the same solution-space meaning.
  This does not require identical search order, intermediate output, residual
  syntax or proof power under a finite budget. Separate import instances begin
  independent refinement contexts; they are not expansions of the original one.
  Specialized symbolic evaluators for recursion, algebra or other protocols obey
  the same rule: they may retain or narrow existing logical solution spaces,
  never broaden them or discard restrictions. Introducing fresh variables or
  transforming a representation must preserve the constraints and correlations
  on existing variables. A more permissive execution policy does not relax this
  refinement contract.
  The core supplies each specialized evaluator's root context. That root is its
  rollback floor: local checkpoints may discard speculative child refinements,
  but cannot undo constraints, identities or correlations established by the
  caller. Nested delegation obeys the same boundary.
- **Reify boundaries instead of breaking relational reasoning.** Work the core
  cannot soundly complete remains a scoped, constrained residual for
  later refinement or another evaluator. Do not introduce execution mechanisms
  that invalidate relational use, or categorically forbid backward solving
  because a computation may lose information. A many-to-one operation has a
  possibly multivalued converse, not an inherently invalid backward use. Retain
  unresolved obligations and unconstrained remainders rather than inventing a
  unique inverse, a minimal solution, success or failure. Sound cases may be
  solved incrementally; unsupported cases remain acceptance gaps, even when their
  symbolic representation is faithful. See [relation synthesis](relation-synthesis.md).
- **Internal engine state does not cross component boundaries.** When control
  leaves a solver or evaluator, unfinished semantic work is reified as a
  suspension containing its continuation, scope, joint constraints, correlations
  and established identities. Consumers must not depend on that engine's private
  substitutions, worklists, caches or host closures to understand or continue the
  work. An internal checkpoint is an implementation aid, not a substitute for
  this semantic representation. Diagnostics remain separate. This rule applies
  to specialized evaluator delegation as well as module and tooling boundaries;
  a returned constrained value need not be labelled stopped merely because it
  contains unresolved variables.
  This is a boundary contract, not a fixed pipeline order: solvers may request
  further evaluation and evaluators may request solving. Each handoff carries
  semantic conditions and obligations, including reified unfinished work, rather
  than inferring them from the shape of the original source tree. In particular,
  conditions on a returned value remain distinct from independently required
  matching obligations through reduction, captures and neutral wrappers.
  Transactions with nested savepoints are an expected implementation pattern for
  branching solvers and evaluators. Forked speculative contexts can be discarded
  without changing sibling branches or rolling back past the caller-provided
  root. Preserve established identities and observations; never replay committed
  external effects. Savepoints remain internal, while an unfinished branch that
  crosses a boundary must carry its meaning as reified data.
- **Contradictions have no distinct semantic value.** Exfol represents positive
  values and contingent terms whose possibilities are constrained or whose work
  remains unresolved. Negated constraints may describe those possibilities; they
  do not introduce a first-class negative answer or contradiction value. A proved
  inconsistent contribution has no alternatives: it is equivalent to `...{}`
  where used. Its cause cannot be recovered from that empty semantic result.
  Preserve explanations separately as why-not provenance when diagnostics need
  them; provenance must not change emptiness, equality, refinement or branch
  elimination. The ordinary empty cloud `{}` remains a value, distinct from
  precipitating it to produce no values. An unresolved obligation is contingent,
  not a proved contradiction. Diagnostic retention and module-boundary policy
  must not alter these semantics.
- **Evaluation does not realize external effects.** Effects remain request data
  until a selected driver executes them. Traversal order must not become an
  accidental I/O contract. Reconstruction must not replay nominal allocation.
- **Discover language limitations honestly.** Implement application logic in
  Exfol, not an application-specific host substitute. Required unsupported cases
  remain acceptance gaps. See [agent responsibilities](agent-workflow.md).

**Quotation is not suspension.** Quotations and explicitly constructed expression data are first-class values: programs may match and transform their structure. Residuals are evaluator-level descriptions of unfinished work, not first-class Exfol values. Components and external tools may inspect, transfer, refine and resume residuals while preserving their meaning; ordinary Exfol programs must not match, compare, quote as data, or branch on residual structure or the fact of suspension. Dependent computations retain their unresolved obligations; independent work may proceed. Compatible improvements in evaluator capability may resolve more work but must not change previously justified semantic results. Constrained free variables are ordinary underspecified values, not residuals. Reconstructible source for a residual denotes the pending computation, not a quotation of it.

For a change that relies on a new assumption or narrows a representation, record
the invariant, why it holds, how it is enforced, and what happens when it does not
hold. Put enduring contracts beside the code and in the relevant documentation;
use work records for active assignments and Git for superseded reasoning. An
unjustified shortcut is not an accepted design decision.

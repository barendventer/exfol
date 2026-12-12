# Recommended implementation architecture

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

A language-family implementation should separate parsing, solving, core evaluation
and program execution sufficiently that tools can reuse them. These are recommended
implementation components, not required source-language module declarations or a
mandated runtime representation. Implementations may combine phases or specialize
them while preserving the selected language profile's observable semantics.

## Components and responsibilities

| Component | Responsibility |
| --- | --- |
| Parser | Turn source into syntax with source locations and useful syntax diagnostics |
| Resolution and elaboration | Resolve lexical names and project dependencies, establish binders and module boundaries, and elaborate surface forms |
| Solver | Accumulate and refine joint constraints, preserving correlations and distinguishing proved facts from unresolved obligations |
| Core evaluator | Perform supported reductions and relation construction under the profile's terminating analysis/evaluation policy; retain reusable symbolic work when it stops |
| Code generator | Translate accepted or residual program representations to a chosen executable target |
| Dynamic evaluator | Execute accepted or residual representations directly under an explicitly selected runtime policy |
| Analysis and probing interfaces | Expose inspectable definitions, constraint contexts, outcomes and diagnostic provenance for tools |

A system may provide a code generator, a dynamic evaluator, or both. A runtime may
reuse the core evaluator's machinery, but permitting further execution does not
silently relax mandatory analysis guarantees. A combined implementation need not
make each conceptual component a separate process or pass.

The parser need not solve constraints. Solving and evaluation may exchange results
incrementally rather than occur once in a rigid pipeline. Resolution may load
sealed dependencies, but must not reopen their refinement scopes. Code generation
must preserve joint logical identities, nominal identities and residual-expression
meaning rather than treating unresolved work as failed branches.

## Execution policies and interpreter relations

An interpreter remains relation data describing interpretation or reduction. An
evaluator is the mechanism and policy that executes those relations or recognizes
blessed symbolic expressions. Neither code generation nor a host's dynamic
execution facility is itself an interpreter relation merely because it executes
one. See [relational foundations](../relational-foundations.md#interpreters-versus-evaluators).

Core reasoning and mandatory analysis terminate. A runtime may offer stronger,
fueled or potentially nonterminating execution under an explicit language-profile
or entry-point policy. A runtime result is not automatically a certificate that
an obligation required by static checking has been proved.

## Analysis and probing for developer tools

Language servers, REPLs, editors and debugger-like tools should reuse the same
syntax, resolution, constraint and evaluation semantics as batch compilation.
Useful interfaces include:

- Parse and resolve incomplete editing snapshots, reporting source locations and
  lexical scope without presenting provisional results as checked programs.
- Inspect bindings, relation alternatives, shared variables, retained constraints,
  module instances and nominal provenance.
- Probe a lookup or specialization in an immutable snapshot, supplying concrete
  or symbolic arguments and retaining correlated outcomes.
- Distinguish successful constrained results, proved failure, pending computation
  and proved divergence where the selected semantics represents it.
- Explain proved branch elimination or contradiction using provenance kept outside
  semantic values. Failure to prove an obligation is not a counterexample.
- Return reconstructible expressions for inspected values and stopped work,
  preserving scope, sharing, resolved effects and canonical second round trips.
- Expose configurable materialization policies, including the recommended small
  fully expanded relation presentation, without changing program meaning.
- Report dependencies and cache invalidation for incremental checking, retaining
  the sealed-context boundary between modules.

Probing does not mutate the required source context or reopen a sealed module.
Committing a REPL definition is a separate operation with an explicit context and
closure policy. Inspection, repeated queries and final checking must not replay
construction-time allocations or trigger external effects implicitly.

Resource exhaustion, cancellation and a partially explored result stream are not
proof of failure or complete enumeration. Tools should identify the policy and
completion status of a result, independently of implementation-dependent result
order. Available introspection must not falsely imply complete decision procedures.

## Shared representations and interfaces

Implementations should make source locations, resolved scopes, joint contexts and
residual representations available across components where useful. A single
physical IR is not required. Any translation or specialized representation must
preserve the public relational interface, module identities and reconstruction
contract. Diagnostic metadata may refer to semantic structures without becoming
part of their equality.

Stable external APIs, intermediate formats, backend targets and language-server
protocol details are implementation choices. This recommendation establishes the
responsibilities and reuse opportunities without fixing those choices or requiring
self-hosting before the language semantics are usable.

All components are subject to the [solver and evaluator conformance rules](solver-and-evaluator-contract.md);
separating responsibilities does not relax preservation or termination obligations.

## Replaceable solver backends and candidate search

The solver should be a replaceable implementation component with an explicit
interface for joint contexts, refinement, proof status, residual obligations and
search continuation. A host implementation module is not necessarily an Exfol
source module; source-level solver plugins require a separately specified execution
facility. Backends may use structural unification, finite enumeration, symbolic
algebra, external provers or other methods. Deterministic predictable methods
should be preferred where they cover the problem effectively. Replacement does
not relax the [conformance contract](solver-and-evaluator-contract.md).

Distinguish three operations:

- Refine a symbolic solution space while preserving every still-admissible solution.
- Propose one candidate assignment, with no implicit claim that it is valid.
- Validate a candidate against the original joint requirements, returning justified
  acceptance, justified rejection or unresolved obligations.

A backend may propose a witness without replacing the symbolic solution space by
that witness. Search is an explicit observation of the space. Its continuation and
exclusions belong to the search session, not to the original required source context.
A complete refinement solver and a heuristic witness generator need not be the
same component.

An optional demonstration could ask a generative model to propose an assignment
or relation expression, parse and scope-check it, and validate it against the
requirements. Generated source is untrusted input, not a proof or a new semantic
rule. Validation may remain unresolved, particularly for universal claims about
symbolic relations. Satisfying observed examples alone does not establish a
universal requirement. A conservative checker may retain a conditional candidate,
but must not report it as a certified solution.

When another distinct result is requested, the search session may add a blocking
constraint excluding the previously returned assignment. The exclusion must refer
to the whole joint assignment under the requested observable projection; excluding
each variable separately would discard unrelated valid solutions. Equality and
alpha-renaming follow the selected comparison contract. Literal exclusion of a
relation representation does not establish behavioral difference from that relation.
Hidden witnesses must not create apparently new observable solutions by themselves.

Such exclusions narrow the search session's remaining space monotonically. The
original context remains available unchanged. A generator's failure to propose a
new candidate is not proof that the space is exhausted, and repeated proposals
must not create an unbounded loop inside mandatory analysis. An optional search
driver can impose proposal limits or explicitly permit continued execution;
mandatory validation and reasoning retain their termination obligations.

GenAI proposal search is optional, outside the default solver, and is a demo
candidate rather than an implemented feature. It provides no completeness or
fairness guarantee. External service use, privacy, effects and execution permissions
belong to the host configuration; merely enabling a logical problem does not
implicitly authorize sending its source to a service.

Use practical symbolic synthesis first. An explicitly selected driver may offer
agent proposal search only for unresolved work retained after evaluator refusal;
refusal alone never triggers a model call. Neither compilation nor ordinary
evaluation depends on an LLM. The handoff is a reusable symbolic problem with
joint constraints and dependencies, rather than private solver state. Candidate
checking can itself stop with remaining obligations. Agent budget exhaustion may
likewise return reusable suspended work, preserving the problem and checked
progress while keeping speculative proposals and search diagnostics separate.
These obligations are stated in the
[solver contract](solver-and-evaluator-contract.md#replaceable-solvers-and-heuristic-proposals).

The [agent-assisted synthesis plan](../proposals/agent-assisted-synthesis.md)
specifies context-qualified symbolic tools, logical rollback with persistent agent
history, source materialization and opt-in live provider testing. This bounded
experiment follows reliable suspension handoffs and precedes unrestricted
evaluation; it is not a dependency of ordinary compilation or execution.

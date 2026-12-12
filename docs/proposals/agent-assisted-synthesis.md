# Optional agent-assisted synthesis and source materialization

Accepted direction; not implemented. Begin a bounded experiment after reusable
suspensions and complete constraint handoffs are reliable, before the unrestricted
evaluator. The [solver contract](../spec/solver-and-evaluator-contract.md#replaceable-solvers-and-heuristic-proposals)
remains authoritative. Prefer practical verifiable symbolic synthesis first;
compilation and ordinary evaluation never require an LLM.

## Explicit delegation and symbolic tools

An evaluator's refusal leaves an eligible symbolic problem; it does not invoke
an agent automatically. A user-selected tooling action or explicitly configured
driver can delegate that unresolved work. The agent receives a constrained
expression with logical unknowns, remaining obligations, dependencies and shared
scope. Optional natural-language guidance supplements that problem; it does not
override its constraints or supply proof.

The agent can hand control back to Exfol through tools for evaluation, refinement,
candidate validation, inspection and savepoints. These tools retain their ordinary
soundness, termination, resource and no-external-effect contracts. Network/model
invocation belongs to the explicit external driver. Provider/model choice does
not change language semantics.

Proposals are checked against the original joint problem. Refuted proposals are
rejected; unresolved checks retain obligations and cannot certify a solution.
An agent may decline work or exhaust its budget and return reusable suspended
work with checked progress. Neither event establishes absence or exhaustion of
the solution space. One accepted witness does not replace that whole space.

## Savepoints and persistent exploration history

Keep logical state separate from the agent's exploration history:

- Logical state includes branch-local assignments, constraints and obligations.
  Rollback restores a savepoint without crossing the provided root; it does not
  broaden the surviving root context or reopen a sealed producer.
- Exploration history includes attempted candidates, tool responses, diagnostics
  and awareness of rollback. It survives rollback so the agent can learn from
  unsuccessful attempts. Retain bounded summaries under the session's resource
  policy rather than requiring an unlimited transcript or abandoned context graph.

Tool responses identify the context and assumptions under which results hold.
Rollback responses identify the restored savepoint and summarize the abandoned
attempt. The agent may remember branch-local facts but cannot use them as active
logical assumptions after rollback. Reuse requires checking against the current
context or justified evidence transport. Remembering a contradiction in a child
branch does not establish a contradiction in its parent or sibling.

Internal transaction state does not cross the solver boundary: expose tool-level
savepoint references as session-scoped controls, and export semantic progress as
ordinary reified expressions. Such references are not part of reusable program
values. Pure logical rollback does not undo external interactions; driver-owned
effect commitments retain their separate contract.

## Materialize into the user's source

Offer an explicit editor action such as “Replace selection with evaluated result”.
This can also be the explicit delegation flow for an unresolved expression.
An expensive, nondeterministic model response should become durable source when
the user or an authorized authoring agent chooses, rather than being recomputed
by routine builds. A cache may help but is not the semantic authority.

Distinguish two edits:

1. **Equivalent replacement:** reconstruct an evaluation result that preserves
   the expression's meaning under the selected semantic profile and specialist
   contracts. Retain unresolved remainders, joint constraints and captures.
2. **Candidate insertion:** explicitly select one verified assignment/solution.
   This may narrow the original possibilities and must not be advertised as an
   equivalent-expression replacement.

Preview a reviewable diff, including necessary supporting bindings or imports.
Check capture/scope preservation and the established semantic and canonical
round-trip invariants. Verification of a witness alone does not prove equivalence
of a replacement; if equivalence remains unresolved, do not label it established.
Freezing a specialist/detector result must respect its particular interpretation
and observable contract. Neither action executes described I/O effects.

After an accepted edit the inserted source is authoritative. Ordinary builds do
not contact the agent again. Invocation details may be optional tooling metadata,
outside the expression's semantic representation.

## Editor agent panel and nested problem contexts

Consider built-in editor support for an agent panel. The agent can act as the
code author from the outset, writing initial Exfol source and using the same
inspection, verification and source-editing tools available to a human. This
explicitly initiated authoring session is distinct from an evaluator requesting
help: general code authoring need not wait for evaluator refusal, while automatic
compilation/evaluation still never invokes an agent. Constrained synthesis
delegation remains a fallback for unresolved work.

When authoring reaches a suspension, the agent can invoke equivalent replacement
or candidate insertion and delegate the constrained problem. Leave the context
strategy open: continue in the existing context, fork the authoring agent with
relevant history, or start a fresh context containing the closed symbolic problem.
The agent may choose a strategy within the session's configured budget and
permissions; there is no language-level requirement to favor one. Forked agent
history is not a fork of live solver state. Each problem session retains its
own logical root, tool savepoints and explicit contextual assumptions.

All strategies preserve independent candidate checking, reconstruction and the
distinction between equivalent replacement and selecting one solution. An
authoring agent's request does not certify its proposed edit. Expose reviewable
diffs and outcomes; existing session authorization may permit the agent to apply
edits without a separate human action for each replacement. Do not infer broader
external-effect or unlimited API-call authority from a context fork.

## Testing and initial provider

Use deterministic local fake/recorded proposal backends for routine tests. Cover
valid, refuted, malformed and unresolved proposals; budget exhaustion; joint
constraints; rollback with retained agent history; rejection of stale branch
assumptions; source-edit distinction; capture reconstruction and no effect replay.
Include delegated contexts with and without inherited history, verifying that
neither can import stale branch assumptions or bypass candidate checking.
Routine suites, CI, package checks and normal builds must not require network
access, credentials or paid model calls.

The user intends to supply a DeepSeek API key when live testing begins. Treat
DeepSeek as an initial optional adapter, not a required language dependency. Live
checks must be separately and explicitly invoked, with configured cost/request
budgets and cancellation. Supply credentials through local secret configuration;
never check keys into source, fixtures, logs or reconstructed expressions.

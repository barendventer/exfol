# Agent responsibilities and handoffs

One repository contains the specification, two implementation slices, tooling and
Exfol programs. Separate responsibilities prevent an application goal from being
silently implemented by extending the host with that application's algorithm.
This is a contributor process; it does not change language semantics.

## Ownership

| Role | Owns | Must hand off |
| --- | --- | --- |
| [Coordinator](agents/roles/coordinator.md) | decomposition, writable scopes, shared configuration, integration | implementation and independent review |
| [Application](agents/roles/application.md) | Exfol libraries/examples and application docs | missing evaluator/solver capabilities |
| [Runtime](agents/roles/runtime.md) | general language mechanisms, external-operation boundaries, semantic APIs | application algorithms and semantic design questions |
| [Conformance](agents/roles/conformance.md) | independent tests and boundary/correctness review | implementation fixes to the responsible author |
| [Tooling](agents/roles/tooling.md) | CLI/agent/editor interfaces to shared semantic APIs | missing semantic APIs to runtime |

Roles are task assignments, not permanent processes or separate user chats.
Read the assigned role file explicitly; files under docs/agents/roles are not loaded
automatically as agent configuration. Root and directory AGENTS.md files provide
the persistent entry points. These instructions are process controls, not OS
permissions. They do not prevent a shell from writing elsewhere; review remains
necessary. The human user's explicit instructions take precedence.

## Assignment and communication

1. The coordinator chooses the language slice and records current dirty changes.
   Use the [assignment template](agents/templates/assignment.md) for substantive
   work, either in the worker's dispatch message or an active work record. Name
   writable paths, acceptance evidence and the review owner. One writer per file;
   sequence overlapping changes even when other subtasks run concurrently.
2. The application author first writes the Exfol program and minimizes blockers.
   A missing capability becomes a [capability request](agents/templates/capability-request.md),
   sent to the coordinator. Persist unresolved requests in docs/agents/work/ so later
   sessions can find them. Do not implement a host substitute while waiting.
3. The coordinator assigns a runtime owner. The request is either a general
   implementation task, a documented unsupported case, or a design question.
   Existing user authorization covers routine internal handoffs. Ask the user
   only when a real unresolved design choice requires their judgment.
4. Runtime work supplies a domain-independent test and applicable termination,
   scope and reconstruction evidence. The application owner reruns the original
   case using the general mechanism. A new primitive named after an application
   operation is a warning sign, not a completed application.
5. An independent reviewer checks the actual diff, evidence and role boundaries.
   Fixes return to the author. The coordinator integrates and reports delivered
   capabilities, application acceptance gaps and checks actually run separately.

For a small local change, the coordinator may implement directly within a stated
role. Substantive application work and the runtime work it requests must have
different owners. Cross-boundary runtime/tooling changes require independent
review. Do not create workers merely to satisfy a headcount or let every worker
spawn more workers without a coordination need.

## Review examples

Acceptable: an Exfol parser reveals a missing finite recursion capability; the
runtime owner implements a general bounded request interpreter, tests list copy,
and the application author writes grammar productions in Exfol.

Unacceptable: the runtime owner adds XML parsing, substring search or application
traversal in Haskell so an Exfol wrapper can appear to implement that application.
Temporary host string marshalling and OS handle operations must remain clearly
separate from those algorithms. Existing XML host code is legacy test machinery,
not a precedent for new application implementations.

Do not convert mandatory acceptance cases into tests expecting unsupported errors.
Boundary tests may check that genuinely unresolved observations are not falsely
reported as failure; they do not satisfy the missing feature's acceptance case.

## Tools for Exfol authors

See [agent tooling](agent-tooling.md). Prefer parser checks, pure expression probes,
reusable representations and focused process tests before requesting runtime
changes. Tool interfaces share semantics with the normal implementation; they
must expose limitations instead of repairing the program through another engine.

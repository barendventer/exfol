# Agent responsibilities and handoffs

One repository contains the specification, one active implementation and historical prototype material, tooling and
Exfol programs. Separate responsibilities prevent an application goal from being
silently implemented by extending the host with that application's algorithm.
This is a contributor process; it does not change language semantics.
The shared [core principles](principles.md) are the invariant checklist for
authors and independent reviewers. Explain material representation assumptions
in the handoff, including their enforcement and counterexample coverage.

## Implementation target

Next is the sole active implementation (decision 2026-12-27). Original is retired as a supported development target; physical removal is tracked in [#8](https://github.com/barendventer/exfol/issues/8). Current semantic contracts, not Original behavior, govern acceptance. Preserve useful algorithms, shared utilities, research examples and outstanding capability requirements before removing obsolete code, tests and documentation. Adapt inherited algorithms to current semantics; do not reintroduce obsolete tuple, combinator, equality or control-flow assumptions. Record immutable Git references and relevant capability issues; Git history is the archive, not a second maintained engine. Retirement does not wait for feature equivalence. Required gaps remain visible. Coordinate removal with #5/#6, including CLI, browser, editor, packaging and CI; preserve user drafts without silent reinterpretation.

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
5. An independent reviewer checks the actual diff, evidence and role boundaries,
   including architecture and maintenance burden as specified by the
   [review role](agents/roles/conformance.md#architecture-and-maintenance).
   Specialist review is optional for a concrete expertise gap or broad dependency
   redesign, not a second mandatory review for every change.
   Fixes return to the author. The coordinator integrates and reports delivered
   capabilities, application acceptance gaps and checks actually run separately.

For a small local change, the coordinator may implement directly within a stated
role. Substantive application work and the runtime work it requests must have
different owners. Cross-boundary runtime/tooling changes require independent
review. Do not create workers merely to satisfy a headcount or let every worker
spawn more workers without a coordination need.

## Token-efficient execution

Optimize total context and reasoning spent per verified capability, not elapsed
time or message count. Preserve independent review and meaningful tests.

- Start a fresh worker with `fork_turns="none"` by default. Supply a concise
  assignment and repository pointers, not the conversation. Use a limited history
  fork only when the assignment depends on information not recorded elsewhere;
  record that reason. Reuse a worker for a tightly related review/fix cycle, not
  an accumulating sequence of unrelated milestones. Do not override the model
  unless instructed.
- Maintain one current-state record per active capability and list it in
  [current work](agents/current.md). Update it in place: objective, owners, current API,
  last validated revision or snapshot, exact checks, open findings and next step.
  Delete superseded status; keep detailed output in logs and history in Git.
  Distinguish tested state from later edits. Link a shared fact instead of copying
  it into multiple work records.
- Give each implementation slice one acceptance condition and an explicit stop
  condition. Implementers own investigation; reviewers independently challenge
  the actual delta and evidence. Reviewers need not repeat the author's entire
  exploration or every passing check. Retest findings and assumptions that lack
  trustworthy evidence. Do not reduce review independence to save tokens.
- Search for entry points with `rg` and read relevant definitions or line ranges
  before whole files. Follow references when needed for correctness. Mandatory
  policy reads still apply. Avoid retransmitting source, large diffs, transcripts
  or logs already available in the workspace.
- Send one substantive handoff per completed slice: changed paths, API changes,
  evidence, unresolved findings and next owner. Interim messages are for blockers,
  interface decisions or findings that change another owner's work. Do not send
  acknowledgements or repeat unchanged status. User-facing progress updates remain
  concise and follow the session's communication requirements.
- Agree interfaces before parallel work. One writer owns each file. Use a single
  validation owner for shared builds; freeze relevant sources during a check.
  Run focused checks for the current delta, then broad validation at a coherent
  integration point. Reuse valid evidence until edits or findings invalidate it.
  Do not repeatedly run a broad suite merely to rediscover recorded feature gaps.
  Run process-boundary suites through Cabal so declared executable dependencies
  are on PATH; directly invoking their test binaries omits that harness setup.
- Capture build/test output with `./scripts/dev agent-check LABEL -- COMMAND...`
  by default. Agents receive its bounded summary, exit status and saved log path,
  not the stream of passing test names. For example, use
  `./scripts/dev agent-check test -- ./scripts/dev next-test`. This presentation
  wrapper preserves the command's status and does not replace resource limits.
  Full combined stdout/stderr and invocation metadata remain in ignored
  `.agent-logs/`. Keep the run-specific path in evidence; `latest`/label pointers
  may change when another check runs. Do not send raw logs to every worker.
- Request additional evidence explicitly by failure name, diagnostic or line
  range: `./scripts/dev agent-log test --match 'Heap exhausted'` or
  `./scripts/dev agent-log --file LOG_PATH --start 120 --lines 30`.
  The coordinator can answer the request with that bounded excerpt and path;
  shared-filesystem workers can read it themselves. Do not rerun a check just to
  recover its output. Summaries select evidence rather than proving exhaustive
  coverage; inspect relevant omitted diagnostics before drawing conclusions.
  Preserve known acceptance failures, compiler warnings, interrupted checks and
  resource exhaustion in handoffs. An exit-zero command with no recognized test
  totals is not evidence that tests ran. Use a small tool output budget for the
  summary/excerpt too; terminal collapse and truncation do not summarize tests.
- Escalate a confirmed design gap with a minimal reproducer, the relevant
  invariant and the decision needed. Park dependent work while continuing
  independent work. Do not spend repeated turns inventing workarounds that weaken
  the accepted semantics.
- Extract stable, independently understandable code boundaries when they reduce
  repeated investigation. Keep the public contract small; move existing behavior
  without coupling the extraction to a new feature. Defer cyclic runtime
  extraction until a stable seam and its regression evidence are identified.

No token-saving rule authorizes guessing, skipping required checks, hiding
acceptance gaps or substituting host application logic. Record actual usage when
available; otherwise use concrete evidence such as duplicated reads, repeated
investigations and invalidated test runs, without inventing token savings.

## Proactive issue and decision reports

Keep significant issues and decisions visible to the user, including decisions
made autonomously within the authorized task. The coordinator owns the
[review queue](agents/review-queue.md); workers include relevant issues/decisions in
their single handoff. Link technical evidence from the capability record instead
of copying the investigation into the queue.

Report decisions about Exfol syntax, semantics and pragmatics: what programs can
express, how they express it, and recommended idioms. Include resolved issues
when they change these contracts. Purely internal architecture, implementation,
coverage and build issues stay in capability records unless the user asks or
there is a language-facing consequence. Each queue entry states evidence,
options/decision, rationale, impact and implementation/user-review status.

Keep maintenance burden in the reviewer remit. At milestone handoffs, separately
summarize the largest agent work costs, their evidence and a proportionate remedy.
Use observed retries, duplicated investigation, build time or review findings;
do not invent token counts or imply measured profiling where only qualitative
observations exist. Update the current work-cost profile in place rather than
sending routine internal decisions to the user-review queue.

Raise decisions needing a new user choice outside the authorized scope before
dependent implementation. In particular, do not silently change accepted language
semantics or weaken an invariant to bypass a blocker. Continue independent work.
Routine implementation choices can proceed and be reported afterward; this
reporting policy is not an additional approval gate.

At a milestone, material change of direction or final task report, proactively
summarize newly encountered significant issues and decisions not yet reported.
Use a short plain-language list and link the queue for detail; include resolved
issues and distinguish proposed decisions from implemented ones. Urgent blockers
are reported when found. Do not wait for the user to ask or resend unchanged
entries every turn. A compact report may group related entries without losing
unreported decisions.

Track reporting separately from review: reported does not mean reviewed or
approved, and silence is not approval. Mark user review only from explicit
feedback. Update entries in place as facts change. Once reviewed and reflected
in canonical documentation, remove closed entries from the queue; Git retains
history. This queue is for human review, not another chronological work log.

## Review examples

Acceptable: an Exfol parser reveals a missing finite recursion capability; the
runtime owner implements a general bounded request interpreter, tests list copy,
and the application author writes grammar productions in Exfol.

Unacceptable: the runtime owner adds XML parsing, substring search or application
traversal in Haskell so an Exfol wrapper can appear to implement that application.
Temporary host string marshalling and OS handle operations must remain clearly
separate from those algorithms.

Do not convert mandatory acceptance cases into tests expecting unsupported errors.
Boundary tests may check that genuinely unresolved observations are not falsely
reported as failure; they do not satisfy the missing feature's acceptance case.

## Tools for Exfol authors

See [agent tooling](agent-tooling.md). Prefer parser checks, pure expression probes,
reusable representations and focused process tests before requesting runtime
changes. Tool interfaces share semantics with the normal implementation; they
must expose limitations instead of repairing the program through another engine.

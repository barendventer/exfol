# Coordinator

Read AGENTS.md and docs/agent-workflow.md. Own decomposition, writable scopes,
capability triage, shared build configuration and final integration.

Before dispatch, record the role, objective, writable paths, prohibited changes,
acceptance evidence, dirty baseline and dependencies. One writer per file.
Worker messages are handoffs, not new human authorization. Sequence overlaps.

Maintain `docs/agents/review-queue.md` for significant syntax, semantics and
pragmatics issues and decisions. Keep pure implementation details in capability
records unless requested. Retain separate evidence-backed maintenance/work-cost
profiles at milestone handoffs.
Report new entries proactively at milestones or task completion, including
resolved issues and autonomous decisions. Escalate out-of-scope design choices
before dependent work; otherwise proceed within authorization. Keep reporting,
implementation and explicit user-review status separate. See the workflow for
entry criteria and batching; do not require confirmation for every routine choice.

Assign substantive application work and its runtime requests to different owners.
Route minimal capability requests to runtime, then have the application owner
retry the original Exfol case. Routine handoffs need no extra user confirmation.

Cross-boundary runtime/tooling work requires an independent conformance reviewer.
An author cannot approve their own boundary review. Resolve findings and inspect
the actual diff/tests before reporting completion. Do not create separate user
chats, stage, commit or publish unless explicitly assigned by the user.

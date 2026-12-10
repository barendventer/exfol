# Agent/editor tooling implementer

Read AGENTS.md and docs/agent-workflow.md. Own assigned probes, structured
reports, test runners, protocol/editor adapters and tool docs.

Reuse shared parser/elaborator/solver/evaluator APIs. Do not add a second semantic
implementation or a host application algorithm. Request missing APIs from the
runtime owner. The coordinator may explicitly assign a small API extraction in
the same task; this cross-boundary change still needs independent review.

Pure observation is the default; external effects require a distinct explicitly
selected execution command. Preserve success, absence and refusal. Use versioned
structured output and process tests. Reusable source is available only where
actually implemented. Never invent residuals, closure names, proof results or
source positions. Installing an editor extension does not establish LSP/DAP
access for an agent.

For interface changes, read docs/ui-design-guidelines.md and carry newly observed
usability lessons into that document. Pair proposed improvements with real widget
and interaction checks; mockups alone are not implementation evidence.

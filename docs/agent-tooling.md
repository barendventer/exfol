# Tools for agents writing Exfol

The first interface is a deterministic command-line tool over the shared Haskell
implementation. Agents can call it through their shell tool; human authors can
use the same command from the terminal or the VS Code task. No separate evaluator
or application algorithm belongs in these adapters.

## Available now

| Command | Purpose |
| --- | --- |
| `./scripts/dev next-parse FILE` | Syntax validation and unambiguous source reconstruction |
| `./scripts/dev next-probe FILE EXPRESSION` | Pure evaluation in sequential source scope, with versioned JSON |
| `./scripts/dev next-test` | Frontend, parser, pure-probe and runtime regression suites |
| `./scripts/dev next-run FILE` | Explicit external I/O execution; not a pure probe |

These are next-iteration tools. The older prototype's `inspect`, `source`,
`sources`, `explain` and `verify` commands apply to its different syntax/semantics.
Do not fall back between the two implementations to make an example pass.

```sh
./scripts/dev next-probe test/next-probe/scope.exfol 'second'
./scripts/dev next-probe test/next-probe/scope.exfol '{}'
./scripts/dev next-probe test/next-probe/scope.exfol '...{}'
./scripts/dev next-probe test/next-probe/scope.exfol 'identity(5)'
```

The VS Code task **Exfol Next: Probe expression (pure JSON)** prompts for an
expression and uses the current file as its source. It invokes the command as a
process with separate arguments. This task is configured, not an LSP integration.

## Probe protocol version 1

The executable writes one JSON object to stdout, with `protocol: "exfol.probe"`,
`version: 1` and `annotations: "unexecuted"`. Build/Nix diagnostics belong to
stderr; consumers must check exit status and decode stdout, not parse terminal
formatting. Example success:

```json
{"protocol":"exfol.probe","version":1,"annotations":"unexecuted","status":"success","values":[{"reconstruction":"available","source":"{}"}]}
```

| Status | Meaning | Exit |
| --- | --- | --- |
| `success` | One or more outputs; each has reusable `source` or an explicit reconstruction-unavailable message | 0 |
| `constrained` | Successful joint symbolic space; one reusable expression retains shared variables and restrictions | 0 |
| `no_outputs` | Completed query produced no outputs; `values` is empty | 0 |
| `parse_error` | Source or query syntax error, with `stage` and `message` | 1 |
| `stopped` | A saved lookup; `residual` contains its available source or reconstruction diagnostic | 0 |
| `refused` | Unsupported evaluation, unresolved work without a checkpoint, or exhausted budget; not proof of absence | 1 |
| `input_error` | Source file could not be read | 1 |

A returned `{}` is a successful value, not `no_outputs`. A `constrained` result
is also successful: it is not interrupted evaluation. Its single source expression
allocates shared variables once across every returned alternative. See
[joint contexts](next-constraints.md). Closed captured rules
now reconstruct with hygienic binders. `Probe.probeWith` accepts an injected
fresh source and reconstructs named nominal values through their extraction-scope
bindings. Anonymous symbols and legacy runtime operation objects may still report
reconstruction unavailable; no names or residuals are invented. Supported stopped
lookups use a separate `residual` object, never successful `values`. See
[stopped lookup support](next-stopped-lookups.md).

The probe compiles source bindings sequentially, needs no `main`, and evaluates
the query in the same lexical environment. Source and query share the existing
finite evaluation budget. Each closed-data reconstruction also has a finite
budget. No external effect handlers run, even if `main` describes file writes or
input. Unsupported refusal discards any partial results and reports a message. The
separate stopped-lookup slice exposes reusable work; broader continuations and
budget checkpoints are not implemented. Neither status certifies unsatisfiability.
Annotations are not checked. Closed namespaces/modules and ordinary imports now
execute; logical export contexts and generative imports remain unsupported.
The default pure CLI probe has no fresh allocator; the browser probe supplies
cryptographic freshness without running external I/O handlers.
File-read errors and parse errors are not failed relational lookups.

## Agent use

Start with parse/probe and the smallest expression that exhibits the problem.
Inspect available reusable source, then try the explicit association expansion of
suspected sugar. Keep expected behavior in an Exfol integration fixture. When
blocked, send the source, command, status and governing semantics through the
[capability-request process](agent-workflow.md). Missing tooling or solver support
is not permission to implement the application in the host.

## LSP, DAP and MCP

As checked on 2026-12-04, this agent session exposes shell execution and MCP tools,
but no direct LSP or DAP client tool. The official Codex IDE documentation does
not establish that agents automatically receive an editor's language-server or
debug-adapter sessions. Do not infer that from the presence of HLS in VS Code.

MCP is a documented route for exposing tools to Codex. OpenAI also documents a
JetBrains integration that exposes IDE diagnostics and debugging through MCP.
These support building adapters; they do not establish a built-in generic LSP/DAP
client in every Codex surface:

- [Codex MCP documentation](https://learn.chatgpt.com/docs/extend/mcp?surface=cli)
- [Codex IDE documentation](https://learn.chatgpt.com/docs/codex/ide)
- [JetBrains MCP integration example](https://developers.openai.com/blog/skyscanner-codex-jetbrains-mcp)

Our architecture is shared semantic APIs, then CLI JSON, then optional LSP/MCP
adapters. A debug adapter should consume a bounded evaluator trace/checkpoint API
when that exists. Editor UI automation is not required to expose those facts to
agents. No MCP server, LSP server or DAP adapter has been installed by this change.

## Commissioned follow-up work

These are queued tooling assignments, not implemented capabilities. They support
the parser/solver priority rather than replacing it.

| Assignment | Owner | Acceptance evidence |
| --- | --- | --- |
| Structured diagnostics | Tooling + runtime source-location API | Stable codes and real source/query spans; unknown location remains absent; CLI tests for syntax and refusal |
| Bounded evaluation explanation | Runtime API, tooling renderer | Branch elimination, pending obligations and budget stop distinguished; diagnostic data outside semantics; no extra effects or changed results |
| Reusable source acceptance runner | Conformance/tooling | Exfol fixtures with expected alternatives and two reconstruction cycles; required unsupported cases remain visible gaps |
| Thin MCP adapter | Tooling | Calls the same pure API/CLI; constrained local file scope; structured statuses retained; no executing I/O as inspection |
| Exfol LSP subset | Tooling | Diagnostics, definition/navigation and source-aware hover backed by shared APIs, with protocol tests |
| DAP feasibility | Tooling/runtime design | Specify branch/context inspection and bounded stepping before adding a debugger transport |

Follow [role ownership](agent-workflow.md) for each assignment. No new persistent
agent processes, cloud tasks or scheduled jobs are implied by this queue.

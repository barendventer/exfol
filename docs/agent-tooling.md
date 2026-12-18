# Tools for agents writing Exfol

The first interface is a deterministic command-line tool over the shared Haskell
implementation. Agents can call it through their shell tool; human authors can
use the same command from the terminal or the VS Code task. No separate evaluator
or application algorithm belongs in these adapters.

## Available now

For build/test evidence, use the summary-first commands in
[the contributor workflow](agent-workflow.md#token-efficient-execution):
`./scripts/dev agent-check test -- ./scripts/dev next-test`, followed by
`./scripts/dev agent-log test --match TEXT` or a run-specific line range when
more detail is needed. Full logs stay on disk; do not paste passing-test streams
into worker handoffs. This does not alter the pure probe protocol below.

| Command | Purpose |
| --- | --- |
| `./scripts/dev next-parse FILE` | Syntax validation and unambiguous source reconstruction |
| `./scripts/dev next-probe FILE EXPRESSION` | Pure evaluation in sequential source scope, with versioned JSON |
| `./scripts/dev next-profile [--limit N] FILE EXPRESSION` | Bounded pure probe with phase/reduction profiling JSON; [contract](profiling.md) |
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
input. Stopped work and constrained results retain their separate protocol
statuses; see the linked support records for reconstruction/checkpoint gaps.
Probe annotations remain unexecuted. The native CLI supplies fresh nominal
allocation for `new`, without realizing external I/O; browser probes use
cryptographic freshness. Module import support follows the shared evaluator.
File-read errors and parse errors are not failed relational lookups.

## Diagnostic collection

Ordinary failed branches are quiet by default. Already completed empty outer
bindings receive bounded `binding_refuted` summaries; returned empty clouds and
pending work do not. Stops, invalid input and reconstruction limitations still
have diagnostics. For a deliberately detailed bounded trace:

```sh
./scripts/dev next-probe --trace-refutations FILE EXPRESSION
./scripts/dev next-profile --trace-refutations --limit 100000 FILE EXPRESSION
```

Agents should use default probes first and request traces for a focused question.
Raw JSON no longer repeats normal control-flow mismatch events by default.
Exporter expectation/importer acknowledgement metadata remains a separate planned
extension; see [diagnostic policy](diagnostics-policy.md).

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

## Development-efficiency priority

Bounded profiling is the next tooling task, before further speculative evaluator
optimization. The [work plan](agents/work/evaluator-profiling.md) is authoritative
for ordering and acceptance. Begin with CLI/JSON phase and reduction counters;
use native GHC measurements for host allocation/time. Follow with controlled
workload comparisons and useful binding attribution. Reuse the shared report in
editors later, before adding a separate visualization or debugger transport.
The first shared counter/CLI slice is implemented; see [profiling](profiling.md)
for boundaries and the work record for validation evidence.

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

## Explicit replacement with partial evaluation

The accepted [core reduction and replacement contract](core-reduction-and-replacement.md)
allows an editor to replace a selected expression with certified reusable full
work, retaining the partial extension and unfinished remainder. This can preserve
completed work between bounded invocations. Existing desktop selection probes,
freshness checks, source cards and undo support supply much of the UI plumbing;
a source-location-aware core replacement action now uses parser-derived lexical
frames. Shared logical references are preserved. There is no general equivalence
certificate or complete enclosing-goal context API yet. See the
[code-action implementation record](agents/work/editor-code-actions.md). Never use
a known-output preview as the complete replacement. Stale selections, unsupported
reconstruction, lost dependencies or unproved equivalence prevent an equivalent
edit. Candidate selection is a separate narrowing operation.

Native contextual APIs (half-open Unicode character offsets):

```sh
exfol-next expression-range FILE START END
exfol-next code-actions --selection-start START --selection-end END --limit 10000 FILE EXPRESSION
```

Both return versioned JSON without executing described I/O. Code actions require
an exact parser-recognized evaluation position and use its lexical declarations
and simple association parameters. Core evaluation leaves specialist descriptions
opaque; unchanged and stopped cases are explicit non-edit results. Staged/input
positions and complex context families remain separate acceptance work. The desktop source menu and command palette expose
these requests and apply reviewed replacements as one undo action.

Generated probe source and core-action replacements use the shared Next formatter:
short expressions remain compact, while long structures wrap at a target of 88
columns with two-space indentation. Indivisible string/name tokens can exceed the
target. Formatting preserves the parsed syntax, including literal quotations;
it does not evaluate or simplify values. This is not yet a comment-preserving
whole-file formatting action.

`./scripts/dev next-callable-test` runs the required unknown-callable narrowing
acceptance suite separately from regressions. The active runtime revision must
retain callee restrictions through reconstruction, captures and imports without
turning an existing callee into stopped work. Expanded acceptance and nominal
regression validation remain outstanding. These are required solver capabilities,
not expected refusals. See [the audit](agents/work/unknown-callable-narrowing.md).

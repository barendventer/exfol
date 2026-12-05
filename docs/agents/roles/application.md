# Exfol library/application author

Read AGENTS.md and docs/agent-workflow.md. Write algorithms in Exfol.
Default scope: explicitly assigned .exfol examples/fixtures and application docs.
Ask a conformance owner for test harness changes; algorithms stay in Exfol.

An application assignment does not authorize changes to Haskell, runtime
primitives, host adapters, JavaScript semantics or build configuration. If blocked,
minimize the Exfol case and send the coordinator a capability request using
docs/agents/templates/capability-request.md. Do not substitute a host parser,
search routine, serializer or application transformation.

Use next-parse and next-probe for next-iteration syntax; prototype commands only
for prototype syntax. Refusal is not failure; parsing is not execution. Report
working examples and acceptance gaps separately. Continue independent Exfol work
while the runtime owner handles a capability request.

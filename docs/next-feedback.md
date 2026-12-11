# Detailed solver feedback

The shared Next probe exposes detailed pure inspection through `probeReport` and
`probeReportWith`. `Options` sets the cooperative reduction allowance and
diagnostic entry/frame limits. Defaults are 20,000,000 reductions, 32 diagnostic
entries and eight explanatory frames. Negative limits are invalid inputs.

`Report` keeps its semantic result separate from diagnostics, truncation status,
typed failure classification and an optional opaque in-process checkpoint.
`resumeReport` and `resumeReportWith` continue that checkpoint with a new global
allowance. They do not replay completed source instructions or nominal
allocations. Explicit specialist quotas remain independent of the global
allowance. A checkpoint cannot be serialized by printing its Haskell `Show` form.

## Semantic and presentation boundaries

- `NoOutputs` means proved absence. Returned `{}` is a successful value.
- A constrained successful variable is not a stopped computation.
- A stopped result has no established outputs; a partial result has known
  previews and a residual for the entire computation. Do not append the previews
  to that residual as independent alternatives.
- Invalid input and internal implementation errors are separate from unsupported
  reasoning. Hard process termination does not prove any semantic result.
- Source reconstruction can be unavailable without changing successful result
  existence. Cooperative source checkpoints are still being implemented; opaque
  exact resumption alone does not satisfy ordinary-source reconstruction.

Proved mismatches (`proved_mismatch`), empty lookups (`absent_lookup`) and
invalid callable operands (`invalid_operand`) explain established failures. They
are separate from unresolved or budget-stopped work. Internal member scans and
candidate discovery do not emit caller-facing mismatch noise; rejected explicit
caller alternatives may still have diagnostics even when other alternatives succeed.

Diagnostics contain a stable code, explanation, structural path, relevant logical
variable IDs and retained obligations when available. IDs are session-local and
cannot identify variables across independent probes. Explanations never refine
variables, execute external I/O, participate in literal equality or become part
of residual source. Configured limits apply to runtime and supplemental parse or
reconstruction explanations together. Omission is explicit.

## CLI and browser

```sh
./scripts/dev next-probe --limit 1000 examples/next/ported/partial-evaluation.exfol 'cond(false, ?x, ?y)'
```

The additive `exfol.probe` version-1 JSON includes `diagnostics`,
`diagnostics_truncated`, `failure_kind` and `checkpoint` alongside existing
status/value/residual fields. `checkpoint: "in_process_only"` advertises that an
opaque continuation exists in the current host process; it is not a transferable
resume token. The command-line process exits after emitting its report. Use the
Haskell API for exact in-process resumption; use reusable ordinary source for
cross-invocation inspection when available.

The playground's reduction-budget input uses the same runtime options. Host
timeout, heap containment and cancellation remain separate controls. Each browser
request starts a separate session; the browser does not retain opaque checkpoints
between requests. Residual source and diagnostics have separate displays.

Legacy `probe`, `probeWith` and `renderJSON` remain compatibility interfaces.
They do not expose the detailed report's full diagnostic/checkpoint API.

## Boundary invariant and current acceptance gap

The [component-boundary contract](spec/solver-and-evaluator-contract.md#component-boundaries-and-reified-intermediate-work)
requires intermediate work leaving an engine to be reified with its semantic
context. The current opaque in-process checkpoint API is implementation
machinery, not an exception to that rule or a complete cross-component return
format. Cases that expose only an opaque checkpoint and cannot reconstruct the
required suspension remain acceptance gaps. Do not treat the checkpoint's
availability as completion of reusable stopped-work support.

## Completion status

Budget-stopped empty-program queries consisting of scalar literals, lexical
callable associations and applications now expose reusable source. Completed
operands and enclosing calls are retained; source reconstruction and exact
in-process resumption are tested across small reduction allowances. This does
not yet cover declarations, guards, clouds, effects or shared query variables.
Those broader source-checkpoint cases remain required acceptance gaps.

Implementation and independent acceptance are tracked in the
[work record](agents/work/solver-feedback.md). General semantic continuations,
progressed ordinary-source checkpoints, diagnostic lifecycle/module attribution
and full why-not evidence remain acceptance work. Do not infer completion from
the presence of the new report fields.

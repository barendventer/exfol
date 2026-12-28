# Current work

Use this index for unresolved capabilities and active handoffs. Records are
current snapshots, not journals; older validation applies only to its tested
source snapshot. Required acceptance failures are not expected errors.

Language decisions awaiting review live in the [review queue](review-queue.md).
The [roadmap](../roadmap.md) owns priority order, [transition guide](../next-transition.md)
records historical implementation status, and [capability acceptance](../parity-sprint.md) records reusable acceptance evidence. Next is the sole implementation target; follow issues [#5](https://github.com/barendventer/exfol/issues/5), [#6](https://github.com/barendventer/exfol/issues/6) and [#8](https://github.com/barendventer/exfol/issues/8) over superseded prototype contracts. Completed authoring features live in the
[desktop guide](../../desktop/README.md) and [tooling guide](../agent-tooling.md).
Build/test commands live in [development](../development.md).

| Capability | Remaining work | Record |
| --- | --- | --- |
| Guard existence dependencies | Positive existence retention validated; complete negative-support/refuted-condition resumption and standalone source fidelity | [Existence work](work/guard-existence-dependencies.md) |
| Unknown-callable narrowing | Reusable budget/comparison residuals, negative guard propagation and broader inverse matching | [Callable narrowing](work/unknown-callable-narrowing.md) |
| Selected negative callee guards | Bounded transport is implemented; broader negative equality/exclusion cases remain | [Negative callee work](work/selected-negative-callee-guards.md) |
| Literal construction beta reduction | Nested-binder and guard-ownership gaps beyond bounded literal input normalization | [Construction beta](work/construction-beta.md) |
| Individual-binding reconstruction | Preserve hidden shared captures and refutation dependencies through scoped and snapshot source | [Binding reconstruction](work/individual-binding-reconstruction.md), [hidden captures](work/hidden-shared-capture-reconstruction.md) |
| Core extensional comparison | Materialize soundly or preserve unfinished comparison obligations; do not infer inequality from unreduced rules | [Contract and acceptance](../core-reduction-and-replacement.md) |
| Finite cloud-domain materialization | Island outcomes still require exhaustive eight-row materialization | [Acceptance](../parity-sprint.md#finite-cloud-domain-inference-acceptance) |
| Reconstructed converse comparison | Required reconstructed mismatch and self-match cases remain unresolved | [Acceptance](../parity-sprint.md#converse-self-application-literal-identity-and-reconstruction) |
| Solver checkpoints | Declaration/module/nominal source checkpoints beyond implemented query-stage frames | [Solver feedback](work/solver-feedback.md) |
| Resumable build scheduling | Sequential fairness, module allowances and durable artifacts; explicit fuel syntax deferred | [Build scheduling](../build-scheduling.md) |
| Quantified comprehensions | Computed-key grouping, general inverse/universal-membership proofs and allocating collections | [Comprehensions](work/cloud-comprehensions.md) |
| Farmer-puzzle examples | Remaining stopped materialization/search acceptance cases | [Farmer acceptance](work/farmer-puzzle-acceptance.md) |
| Evaluator profiling | Controlled self-parser investigation and source/binding cost attribution beyond implemented counters | [Profiling](work/evaluator-profiling.md), [self-parser](work/self-parser-budget.md) |
| Selective diagnostics | Export expectation metadata and intentional-refutation acknowledgements | [Selective diagnostics](work/selective-diagnostics.md) |

Maintenance/work-cost observations belong in [contributor efficiency](work/contributor-efficiency.md),
not repeated validation totals here. The earlier reported desktop hang remains
unreproduced; retain its [investigation](work/desktop-prototype.md) without treating
it as an established current failure.

# Current work

Start here for active capability state. Follow the linked record instead of
loading conversation history. Records are current snapshots, not journals.

Significant issues and decisions for human review: [review queue](review-queue.md).

| Capability | Current state | Record |
| --- | --- | --- |
| Resumable build scheduling | Planned with remaining module checkpoints: sequential fairness, module allowances and durable artifacts; fuel syntax deferred | [Build scheduling](../build-scheduling.md) |
| Farmer-puzzle examples | Reviewed Exfol action/crossing examples; 31/35 acceptance checks pass, four stopped materialization/search gaps remain | [Farmer acceptance](work/farmer-puzzle-acceptance.md) |
| Randomized property testing | Opt-in QuickCheck suite; five bounded properties with seed replay, separate from deterministic checks | [Randomized tests](work/randomized-testing.md) |
| Summary-first validation output | Implemented; full logs with bounded summaries and targeted excerpts; 8 pinned bounded process tests pass | [Check output](work/check-output-summaries.md) |
| Literal construction beta reduction | Reviewed bounded literal input normalization; 9/9 focused and three new allocation checks pass; nested-binder and guard-ownership gaps remain | [Construction beta](work/construction-beta.md) |
| Selected negative callee guards | Bounded negative member transport and reconstruction pass; paired variance matrix passes; named free-guard existence refutation is the next gap | [Negative callee work](work/selected-negative-callee-guards.md) |
| Unknown-callable narrowing | In progress: whole-rule stopped-output guard origin repaired; 31/31 callable and 135/143 constraint checks pass; public-identity extraction repaired; reusable budget/comparison residuals and negative guard gaps remain | [Callable narrowing](work/unknown-callable-narrowing.md) |
| Individual-binding correlation reconstruction | Reviewed bounded slice: all seven public-identity extraction cases pass; stopped-complement repair complete; hidden capture coverage active | [Active reconstruction work](work/individual-binding-reconstruction.md) |
| Stopped-complement dependencies | Reviewed repair: seven new checks pass, including multi-input canonical source and allocation non-replay; no new failing cases | [Active complement work](work/stopped-complement-support.md) |
| Hidden shared capture reconstruction | Certified delayed forwarding aliases implemented; eight new scoped/snapshot checks and 22 code actions pass; broader hidden paths remain gaps | [Hidden capture work](work/hidden-shared-capture-reconstruction.md) |
| Inline converse output exclusions | Reviewed; 886 checks pass for inverse variable/context exclusions; installed engine verified | [Exclusions](work/inline-converse-exclusions.md) |
| Generated source formatting | Reviewed; 109 focused checks pass; installed editor multiline smoke check passes | [Formatting](work/generated-formatting.md) |
| Contextual code actions and expression selection | Module/lexical-context core actions and identity guards reviewed; 940 native checks + GTK pass; installed bundle and contextual action smoke check pass | [Code actions](work/editor-code-actions.md) |
| Desktop authoring continuity | Reviewed last-file restore, Save and Exit, native indentation and lexical popup completion; bounded GTK integration passes including malformed-path regression; installed bundle updated | [Authoring](work/editor-authoring.md) |
| Core reduction and interactive replacement | Extensional set comparison clarified: sound materialization allowed in comparison/keys; redundant coverage must prove equal or suspend; runtime gaps remain | [Contract and next acceptance work](../core-reduction-and-replacement.md) |
| Bounded evaluator profiling | Shared bounded CLI/JSON profiling implemented/reviewed; 104 focused + 1,093 broader tests, 457 browser checks and 98 doctests pass; parser measurement points to query work; function attribution follows | [Profiling](work/evaluator-profiling.md) |
| Quantified cloud comprehensions | Initial finite solving and reusable quantified source implemented/reviewed: 1,071 native and 457 Wasm tests pass (focused collection suite now 33/33); Exfol-written self-parse exceeds its unchanged budget; controlled resource investigation remains open; computed-key grouping/general inverse remain gaps | [Comprehensions](work/cloud-comprehensions.md) |
| Solver feedback and reusable checkpoints | Query-stage checkpoint milestone reviewed: clouds/rows, guards/negation, shared variables and resumed alternatives; 445 Wasm tests pass; four native declaration/module/nominal source-checkpoint gaps remain | [Solver feedback](work/solver-feedback.md) |
| Finite cloud-domain materialization acceptance | Island fixture: concrete lookup/reconstruction pass; eight-row materialization remains failing | [Acceptance](../parity-sprint.md#finite-cloud-domain-inference-acceptance) |
| Reconstructed converse literal comparison | Original mismatch/alpha checks pass; reconstructed mismatch and self-match refuse (two active acceptance failures) | [Acceptance](../parity-sprint.md#converse-self-application-literal-identity-and-reconstruction) |
| Computed finite relation comparison | Inline application materialization aligned with ordinary evaluation; nine focused regressions pass, including capture/context reconstruction | [Acceptance](../parity-sprint.md#converse-self-application-literal-identity-and-reconstruction) |
| Selective diagnostic collection | Reviewed; quiet defaults + bounded binding summaries, 123 focused native tests and 457 browser tests pass; desktop passes and installed bundle updated; export metadata remains follow-up | [Selective diagnostics](work/selective-diagnostics.md) |
| Editor diagnostic grouping | Implemented/reviewed; grouped diagnostic and full bounded GTK integration passes; installed bundle updated | [Diagnostic groups](work/editor-diagnostic-groups.md) |
| Deferred comprehension head diagnostic | Shared validation reviewed; 114 focused tests and corrected finite outcomes probe pass; installed bundle updated | [Head scope](work/collect-head-diagnostic.md) |
| Editor comment toggling | Implemented/reviewed; bounded GTK editing, layout and probe/I/O integration passes; installed bundle updated | [Comments](work/editor-comments.md) |
| Rec builtin reconstruction | Reviewed; 79 probe tests pass; actual tour round trip and installed editor update verified | [Rec source](work/rec-builtin-reconstruction.md) |
| Editor source-context probe diagnostic | Tour failure explained; precise diagnostic reviewed; 76 probe tests pass; installed bundle updated and actual engine checks pass | [Probe diagnostic](work/editor-probe-introduction.md) |
| Native GNOME scratchpad | Implemented; isolated bounded GTK/native probe/I/O suite passes; visible-session allocation stall investigated, reported user-window hang remains unconfirmed | [Desktop](work/desktop-prototype.md) |
| Token-efficient contributor workflow | Implemented; extracted feedback contract passes native/probe and Wasm compilation checks plus independent static review | [Efficiency](work/contributor-efficiency.md) |

The user authorized committing the pending documentation/parity work, pushing to
the Git remote and updating the existing sandbox on 2026-12-11. Stage checks are evidence only for the
source snapshot they tested; do not infer that subsequent edits passed.

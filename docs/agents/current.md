# Current work

Start here for active capability state. Follow the linked record instead of
loading conversation history. Records are current snapshots, not journals.

Significant issues and decisions for human review: [review queue](review-queue.md).

| Capability | Current state | Record |
| --- | --- | --- |
| Quantified cloud comprehensions | Initial finite solving and reusable quantified source implemented/reviewed: 1,071 native and 457 Wasm tests pass (focused collection suite now 33/33); Exfol-written self-parse exceeds its unchanged budget; controlled resource investigation remains open; computed-key grouping/general inverse remain gaps | [Comprehensions](work/cloud-comprehensions.md) |
| Solver feedback and reusable checkpoints | Query-stage checkpoint milestone reviewed: clouds/rows, guards/negation, shared variables and resumed alternatives; 445 Wasm tests pass; four native declaration/module/nominal source-checkpoint gaps remain | [Solver feedback](work/solver-feedback.md) |
| Finite cloud-domain materialization acceptance | Island fixture: concrete lookup/reconstruction pass; eight-row materialization remains failing | [Acceptance](../parity-sprint.md#finite-cloud-domain-inference-acceptance) |
| Reconstructed converse literal comparison | Original mismatch/alpha checks pass; reconstructed mismatch and self-match refuse (two active acceptance failures) | [Acceptance](../parity-sprint.md#converse-self-application-literal-identity-and-reconstruction) |
| Computed finite relation comparison | Inline application materialization aligned with ordinary evaluation; nine focused regressions pass, including capture/context reconstruction | [Acceptance](../parity-sprint.md#converse-self-application-literal-identity-and-reconstruction) |
| Native GNOME scratchpad | Implemented; isolated bounded GTK/native probe/I/O suite passes; visible-session allocation stall investigated, reported user-window hang remains unconfirmed | [Desktop](work/desktop-prototype.md) |
| Token-efficient contributor workflow | Implemented; extracted feedback contract passes native/probe and Wasm compilation checks plus independent static review | [Efficiency](work/contributor-efficiency.md) |

The user authorized committing the pending documentation/parity work, pushing to
the Git remote and updating the existing sandbox on 2026-12-11. Stage checks are evidence only for the
source snapshot they tested; do not infer that subsequent edits passed.

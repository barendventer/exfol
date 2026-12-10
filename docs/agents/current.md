# Current work

Start here for active capability state. Follow the linked record instead of
loading conversation history. Records are current snapshots, not journals.

Significant issues and decisions for human review: [review queue](review-queue.md).

| Capability | Current state | Record |
| --- | --- | --- |
| Solver feedback and reusable checkpoints | Partial implementation; source reconstruction requires a design decision; latest edits need validation/review | [Solver feedback](work/solver-feedback.md) |
| Native GNOME scratchpad | Implemented; highlighted editor, adaptive structured probe and explicit I/O; GTK and process checks pass | [Desktop](work/desktop-prototype.md) |
| Token-efficient contributor workflow | Implemented; extracted feedback contract passes native/probe and Wasm compilation checks plus independent static review | [Efficiency](work/contributor-efficiency.md) |

The working tree contains earlier uncommitted changes. Preserve them. No commit
or publication is currently requested. Stage checks are evidence only for the
source snapshot they tested; do not infer that subsequent edits passed.

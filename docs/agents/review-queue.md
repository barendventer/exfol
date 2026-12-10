# Issues and decisions for user review

Current queue, updated in place. Reporting is separate from explicit user review;
silence is not approval. See the [reporting policy](../agent-workflow.md#proactive-issue-and-decision-reports).

## D1 — Declaration-stage checkpoint source

- **Issue/evidence:** ordinary cloud-wrapped lambda bindings lose required
  refinements; wrapping root declarations in a module changes scope/import
  semantics. See the confirmed counterexample in
  [solver feedback](work/solver-feedback.md#open-findings-and-next-slice).
- **Options:** bring forward planned nonrecursive local declarations with the
  existing binding/refinement behavior, or explicitly leave declaration-stage
  source reconstruction unfinished while retaining exact in-process resumption.
- **Tradeoff/impact:** the first expands the syntax task; the second leaves an
  acknowledged source-round-trip acceptance gap. Neither permits an unsound
  serialization shortcut. Query-stage and other feedback work can proceed.
- **State:** decision needed; dependent syntax work is parked. Raised in chat;
  no user choice recorded.

Internal implementation findings remain in the linked capability records, not
this language-design queue. Maintenance/work-cost observations are tracked in
[the contributor efficiency record](work/contributor-efficiency.md).

## D4 — Shared parser grammar (deferred)

- **Choice:** one Tree-sitter grammar consumed by Haskell and editor tooling, or
  a shared grammar represented in Haskell generating both parser implementations.
- **Trigger:** tree-sitter structural editing or the next substantial syntax work.
  Remind the user then, choose an approach together, and plan that migration.
- **State:** deliberately deferred by the user while syntax is stable. This is a
  roadmap trigger, not a scheduled notification or permission to start migration.

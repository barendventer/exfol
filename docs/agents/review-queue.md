# Issues and decisions for user review

Current queue, updated in place. Reporting is separate from explicit user review;
silence is not approval. See the [reporting policy](../agent-workflow.md#proactive-issue-and-decision-reports).

## D1 — Declaration-stage checkpoint source

- **Issue/evidence:** ordinary cloud-wrapped lambda bindings lose required
  refinements; wrapping root declarations in a module changes scope/import
  semantics. See the confirmed counterexample in
  [solver feedback](work/solver-feedback.md#open-findings-and-next-slices).
- **Options:** bring forward planned nonrecursive local declarations with the
  existing binding/refinement behavior, or explicitly leave declaration-stage
  source reconstruction unfinished while retaining exact in-process resumption.
- **Tradeoff/impact:** the first expands the syntax task; the second leaves an
  acknowledged source-round-trip acceptance gap. Neither permits an unsound
  serialization shortcut. Query-stage and other feedback work can proceed.
- **State:** user approved bringing forward nonrecursive local declarations on
  2026-12-10. Implement the source form with the existing sequential binding and
  refinement semantics; no lambda/module serialization shortcut. The approved form
  `let { declarations } in expression` is implemented and independently reviewed.
  Exfol-written parsing and integration validation are in progress; declaration
  checkpoint reconstruction remains a separate acceptance gap.

Internal implementation findings remain in the linked capability records, not
this language-design queue. Maintenance/work-cost observations are tracked in
[the contributor efficiency record](work/contributor-efficiency.md).

## D4 — Shared parser grammar (deferred)

- **Decision:** on 2026-12-11 the user selected a Haskell-defined shared grammar
  that generates both parser implementations, for a later milestone.
- **Trigger/evidence:** comprehension syntax triggered the requested reminder.
  Keep existing parser/highlighters aligned now; do not couple grammar migration
  to comprehension implementation.
- **State:** direction selected, implementation deferred. Plan the shared grammar
  representation, generation interfaces, precedence/staging tests and editor
  consumer before migration. Tree-sitter integration can consume generated output
  if appropriate; no hand-maintained second semantic parser is authorized.

## D5 — Quantified cloud comprehensions

- **Decision:** the user selected all-satisfying-assignment semantics on
  2026-12-11. `collect head from { constraints; }` denotes the head's image over
  all satisfying comprehension-local assignments, relative to outer captures.
  The constraint body reuses conjunction/negation semantics; no `for` form is
  required. See the [implementation draft](../proposals/cloud-comprehensions.md).
- **Rationale/impact:** exposes quantified collections for relational reasoning,
  including potentially universal collections. A universal collection is not a
  singleton unknown, an empty cloud or a completed finite enumeration. Exfol may
  expose these expressions without an operational rule; unsupported evaluation
  and completeness proofs remain reusable suspensions. Consumers must not treat
  unresolved membership as absent.
- **State:** syntax, finite projection and reusable quantified suspensions are
  implemented and independently reviewed. Native validation: 1,071 examples,
  including 32 comprehension cases and 301 budget cuts; focused collection suite subsequently 33/33. Wasm: 457 passing tests, including its own 301-cut collection matrix and Exfol parser AST cases. Pure Exfol self-parsing currently exceeds its unchanged reduction budget; controlled profiling is requested after grammar optimizations.
  Computed-key reusable grouping, general inverse/universal-membership proofs,
  allocating collections and broader checkpoints remain capability gaps. See
  [current evidence](work/cloud-comprehensions.md). The shared-parser reminder in D4 is triggered by
  this upcoming syntax work; no migration is implicitly authorized.

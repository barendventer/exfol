# Generated source formatting

Objective: make reconstructed probe expressions and code-action replacements readable
without changing their syntax tree, scope, quotation contents or meaning.

Owners: formatter worker owns `Exfol.Next.Format` and its regression suite;
coordinator owns probe/code-action integration, Cabal configuration and validation.
An independent conformance worker reviews the integrated delta before delivery.

API: shared `formatExpression` lays out generated syntax, keeping short expressions
compact and splitting long expressions with indentation. The compact canonical
syntax renderer remains available for existing internal consumers. This is not a
comment-preserving formatter for arbitrary user-authored documents.

Acceptance: parse/format retains the AST, second formatting is stable, long clouds
and nested declarations use multiple lines, and probe/code-action regressions pass.
Validation: 5 formatter, 82 probe and 22 code-action tests pass under the pinned
Nix environment and bounded Cabal test wrapper. Exact AST/stable formatting tests
cover all constructors, escaped tokens and nested declarations. Probe and action
integration tests re-evaluate multiline generated output and compare observable
results. Independent conformance review found no semantic blocker; its output
assembly concern was fixed using fragment accumulation before final checks.
No new GHC warnings. Logs: `/tmp/exfol-format-tests.log` and
`/tmp/exfol-format-actions.log`. Installed Flatpak updated; its actual engine returns multiline reusable source
for a 30-member cloud (32 lines). Build/install log: `/tmp/exfol-format-flatpak.log`.

The formatter traverses finite syntax/documents, with width-bounded group-fit
inspection. Long indivisible tokens may exceed 88 columns. No evaluation or
source-location heuristics occur in layout. Whole-file comment-preserving editing
and configurable layout preferences remain outside this pass.

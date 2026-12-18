# Selective refutation diagnostics

User prioritized reducing diagnostic collection/token noise immediately.
Runtime worker selective_diagnostics owns Evaluation.hs and NextDiagnostics.hs;
root owns Feedback/Probe options, CLI, manifests, existing fixture expectations,
docs and validation/install. Independent conformance reviewer editor_probe_review.
Read-only architecture worker expectation_metadata wrote the separate export
metadata design. Preserve preexisting dirty work and no commit/publication.

## Implemented immediate slice

- Routine proved mismatch, absent lookup and invalid-callee branch proof events
  are disabled by default, before retention. Stop/error/uncertainty evidence stays.
- Probe/Inspection options carry traceRefutations=False; native probe/profile
  accepts --trace-refutations to opt into the existing bounded branch trace.
- Report bounded binding_refuted summaries for already completed outer lexical
  Source bindings whose stored alternatives are empty. Returned {} is successful,
  pending work is not refuted; unrelated nested module history is not traversed.
  This is a truthful loss summary, not an invented failed-branch cause.
- Provenance collection neither solves nor replays code and never changes
  equality, constraints, effects or source. Lists and frame paths remain bounded.

## Explicit remaining scope

Exporter expectations and importer intentional acknowledgements are accepted
policy, NOT implemented by this slice. The module runtime discards declaration
metadata on completion; adding equality-keyed warning tables would be unsound.
See selective-diagnostics-design.md for the required nonsemantic metadata
transport and deduplication work. No unsupported annotation is advertised as
executed. Nested module target loss summaries and losses hidden inside unresolved
contextual values also remain gaps; do not infer their absence from no diagnostic.

## Validation

Five bounded pinned suites in /tmp/exfol-selective-diagnostics.log; tests and
review in progress. Follow with browser rebuild/tests and private-display desktop
checks before installed bundle update. Agent-facing raw JSON must be quiet on
normal successful control-flow examples, rather than merely UI-grouped.

## Focused validation and measurement

Final native run: 11 selective, 81 probe, 17 profiling and 14 profile-process
examples pass. The 74-case feedback suite retains exactly four recorded source
checkpoint acceptance failures; all other 70 pass. Logs:
/tmp/exfol-selective-diagnostics-final.log. Independent conformance and
maintenance review passes after separating invocation trace policy from scoped
proof suppression; quiet-to-traced and traced-to-quiet resume checks pass.

Same island-extension probe result: default 0 diagnostic entries/510 UTF-8 bytes;
explicit trace 32 entries/5,404 bytes and truncation flag. Values/status agree.
This measures response bytes, not agent tokens or total runtime speed.

Actual shared Haskell WebAssembly build and browser suite: 457/457 pass,
/tmp/exfol-selective-browser.log; engine snapshot matches Feedback, Probe and
Evaluation source. Private-display GTK/source editing/native probe/I/O integration
passes, /tmp/exfol-selective-desktop.log, with the same recorded 315/310px narrow
warning. Desktop's ordinary failed lookup now asserts no diagnostic section;
mocked detailed/uncertainty presentation remains tested separately.

Installed bundle update succeeded: /tmp/exfol-selective-flatpak.log, with actual
installed-engine quiet-vs-trace checks. Reopen the editor for the new bundle. Hosted
sandbox was not published and no commit/push was requested.

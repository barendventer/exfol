# Editor probe parameter-introduction diagnostic

Root acts as runtime/tooling owner for a small diagnostic-only fix. Writable
paths: Evaluation.hs, NextProbe.hs, scripts/flatpak, desktop documentation and this
record. Existing profiling changes are preserved. Independent conformance review
checks only this delta against the recorded prior working tree.

The supplied tour file reproduces the installed editor error while probing
`5 => 3`. The query itself succeeds in both installed and current engines with
empty source. The source contains `collect = ?x => {?x};` and executes it in
`outcomes2`. A minimal reproducer is `wrap=?x=>{?x};value=wrap {};`.
The naked RHS introduction reaches a generic shared-evaluator fallback incorrectly
mentioning the I/O prototype. References use `x`; `?x` introduces a parameter.
The installed bundle is also older than the reservation of `collect`; the current
parser correctly rejects that binding name. The user's source is not modified.

Acceptance: closed association probes succeed with valid source; executed naked
introductions explain the introduction/reference distinction without claiming
I/O execution. Preserve the existing input-error classification. Refresh the
installed editor and verify its actual bundled engine, without closing user
windows or modifying their source. No commit or public publication requested.

## Evidence

- `next-probe-tests`: 76 examples, zero failures, bounded through the pinned Nix
  environment; log `/tmp/exfol-editor-introduction-test.log`.
- Independent runtime and Flatpak smoke-test conformance/maintenance review:
  no blocking findings. Existing error classification remains unchanged.
- `scripts/flatpak install` succeeded; the staged bundle tests both name lookup
  and the exact `5 => 3` association, plus ordinary I/O before export.
  Log: `/tmp/exfol-editor-introduction-flatpak.log`.
- Actual updated installed engine: the corrected tour copy returns `(5 => 3)`;
  the minimal bad source returns the precise introduction diagnostic and status 1.
  Flatpak-private `/tmp` required copying only the two fixtures into the existing
  ignored build directory for these checks, without changing sandbox permissions.
- Original tour remains untouched. Reopen existing editor windows to load the
  updated frontend/bundle. No GUI layout or evaluator semantics changed.

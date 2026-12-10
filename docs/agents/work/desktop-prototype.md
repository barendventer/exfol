# Native desktop prototype

- Role: tooling, `docs/agents/roles/tooling.md`; root integrates Nix and launchers.
- Objective: local GNOME source editor and pure expression probe, with a distinct
  explicit native I/O action. No new language semantics or host application logic.
- Worker writable scope: `desktop/`; root: flake, launcher and contributor docs.
  Preserve the existing dirty tree. Independent conformance review required.
- Acceptance: pinned GTK/libadwaita runtime, responsive subprocess UI, source
  open/save, pure versioned JSON inspection, separate I/O execution/cancellation.
- Validation owner: root; build runtime, import/construct GUI, exercise subprocess
  boundary with actual engine, independent review. No full IDE/LSP claim.
- Status: implemented as a small plain-text editor/probe. Native engine build,
  pinned GTK imports, real-display window startup, actual pure probe, standard
  I/O echo/EOF and blocked-input cancellation all pass. The latter checks verify
  child completion and snapshot cleanup. Temporary check scripts are
  `/tmp/exfol-desktop-check.py` and `/tmp/exfol-desktop-cancel.py`.
- Independent source review found and resolved launcher naming, atomic saving,
  close/reaping, output accumulation and invocation-limit issues. Scope remains
  one file, raw JSON, no syntax highlighting/LSP/project model. Heap containment
  is an RTS heap cap, not a total-process memory cap. No visual usability audit
  or claim of full HIG compliance. No commit or publication requested.

## Flatpak packaging

- Root owns `scripts/flatpak`, `desktop/flatpak/`, Nix tool package, launcher alias
  and docs. Independent packaging reviewer examined actual changes read-only.
- Build from pinned Nix native executable, copy/relocate its private ELF libraries
  without exposing host Nix to the sandbox. GUI uses GNOME Platform 51. Local
  unsigned `exfol-local` user remote; no publication or system install.
- Permissions: home read/write, Wayland/fallback X11, graphics/IPC. No network or
  general host filesystem. External paths require explicit Flatpak overrides.
- Review found stale-remote checkout handling; fixed by updating the file URI and
  verifying installed origin. Export testing found SVG validation incompatibility;
  PNG export fixes it. These are packaging details, not language changes.
- Evidence: `/tmp/exfol-flatpak-install2.log`, `.flatpak/probe.json` and exact
  `.flatpak/io.expected`/`io.actual`. User installation, installed GUI smoke and
  installed evaluator probe pass. Repeated install updates the same user app
  successfully (`/tmp/exfol-flatpak-update.log`). Independent correction review
  has no remaining findings. Shell syntax and `git diff --check` pass.
- Maintenance cost: localized ELF relocation is more work than a simple desktop
  shortcut, but removes a host Nix/repository dependency. Build smoke checks cover
  the main ABI/runtime boundary. GNOME runtime upgrades remain periodic upkeep.

## Editor usability slice

- Tooling worker owns `desktop/main.py` and new UI helper modules; root owns
  lexical language definition, dependency/packaging changes, tests and docs.
  Preserve earlier dirty work. No runtime changes or language semantics.
- Acceptance: GtkSourceView highlighting ported from sandbox Next lexical rules;
  side-by-side wide layout, stacked narrow layout; structured expandable results
  preserving probe status distinctions; clear program stdin availability; command
  palette with documented parameters and keyboard shortcuts. Pure probe remains
  independent of explicit I/O. Root validates and updates installed local Flatpak.
- Independent conformance review will check UI feedback against actual JSON and
  subprocess behavior. Layout/hints are lexical assistance, not an LSP or solver.

- Implemented UX evidence: `/tmp/exfol-desktop-ux-test4.log` passes real GTK
  allocation at 1100×800 and 320×480 with fatal GTK criticals, highlighting tags
  and sandbox keyword parity, command search activation, structured status
  distinctions, actual pure probe, native echo/EOF and cancellation/cleanup.
  `test/desktop/check.py` preserves these regressions; launcher: desktop-test.
- Measured corrections: header minimum 451px overflowed a 420px viewport;
  icon buttons fix it. Source FlowBox rows requested 268px height at 320px;
  bounded scrolling plus collapsed idle program input fixes the 480px viewport.
  Two-line status text retains the complete message in its tooltip. No claim of
  actual smartphone packaging or full visual/accessibility audit.
- Installed Flatpak updated successfully (`/tmp/exfol-flatpak-ux-update.log`);
  installed GUI smoke passes with fatal GTK criticals. Final independent source
  review has no required findings. No commit or public publication requested.

## Selection probes and concise controls

- Root owns desktop/main.py, results.py, desktop tests and documentation for this
  slice; independent tooling review requested. Preserve earlier work. No parser,
  solver or language changes. Ctrl+Enter uses exact selected text unless the query
  field is focused; context-menu selection uses the same pure process path.
- Select-text probing uses the file's top-level context, not inferred enclosing
  association scope. Source and query text remain unchanged. Selection action is
  disabled while busy or without a selection. Extra-menu preserves native GTK
  editing actions. Tooltips describe controls, not implementation policies.
- Diagnostic squiggles are deferred: Feedback/Probe expose no structured ranges.
  Do not infer positions from message text. Tree-sitter is feasible editor work,
  with parser-parity tests required; it cannot supply solver scope on its own.
- Validation: `/tmp/exfol-desktop-selection-test3.log` passes exact multiline and
  whitespace selections after Unicode source, query-focus precedence, context-menu
  action activation, fallback, source/query preservation, and previous UI/I/O tests.
  Native mouse interaction is not manually verified. GTK primary-selection ownership
  required correcting a test assumption when focusing the query field. Independent
  review has no blocking findings. Installed update passes in
  `/tmp/exfol-flatpak-selection-update.log`; no commit/publication requested.

## Native probe nominal allocator fix

- Root owns app/Next.hs runProbe, nominal CLI fixture/process tests, desktop
  selection regression and docs. Independent nominal-probe review requested.
  No library semantic changes; preserve earlier dirty work.
- Native probe used allocator-free probeReport, unlike browser probeReportWith.
  Full buffer/module context was already passed. Any evaluated `new` could refuse.
  CLI now injects production Fresh.randomUUID through the existing API, constructing
  nominal data without executing program I/O. The pure library API remains pure
  and deliberately allocator-free unless a provider is supplied.
- Acceptance: module tag aliases work in one context, distinct tags stay distinct,
  query-side new works, and actual selected-text probing with a module tag passes.
  Source read errors and versioned JSON remain unchanged.
- Evidence: `/tmp/exfol-nominal-probe-test.log` passes 68 probe examples including
  three new process regressions. `/tmp/exfol-desktop-nominal-test.log` passes the
  actual selection/module-new case and earlier UI/I/O checks. A nonfatal GTK
  size-request warning remains; there were no GTK criticals. Independent boundary
  review passes with no findings. Installed update passes in
  `/tmp/exfol-flatpak-nominal-update.log`.

## Right-panel controls and view preferences

- Root owns desktop/main.py, results.py, desktop tests/docs. Independent panel
  conformance review requested. No parser, solver or execution semantics changes.
- Source pane is editor only. Probe inputs and their atomic square action group,
  status, results and program input share the adaptive right/lower panel. Remove
  redundant visible labels above the inputs; preserve their tooltips.
- Raw/program input and result sections start expanded and retain user choices
  across probes/runs in the same window, including malformed raw output. Result
  expansion keys describe display roles/positions, not semantic result identity.
  Session persistence across application restarts is not implemented.
- Validation: actual wide/narrow allocations, square grouped buttons, placement,
  preference retention and existing nominal/selection/I/O regressions pass in
  /tmp/exfol-desktop-panel-test.log. Review found one malformed-output reset;
  removed it; actual malformed-protocol subprocess regression passes with the
  full desktop checks in /tmp/exfol-desktop-panel-test2.log. Independent final
  conformance/maintenance review passes with no required findings. Installed
  update passes in /tmp/exfol-flatpak-panel-update.log; installed GUI smoke
  passes with fatal GTK criticals. No commit/public publication requested.

## Focused UX design pass

- Designer/tooling worker owns desktop/main.py, results.py and new
  docs/ui-design-guidelines.md. Root owns tests, integration and docs links.
  Preserve existing dirty work; independent conformance review required.
- Explicit acceptance: Ctrl+Enter hint in selection context menu; focused UX
  improvements preserve accepted layout, concise UI copy, grouped square actions,
  expansion choices and probe/I/O semantics. Guideline document records concrete
  lessons and validation, and is referenced by AGENTS/tooling role for future work.
- Root runs actual wide/narrow GTK and process regressions then updates installed
  Flatpak. No new grammar, evaluator feature or public publication is requested.
- Implemented: explicit menu shortcut hint, accessible control names, retained
  snapshot freshness notice, delayed activity indicator, protocol-error feedback,
  and native result cards with consistent insets. The guideline table records
  each observed issue, preventative rule and validation expectations.
- Actual desktop integration checks pass in
  /tmp/exfol-desktop-design-test.log, including source/query/limit edit and revert,
  selection freshness, malformed response, delayed spinner cancellation, adaptive
  layout, preferences and real evaluator/I/O processes. Captured and inspected
  /tmp/exfol-ux-preview.png from the actual GTK window. Independent conformance
  and maintenance review passes with no confirmed defects. Screen-reader,
  large-text and high-contrast interaction remain unvalidated.
- Updated the installed user Flatpak successfully; build/install log:
  /tmp/exfol-flatpak-design-update.log. Installed GUI smoke passes with
  G_DEBUG=fatal-criticals. Reopen an existing app window to load the update.

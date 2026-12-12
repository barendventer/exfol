# Native desktop prototype

## Desktop stall investigation

The reported GNOME hang/sudden closure has not been reproduced or conclusively
attributed to a particular window. Do not identify the automated test window as
the user's hung window without evidence.

- In a bounded 6 KB result replacement reproduction on the desktop session, a
  100 ms heartbeat continued normally and the console resize callback ran only
  six times in eight seconds. The frame counter remained zero, new result labels
  remained unallocated, and a requested narrow window size was not applied.
  Disabling the console resize callback did not change this. This demonstrates
  missing rendering/allocation in that test, not an event-loop freeze or its cause.
- The same reproduction on private Xvfb had advancing frames, responsive
  heartbeats, correct growth/shrink and wide/narrow rewrapping. The failed visible
  check had not reached the separate 2 MiB streaming test.
- `./scripts/dev desktop-test` now defaults to pinned Xvfb and a private D-Bus
  session without service activation directories. This avoids desktop-session
  frame delivery and host portal activation. `--visible` explicitly exercises
  the user's compositor. The normal desktop launcher is unchanged.
- Both test modes use `scripts/test-bounded` (120 s wall, 768 MiB aggregate cgroup,
  256 MiB GHC heap by default). Test windows identify themselves in the title;
  timeout diagnostics include phase, dimensions, mapping and frame counter.
  Narrow layout checks wait for actual allocation/orientation, not just a size
  request.
- Full isolated GTK/native probe/I/O suite passes, including disclosure growth,
  shrink, width changes, preferences, cancellation and 2 MiB streaming
  (`/tmp/exfol-desktop-isolated.log`). This is not GNOME/Wayland validation.
  Independent conformance/maintenance review found no required changes.
  GTK reports a remaining narrow-width warning: a box requests 315 px with 310 px
  available. The warning is a follow-up layout issue, not evidence of a freeze.

## Expanded-content resizing fix

- Scope: tooling only, `desktop/results.py`, `desktop/main.py` and
  `test/desktop/check.py`; no evaluator or protocol changes. Earlier dirty
  documentation/tests are preserved. Independent conformance/maintenance review
  passes with no required findings.
- Reproduced stale allocation for a long wrapped result in the original read-only
  TextView: measured height grew while its expanded parent retained the old size.
  Read-only result cards now use selectable, plain, monospace wrapping labels with
  native height-for-width measurement. Copy-expression actions are unchanged.
- The streaming console keeps incremental TextView insertion inside a native
  scroller. A coalesced idle callback derives its wrapped end-iterator extent,
  growing/shrinking within 28–320px and scrolling beyond that. Using adjustment
  upper alone would prevent shrinking to less than the old viewport. No duplicate
  console text store or full-string replacement per chunk is introduced.
- Regression before the fix fails (`/tmp/exfol-desktop-resize-before.log`). Final
  actual GTK/native evaluator checks pass (`/tmp/exfol-desktop-resize-final.log`):
  expanded short/long replacement, growth/shrink at wide and narrow widths,
  rewrapping after width/divider changes, retained collapsed preferences, literal
  selectable markup-like text, and a 2 MiB stream with cancellation. Existing
  selection, highlighting, probe, I/O and preference tests remain included.
- A measured full-label console implementation was too slow at the output cap;
  the final native scroller avoids it. Independent stream measurement receives
  2 MiB in about 0.105s with the 100ms UI heartbeat remaining responsive
  (`/tmp/exfol-layout-stream-scrolled.log`). This is one local measurement, not a
  performance guarantee. Hands-on accessibility/theme checks remain unverified.
- Local Flatpak update and packaged probe/I/O checks pass
  (`/tmp/exfol-flatpak-resize-update.log`); installed GTK/probe smoke passes
  (`/tmp/exfol-flatpak-resize-smoke.log`). Reopen existing editor windows to load
  the update. No commit, Git push or public sandbox update was requested for this
  fix. The design guideline records the sizing lesson and validation.


- Role: tooling, `docs/agents/roles/tooling.md`; root integrates Nix and launchers.
- Objective: local GNOME source editor and pure expression probe, with a distinct
  explicit native I/O action. No new language semantics or host application logic.
- Worker writable scope: `desktop/`; root: flake, launcher and contributor docs.
  Preserve the existing dirty tree. Independent conformance review required.
- Acceptance: pinned GTK/libadwaita runtime, responsive subprocess UI, source
  open/save, pure versioned JSON inspection, separate I/O execution/cancellation.
- Validation owner: root; build runtime, import/construct GUI, exercise subprocess
  boundary with actual engine, independent review. No full IDE/LSP claim.
- Status: implemented as a source-highlighted editor/probe with structured results. Native engine build,
  pinned GTK imports, real-display window startup, actual pure probe, standard
  I/O echo/EOF and blocked-input cancellation all pass. The latter checks verify
  child completion and snapshot cleanup. Temporary check scripts are
  `/tmp/exfol-desktop-check.py` and `/tmp/exfol-desktop-cancel.py`.
- Independent source review found and resolved launcher naming, atomic saving,
  close/reaping, output accumulation and invocation-limit issues. Scope remains
  one file with structured results/raw JSON; no LSP or project model. Heap containment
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

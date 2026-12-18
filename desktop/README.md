# Exfol desktop prototype

A small GTK4/libadwaita editor for the **Next** language slice. The Python UI
launches the existing native `exfol-next` CLI; it contains no evaluator or solver.

Launch from the repository with `./scripts/dev desktop`. The pinned desktop
runtime provides Python, PyGObject, GTK4 and libadwaita. For a prebuilt engine,
set `EXFOL_NEXT_EXECUTABLE` to its absolute executable path and invoke
`desktop/main.py` with the pinned Python runtime. The default engine name is
`exfol-next` on PATH. `--smoke-test` constructs and closes a window; it still
requires a graphical display.

Open a local UTF-8 file, edit it, and save with **Save**. **Probe** runs
`probe --limit N FILE EXPRESSION` and displays the complete versioned JSON
report. **Run I/O** explicitly runs `run --standard-io FILE` and executes effects.
It streams combined stdout/stderr; **Send** submits a line, and **Send EOF**
closes standard input. The labelled Program input controls are enabled only
during Run I/O, before EOF; they are not the expression probe input. Neither opening, saving nor probing executes program I/O. Probes provide fresh
UUIDs for `new`, just as the playground does; these are nominal data construction,
not execution of I/O requests. Each probe is a separate evaluation session.

Both actions run an immutable temporary snapshot of the editor buffer in the
source file's directory, using that directory as the subprocess working
directory. An untitled buffer uses the launch working directory. A directory
must therefore be writable, and diagnostic filenames refer to the snapshot.
The actual source file is changed only by Save. Snapshots are removed on normal
completion, launch failure or normal window closure; a killed desktop process
can leave a `.exfol-editor-*.exfol` file behind.

Process output, stdin and completion use asynchronous Gio APIs. **Cancel** kills
the current engine; the completion callback reaps it. Each invocation has a
120-second wall-clock limit, a 2 MiB output limit and the Haskell RTS heap cap
`+RTS -M256m -RTS`. These host limits indicate interruption, never absence or a
semantic result. Override these positive integer limits with `EXFOL_DESKTOP_TIMEOUT` (seconds),
`EXFOL_DESKTOP_OUTPUT_BYTES` and `EXFOL_DESKTOP_HEAP_MIB`.
The heap cap is not a cap on total process memory. A prebuilt
engine must support RTS options (the repository executable does).

The last successfully opened or saved file is restored at startup. Only its path
is stored in `$XDG_STATE_HOME/exfol/editor.json` (normally `~/.local/state/exfol/`);
missing files and invalid state leave an empty editor with an error message.
Closing a modified buffer offers **Save and Exit**, **Discard**, and **Cancel**.
A failed save or dismissed save chooser keeps the editor open.

Source editing uses GtkSourceView with line numbers, indentation and Next syntax
highlighting ported from the sandbox's lexical rules. The Haskell parser remains
authoritative. Tab indents selected lines and Shift+Tab unindents them, using
native GtkSourceView editing and undo. Native completion suggests words from the
current document; these are lexical suggestions without inferred scope or types.
Source and results share a draggable horizontal divider on wide
windows; at 760 pixels and below they stack vertically. Probe and program-input
controls live in the results panel. Inputs wrap independently, while the three
square action buttons move together to a new row. The panel scrolls when needed.
This is desktop adaptation, not a claim of tested
mobile packaging or touch usability.

Probe results show collapsible reconstructed expressions, full stopped work and
diagnostics, with copy-source buttons for available reconstructions. Partial
outputs are labelled as previews, separately from the full reusable computation.
Sections start expanded. Their open/closed choices, including raw JSON and
program input, are remembered between probes and runs in the current window.
Result alternatives retain choices by position, and diagnostics by code; these
are view preferences, not correlations between results. Restarting the app resets
the view preferences. Results
are a snapshot of the submitted buffer, not live analysis while typing.

Use **Commands…** (the command/search icon) or **Ctrl+Shift+P** to search actions.
Arrow keys navigate and Enter selects. Probe configuration focuses the expression
field; Enter there evaluates it. **Ctrl+Enter** probes selected source text when
there is a selection, otherwise it probes the expression field. When the expression
field itself has focus, its contents take precedence over a lingering selection.
The source context menu also offers **Probe selection**. The expression is Exfol source;
the reduction budget is an integer from 0 to 2,000,000,000. These are parameter
hints, not inferred language types. **Ctrl+O** opens and **Ctrl+S** saves. Run I/O is
an explicitly selected effectful action, distinct from configuring a probe.

Selection is submitted verbatim as an expression against the full editor-buffer
snapshot. It does not change the source or replace the expression field. It uses
the file's top-level context, not a captured lexical environment from a selected
subexpression inside an association. Select a self-contained expression or supply
its parameters explicitly. Selecting declarations is not an expression probe.

**Ctrl+/** toggles `#` comments on the selected source lines, or the current
line when there is no selection. The source context menu and Commands list also
provide **Toggle line comments**. Indentation and blank lines are preserved;
when all nonblank selected lines are commented, the action uncomments them.
The edit is one undo step. The shortcut applies only while the source has focus.

The source snapshot is loaded before the query, so an invalid source computation
can prevent even an unrelated literal query from running. In particular, `?x`
introduces a parameter; use `x` to reference it in an output such as `?x => {x}`.
An executed bare introduction is reported explicitly rather than as an I/O error.

Routine failed control-flow matches no longer generate diagnostics by default.
Completed empty top-level source bindings get a bounded summary; stops and errors
retain their diagnostics. Detailed branch traces can be requested through the
CLI with `next-probe --trace-refutations`.

Diagnostics share one collapsible section. Identical entries show a repetition
count; distinct details and any truncation notice remain available inside it.
The section starts collapsed for successful results and remembers your expansion
choice between probes. Raw JSON retains the original entries.

The current probe JSON has diagnostic codes, messages, paths, variables and
obligations, but no structured source ranges. Refutation/overlap squiggles await
the diagnostic support that can identify the correct submitted source span;
the editor does not guess positions from names or diagnostic prose.

Tree-sitter is a feasible future editor component for selection expansion,
folding and syntax-aware navigation. The explicit precedence and delimiters can
be represented in its grammar DSL. It would remain lexical/syntactic tooling,
with differential tests against the Haskell parser (including quotation,
annotations, application versus products, and incomplete source). A syntax tree
alone does not recover the solver's local scope or prove a binding refuted.
No tree-sitter grammar is implemented by this change.

This is an editor/probe prototype, not a full IDE: one file/process, no project
model, semantic completion, LSP, debugger, autosave or unsaved-buffer recovery. File
reading/saving is synchronous. There is no Save As for an already named file.
Standard I/O uses pipes rather than a terminal; program-side buffering can delay
output. The console combines stderr/stdout. Probe results appear after completion.
Run I/O uses the driver's standard vocabulary; pure probes use the supplied source.

Run `./scripts/dev desktop-test` in a graphical session for widget, highlighting,
layout and actual evaluator/I/O boundary checks. This opens temporary test windows.

## Flatpak and desktop launcher

On a Linux desktop with Nix and Flatpak installed:

```sh
./scripts/dev flatpak
# Equivalent: ./scripts/flatpak install
```

This builds and installs (or updates) **Exfol** for the current user. It appears
in GNOME Applications and can be pinned to the dash. Run the same command after
source changes; restart an already open app to use the new version.

```sh
./scripts/flatpak build             # Build only
flatpak run org.exfol.Editor        # Launch installed app
flatpak uninstall --user org.exfol.Editor
```

The bundle is `.flatpak/org.exfol.Editor.flatpak`; the local update repository
is `.flatpak/repo`. Keep that repository for updates. The `exfol-local` user
remote follows the checkout used by the install script, so another checkout can
replace the local development installation. An installation from a different
origin is rejected rather than silently replaced. No public remote is published.
A recipient can install the bundle with `flatpak install --user PATH.flatpak`
and obtain the GNOME runtime from Flathub if needed. The build script uses the
installed GNOME 51 Platform (or installs it from a configured Flathub remote).
It needs no Flatpak SDK or flatpak-builder: compilation uses the pinned Nix
Haskell environment; the resulting evaluator and its private ELF dependencies
are bundled. Running the installed app needs neither Nix nor this checkout.
The runtime branch is fixed, but Flatpak base updates are not content-pinned;
this is a reproducible development recipe, not a bit-identical release claim.

The app can read/write your home directory, including through explicit Exfol
I/O. It has Wayland/X11 and graphics access, but no network or general host
filesystem permission. To work elsewhere, grant a specific directory:

```sh
flatpak override --user --filesystem=/path/to/projects org.exfol.Editor
```

The desktop shortcut is exported by Flatpak. If GNOME does not see a first user
Flatpak installation, log out and back in to refresh the session's export paths.

## UX feedback and guidelines

The selection context menu shows Ctrl+Enter. Retained results show a snapshot
notice when relevant source, expression or limit inputs change; editing does not
rerun evaluation. Longer operations show a delayed activity spinner, and malformed
probe responses leave an explicit error with raw output available. Entries and
icon actions have accessible names without adding redundant visible labels.

Read [UI design guidelines](../docs/ui-design-guidelines.md) before extending the
interface, and record new usability lessons there.

Choose **Code actions…** from the source context menu or command list for a
selected expression, a binding name, a whole binding declaration, or a cursor on
a binding name. Binding actions use the declaration's complete right-hand side
and its surrounding module context. The evaluator supplies both the replacement
and its exact target range; the binding name stays unchanged. Review the original
expression and replacement, then explicitly apply it. Applying is one undo step.
Cancel keeps the source unchanged. Source edits invalidate the preview. The
request remains pinned when focus or selection moves to the menu or preview.
Finding actions uses the existing asynchronous bounded process runner and does
not execute program effects. Core action choices remain visible for valid
expressions. A result with no further core reduction is an ordinary no-op;
stopped work explains the specific obstacle. Unavailable specialist evaluation
leaves its syntax opaque. Parse errors and stale source are reported separately.
Only a supplied replacement can be applied; an unchanged expression never creates
an edit merely to make an action available.

**Expand selection to expression** asks the shared parser for the smallest
expression enclosing the cursor or current selection. Repeating it expands to a
larger expression where one exists. It only changes the selection; source edits
or cursor movement while the request runs invalidate its reply. Character offsets
follow GTK's Unicode character indexing.

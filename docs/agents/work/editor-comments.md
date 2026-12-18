# Desktop selection comments

User requests commenting/uncommenting editor selections. Tooling worker
`comment_toggle` owns desktop/main.py and test/desktop/check.py; root owns review,
documentation, pinned integration checks and installed bundle update. Preserve
existing profiling and reconstruction dirty work. No language/evaluator changes.

Acceptance: Ctrl+/ and discoverable source context-menu/command entry toggle #
line comments, current line if no selection. Keep indentation and blank lines;
exclude a final line touched only at its start. Mixed lines are commented as one
group. Retain cursor/selection and make the change one undo operation. Shortcuts
must not edit the source when a different field is focused. Actual GTK wide and
narrow layout plus existing native probe/I/O integration must remain passing.

Implemented by the tooling worker; independently reviewed by root. Review caught
and corrected no-op undo coverage and whitespace drift on repeated comment
toggling. Insert `# `; remove `#` plus one optional following space. Existing
bare `#comment` normalizes to `# comment` when commented again. Changes stay in
the source editor, using actual GtkSource character offsets and grouped edits;
no new dependencies or semantic APIs.

The bounded pinned `desktop-test` passes against real GTK widgets and evaluator
processes (`/tmp/exfol-editor-comments-test.log`): mixed/all-commented lines,
Unicode/tabs/blanks, boundary and reverse selections, undo/redo, no-op empty line,
source-only accelerator, explicit popup/palette action, wide/narrow layouts and
existing probe/I/O behavior. The previously recorded 315px request in a 310px
narrow content area remains; no new layout issue. This is private-display testing,
not a new real-compositor or screen-reader validation.

Installed bundle update succeeded, including sandboxed probe/I/O smoke checks
(`/tmp/exfol-editor-comments-flatpak.log`). Reopen an existing editor window to
load the new frontend.
No source commit or public publication requested.

# Editor authoring conveniences

Scope: native desktop file restoration, save-before-exit, selection indentation
and lexical completion. No solver/runtime behavior changes. Tooling worker
`editor_authoring` owns desktop/main.py, test/desktop/check.py and desktop/README.md;
root owns integration validation, independent review, guidelines and this record.
Existing unrelated dirty changes must be preserved. No commit or publication.

Acceptance: restore only the last successfully opened/saved local UTF-8 path,
handle missing/unreadable files and malformed/unwritable state gracefully; saving
before close/open continues only on successful save, with cancellation/failure
retaining edits. Use native GtkSource indentation/completion where possible;
completion is lexical assistance, never semantic proof. Isolate test state from
real session preferences. Check real GTK editing, undo/focus and existing
wide/narrow probe/I/O integration through the pinned bounded desktop suite.

Implemented by the tooling worker and independently reviewed by root. Native
GtkSource `indent_on_tab` and a document CompletionWords provider avoid a custom
editing/ghost-text model. Completion is a popup, not inline ghost suggestions;
no domain/scope inference is claimed. Persistence uses private atomic Gio writes
under XDG_STATE_HOME/exfol/editor.json. Failed persistence does not prevent a
successful source save. Only successful saves invoke the exit continuation.
Review found and fixed malformed state containing an embedded NUL path; startup
now reports the problem instead of throwing from file loading.

Initial pinned bounded GTK integration passed (/tmp/exfol-authoring-test.log).
Final malformed-path regression run also passed (/tmp/exfol-authoring-final.log). Actual native buffers cover
restoration/dirty guard/missing file/corrupt state, save failure and native chooser
cancellation, successful save continuation, indentation/unindent and one-step undo,
plus existing wide/narrow probe/I/O behavior. Provider registration is exercised;
actual completion-popup acceptance has not been automated. This is isolated Xvfb
evidence, not a real-compositor or screen-reader audit. Existing 315px/310px narrow
layout warning remains. No runtime tests needed for this frontend-only change.


Installed user Flatpak updated successfully (/tmp/exfol-authoring-flatpak.log),
including actual sandbox payload probe and I/O smoke checks. Reopen an existing
window to load these changes. No repository commit or public publication.

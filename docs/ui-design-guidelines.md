# Desktop interface design guidelines

Apply these rules to desktop features before implementation and review. User
preferences take precedence over general platform recommendations. Keep language
semantics in shared evaluator APIs; interface text should explain what a control
does. Preserve all probe outcomes and copy only reconstruction actually supplied
by the evaluator.

## Established interaction choices

Keep the three square probe/run/cancel buttons together as one wrapping unit.
Place probe controls in the right pane, or the lower pane at narrow widths. Use
placeholders as the visible entry labels, with separate accessible names. Keep
icon actions, concise control-specific tooltips, and current-window expander state.
Retain the existing initial expansion defaults. Avoid introducing new labels,
policy explanations, or automatic execution to solve layout problems.

## Issues found and rules applied

| Observed issue | Rule for future features | Applied change and evidence to check |
| --- | --- | --- |
| The selection context menu hid the existing keyboard shortcut. | Display shortcuts where actions are discovered; avoid registering competing handlers for a context-sensitive shortcut. | `Probe selection (Ctrl+Enter)` shows a concise explicit hint because the separate selection action has no accelerator registration. Ctrl+Enter remains registered only on the context-sensitive probe action. Check the actual menu and source/query focus routing. |
| Placeholder labels disappear during entry, and icon actions can have weak accessible names. | Give entries and icon buttons concise accessible names independently of visible labels. Include useful activation hints in tooltips. | Source, expression, step limit, input, output, and icon actions expose accessible labels. Expression and input tooltips mention Enter. Check names through GTK accessibility properties and screen-reader interaction. |
| Retained output could look current after edits. | Associate displayed output with its invocation inputs. Show a separate snapshot warning when those inputs differ; preserve the displayed data and do not run automatically. | `result_inputs` retains source plus applicable query and limit. `stale_notice` compares current inputs on changes, including changes while a process runs. Selection probes ignore unrelated query changes; program runs ignore probe controls. Check edit/revert, selection and run cases. |
| Long operations had only static text, and malformed JSON could finish as a normal exit. | Show ongoing activity near status without invented progress; report protocol failures separately from evaluator outcomes. Keep raw output available. | A single spinner appears after three seconds and is removed on completion. Malformed or non-object probe JSON produces an explicit response-reading error. Check cancellation, fast completion, slow completion, malformed output and process cleanup. |
| Expanded result sections lacked a clear content boundary and inset. | Use native styles and consistent spacing rather than custom colors. Preserve readable selectable source and existing expansion choices. | Result expanders use the native `card` style with inset text and copy controls. Check narrow widths, light/dark/high-contrast themes and long expressions. |
| Expanded sections retained stale heights when a new result was a long wrapped line. | Test allocated height after content replacement and width changes, without toggling disclosures. Use height-for-width widgets for read-only cards and native scrolling for large streaming text. | Selectable, literal wrapping labels size result cards naturally. The console retains an incremental TextView inside a scroller, growing from its wrapped extent up to 320px before scrolling. A coalesced idle measurement permits shrinking too; adjustment upper bounds alone retain the old viewport height. Actual wide/narrow growth, shrinkage, rewrapping, collapsed preferences and a 2 MiB stream/cancel case are covered in `test/desktop/check.py`. |

The changes above are implementation evidence, not a claim that a visual or
assistive-technology audit has passed. The desktop integration suite is maintained
in `test/desktop/check.py`; actual check results belong in the active
[desktop work record](agents/work/desktop-prototype.md). Native screen-reader,
large-text and high-contrast interaction require hands-on validation before
claiming full accessibility coverage.

## Diagnostic density

Keep diagnostics in one disclosure rather than one card per emitted entry. Combine
only exact duplicate payloads, label their observed repetition counts, preserve
distinct paths/variables/obligations and keep the complete raw response available.
Put truncation notices inside that disclosure. Start successful/constrained
results with diagnostics collapsed; surface them for unsuccessful/stopped results.
Retain the user's expansion choice across probes using a presentation-role key,
not a diagnostic code shared by multiple independent expanders. Test high-volume
repetition, same-code differing details, truncation, preferences and actual
wide/narrow geometry. Diagnostic counts describe reported entries, not the number
of semantic alternatives or proofs.

## Source editing actions

Line-oriented editing acts on the selected lines, or the current line without a
selection. A selection ending exactly at the next line's start excludes that
line. Preserve indentation, blank lines and selection direction; group the edit
as one undo step. Source-specific shortcuts must not change source while another
input has focus. Expose the action and shortcut in the source context menu and
command list. Validate actual GtkSource buffers, selection boundaries, reversed
selections, undo and focus routing alongside existing wide/narrow integration.

## Design references

The [GNOME HIG accessibility guidance](https://developer.gnome.org/hig/guidelines/accessibility.html)
requires descriptive accessible names and recommends keyboard, large-text,
high-contrast and screen-reader checks. Its
[tooltip guidance](https://developer.gnome.org/hig/patterns/feedback/tooltips.html)
recommends short useful hints, while warning against relying on hover text for
essential information. The
[spinner guidance](https://developer.gnome.org/hig/patterns/feedback/spinners.html)
supports delayed activity feedback close to the operation; an evaluator without
measurable progress must not invent a percentage. Follow
[standard keyboard conventions](https://developer.gnome.org/hig/reference/keyboard.html)
for file actions and expose application-specific shortcuts at their action entry
points.

## Disclosure alignment

Sibling result, console and program-input disclosures share the same leading
edge. Put content indentation inside each expander rather than applying different
outer margins. Actual wide-layout allocation checks compare Program input with
the raw-result disclosure; retain the narrow-layout checks when extending them.

## GUI test isolation and rendering readiness

Automated desktop checks use a private display/session by default and identify
all temporary windows as tests. Use `./scripts/dev desktop-test --visible` for an
explicit real-compositor check. Bound the entire test process tree, including
native probe children. A passing isolated run does not establish compositor
compatibility. Wait for actual allocation and responsive layout before asserting
geometry; requesting a window size is not evidence it was applied. On timeout,
report the test phase, mapping, dimensions and frame counter. A responsive timer
with no rendering frames must not be reported as an established event-loop hang.

Validated with short/6 KB result replacements, wide/narrow rewrapping and the
full native probe/I/O test including 2 MiB streaming on private Xvfb. A remaining
315 px request in a 310 px narrow content area is recorded for follow-up.

## Language vocabulary in editors

New syntax must update CodeMirror completion/highlighting and GtkSource keywords
alongside the shared parser. Verify actual highlight tags, not only matching
keyword lists. Where the VS Code grammar assists both prototype and Next source,
do not mark implemented vocabulary from either slice as unsupported; lexical
assistance is not a semantic rejection mechanism. Comprehension work validated
`collect`/`from` in GTK and TextMate and corrected stale prototype keyword flags
found by the full-example highlighter checks. The later shared Haskell grammar
milestone should reduce these manually synchronized vocabulary lists.

## Authoring continuity

Remember only successfully opened or saved file paths; startup restoration must
fail gracefully without replacing existing edits. Session preferences are not
unsaved-buffer recovery. A save-and-exit action continues closing only after
successful saving; cancellation and write failure retain the window and edits.
Test preferences in an isolated state directory so GUI checks cannot change the
user's next startup file.

Prefer native GtkSource indentation and lexical completion before custom editor
rendering. Completion suggestions do not imply solver knowledge or validity.
Keep indentation available when no completion is active, preserve one-step undo
for selected-line edits, and use the native completion interaction rather than
silently overriding Right Arrow navigation. Inline ghost completion remains a
separate enhancement requiring cursor, accessibility and acceptance testing.

## Contextual source actions

Discover source actions through the context menu and action palette. Use shared
parser ranges for expression selection; do not infer syntax or variable scope
from bracket heuristics. Selection expansion does not certify semantic context.
Code actions must refer to exact source and character offsets, with stale-source
guards. Pin code-action targets when requested: GTK primary-selection ownership
can clear source selection as menus or selectable previews gain focus. Cursor
changes must still invalidate asynchronous selection-expansion replies. In particular, a reducible substring inside a
quotation must not be treated as an ordinary evaluation position.

Preview backend-authored replacements and require explicit Apply. Insert the
backend's grouped expression verbatim to preserve token boundaries (replacing
`(1)` in `f(1)` with bare `1` would create `f1`). Group deletion and insertion as
one undo action. Cancellation does not edit. Keep equivalent replacement distinct
from candidate selection/refinement; unsupported contexts should explain why no
action is available, not silently fall back to a different operation.

Core actions use the selected expression’s parser-derived lexical frames and
retain existing variable identities. They never execute specialist effects or
silently close open relations/modules. Native mouse/tree handles and source-aware goal
contexts remain later work. Validate Unicode ranges, cursor/selection changes,
quotation exclusions, adjacency, preview cancellation and undo/redo.

Declaration binding names are code-action targets too: a cursor/name selection
or whole declaration selection asks for actions on the full RHS. Backend responses
must specify the actual replacement range; never assume it is the queried range.
Show the original expression alongside its replacement. Validate target bounds
against the immutable source revision before creating edit marks. Keep declaration
names, annotations, `=` and terminators outside the edit. Scope-dependent RHSs
remain unavailable until the semantic context API can certify them.

Do not expose internal certification/fragment terminology as a product error.
A valid expression can have a core evaluation result with no edit: distinguish
“No further core reduction” from a specific suspended operation or resource stop.
Unavailable specialist interpretation leaves symbolic descriptions opaque; it
must not be conflated with invalid source. Keep an explicit non-edit result row
and never enable Apply for null replacement data. The loaded source is the
provider’s context; unresolved support for a particular scope is an implementation
gap, not context the user must supply.

## Generated source layout

Use the shared syntax formatter for generated reusable expressions and replacement
previews. Keep short expressions compact and break long structures with indentation.
Formatting must preserve the parsed expression, including quotations and grouping;
it must not reorder alternatives or substitute a display-only abbreviation for
reusable source. Whole-document formatting must preserve comments before it can
be offered as an authoring action.

Preview text inside a selectable code-action row must not claim pointer or text
selection: clicking the code should select the option. Original/replacement code
labels are nonselectable and pass pointer targeting to the row. Retain explicit
Apply and one-step undo; result views outside option rows may remain selectable.

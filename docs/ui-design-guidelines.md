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

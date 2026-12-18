# Contextual editor code actions and expression selection

## Current implementation

Native source actions use the shared parser/evaluator. The source menu and action
palette expose expression expansion and core reduction. Cursor/name/whole-binding
requests resolve to the full RHS; actions return explicit Unicode-character edit
ranges. Preview shows the original expression and replacement. All source edits
are one undo/redo step, and source revisions invalidate pending edits even after
edit/undo. Code-action targets stay pinned when GTK menu/preview focus clears the
live selection; selection-expansion replies still track cursor changes.

Core action requests carry parser-derived preceding declarations, module/let
scopes and enclosing simple association parameters. They do not evaluate an
isolated query in an empty program or reject a syntax allowlist. Existing logical
variables reconstruct as references to the visible original bindings. Enclosing
let-body preparation retains introductions in sibling fields. New generated
logical names use goal_0, goal_1, skipping occupied names.

Core-only reduction leaves specialist operations opaque and never executes
external I/O. Literal quotations remain data. Results explicitly distinguish
completed progress, no further core reduction, and stopped work with a specific
reason. Non-edit outcomes have null replacements and cannot enable Apply. Exact
syntax positions whose contextual reduction is not implemented retain a stopped
core result; incomplete selections get a helpful expansion instruction. No
certification/fragment vocabulary is displayed as a product error.

## Safety and remaining boundaries

Replacement reification accepts extraction references only from completed source
bindings, never known leaves of unfinished work. Nominal aliases must be direct,
singleton values; ambiguous aliases cannot add outputs. Hidden existing logical
identities without a safe reference stop reconstruction rather than turning into
fresh variables. A full residual is required for partial-progress replacement;
known-output previews never stand in for unfinished alternatives.

Selected introduction-bearing subexpressions currently retain the original work:
removing such an introduction could break sibling correlations. Complex enclosing
association patterns and comprehension-local scopes likewise produce specific
stopped results. Some budget stops lack a reconstructible full checkpoint and
retain the original source. These are runtime acceptance gaps, not missing user
input. General candidate/refinement actions and closing open modules remain
future work with explicitly different semantics from equivalent replacement.

Frames preserve lexical declaration prefixes; they do not claim to incorporate
all refinements discovered in later module declarations. Retaining original
references preserves those dependencies in rewritten source, but full current
module snapshot inference remains further work. Selection of literal syntax
inside a quotation is distinct from reducing a quoted value.

Parser instrumentation is opt-in. Normal parsing uses the same grammar without
range collection or repeated remaining-input scans. Range queries currently have
quadratic worst-case cost and remain under process containment. No second parser
or application algorithm lives in the frontend.

## Ownership and evidence

Parser/context: selection_lexical_context; runtime: contextual_action_runtime;
UI: contextual_action_ui; root owns integration and final safety fixes;
context_actions_review provides independent conformance review. Earlier workers
implemented range, binding and pinning slices. Preserve unrelated dirty work.
No repository commit or public publication is authorized for this task.

Current bounded checks pass: 21 core-action tests (including CLI), 12 selection,
8 lexical-context, 657 Next and 81 probe tests: 779 total
(/tmp/exfol-context-actions-verified-tests.log). The final syntax-position outcome
adjustment passes all 21 action tests (/tmp/exfol-context-actions-final.log).
Independent review found introduction and ambiguous/pending alias defects; exact
regressions now pass, and final fix review found no further concrete blocker.
No new GHC warnings in the final native validation.

Additional bounded boundary checks pass: 17 profiling, 49 residual and 95 required
first-order round-trip tests (/tmp/exfol-context-actions-boundaries.log), bringing
the tested native total to 940. Updated GTK validation passes
(/tmp/exfol-context-actions-desktop.log), including no-edit outcome rows and
existing pinned-target, undo, adaptive-layout and real probe/I/O checks. Installed
bundle update passed (/tmp/exfol-context-actions-flatpak.log). An actual installed-engine smoke check targets `answer` in `identity = ?x => x; answer = identity 7;` and returns `(7)` for the RHS range, confirming module-context lookup and binding targeting. Native GUI checks use private Xvfb, not a compositor
or screen-reader audit. The existing 315px request/310px narrow-layout warning
remains tracked.

Maintenance evidence: adding parser/context API fields rebuilds the large Next
Evaluation module, dominating these iteration cycles; a stable parser/context
interface can reduce repeated invalidation. Correctness review and identity
counterexamples, not speculative refactoring, determined the implementation.

## Preview option targeting

Original/replacement labels inside action rows are nonselectable and do not
receive pointer targeting, so clicking multiline code selects its option rather
than starting text selection. The bounded real GTK suite validates these widget
properties, selectable options, Apply, cancel, stale targets and undo; it passes
(`/tmp/exfol-preview-row-test.log`). Installed bundle updated successfully (`/tmp/exfol-preview-row-install.log`).

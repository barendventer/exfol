# Desktop diagnostic grouping

User screenshot shows repeated proved_mismatch cards overwhelming successful
output. Tooling worker diagnostic_groups owns desktop/results.py and
 test/desktop/check.py. Root owns independent review, documentation, sole pinned
validation and installed bundle update. Preserve previous dirty work.

Acceptance: one Diagnostics section, exact duplicate entries summarized with
counts, distinct payloads remain distinguishable and keep all currently displayed
message/path/variable/obligation fields. No evaluator/solver changes or report JSON
mutation. Raw JSON retains every original diagnostic. Truncation is explicit in
the section. Default collapsed for success/constrained, expanded for other
outcomes, preserving the user's per-window expansion preference across probes.
Literal selectable height-for-width rendering remains; diagnostics have no
expression copy action.

Actual GTK regressions must cover repeated and distinct paths, truncation and
fallback messages, preference retention, existing wide/narrow allocation and
native probe/I/O integration. No commit/public publication requested; update the
installed desktop after checks and review.

Implementation: one literal selectable label inside a single existing section.
Exact full payload equality groups repeats; count fields are separate, leaving
response dictionaries unchanged. Root independent correctness/maintenance review
passes: no semantic API changes, no new dependency/state except one presentation
preference key. The bounded diagnostic list makes the direct equality grouping
proportionate; no unmeasured optimization introduced.

Validation: pinned bounded desktop integration passes in
/tmp/exfol-diagnostic-groups-test.log, including the new 32-repeat/distinct-path,
truncation/fallback, literal text, response nonmutation, default/preference tests
and existing wide/narrow layout, source editing and actual native probe/I/O.
The existing 315px request at 310px narrow width remains; no new GTK criticals.
Real-compositor/screen-reader coverage not newly established. Installed bundle
update succeeded, including sandboxed probe/I/O smoke checks; log
/tmp/exfol-diagnostic-groups-flatpak.log. Reopen existing windows to load it.

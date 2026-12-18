# Deferred comprehension head diagnostics

User reports `missing association binder during reconstruction` inspecting a
callable with `collect ?outcome from {...}`. Accepted comprehension scoping
introduces locals only in body clauses; the head references those locals.
Execution had a specific invalid-head check, but deferred reconstruction tried
printing the unscoped introduction and emitted an implementation error.

Root runtime owner changes only Evaluation.hs and NextComprehensions.hs for this
fix; independent reviewer editor_probe_review reads the actual delta. Shared
checkCollectionHead uses the existing expressionLocalNames ownership traversal,
including nested callable boundaries. Both source paths and execution validate
before trying to print/run the head. Invalid source remains invalid input, not
absence or an invented successful value. Traversal is finite, no solver changes.

Tests cover malformed deferred callable diagnostics and corrected body-binder
reconstruction/reapplication. Pinned bounded suites running in
/tmp/exfol-collect-head-diagnostic.log. Preserve all previous dirty work; no user
source edits, commits or public publication. Update installed editor after checks.

Evidence: 79 probe and 35 comprehension examples pass; independent correctness
and maintenance review passes. The corrected outcomes3 uses `has island allIslands`
and `collect outcome from { ?outcome: has outcome allIslands; ... }`. Tested with
ordinary Exfol subset helper: reconstruction available; full island returns
`{{}; {"wolf"}; {"wolf";"cabbage"}; {"goat"}; {"cabbage"}}`.
This is application source tested without host application logic. Original tour
was not edited. No general subset-domain inference gap was closed by this change.

Installed editor update succeeded, including staged probe/I/O smoke checks; log
`/tmp/exfol-collect-head-flatpak.log`. Reopen the editor to load the update.

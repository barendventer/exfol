# Guard existence with unfinished alternatives

## Assignment and acceptance

Baseline: `746b4b8`. Runtime owner `guard_runtime` writes
`src/Exfol/Next/Evaluation.hs` and owns native builds until handoff. The coordinator
owns tests, documentation and browser integration. `guard_review` independently
reviews the runtime change. No publication is assigned.

A known answer can prove existence without completing all other alternatives.
For example, with `f=free`, `7:...{9;f(1)}` should return `7`, and
`7:not ...{9;f(1)}` should have no outputs. An empty cloud returned as a value is
also a successful witness. Reordering alternatives must not change these results.

The proof must distinguish conditional from unconditional success. Known answers
must cover the current logical world before unfinished alternatives can be ignored
for a definedness decision. Otherwise retain the full unresolved obligation and
its constraints. Positive and negative guard reconstruction tests refine the
remaining variables into worlds where the guard succeeds and where it fails.

Complete-product guards require compatible field existence. An existence proof
must not replace an unfinished product by a chosen tuple or treat incompatible
field contexts as independent witnesses. A sound unresolved result is permitted
when the supported analysis cannot prove joint absence.

Allocator regressions require a guarded construction to run once when its
condition is already established. Ordinary construction and inspection must still
retain unfinished cloud membership; this increment concerns existence only.

Run all checks with the pinned Nix toolchain and `scripts/test-bounded`. Required
evidence includes module, residual, nominal and constraint regressions, canonical
reconstruction, a finite termination argument and independent review. Full native,
prelude, doctest and actual WebAssembly verification follows focused acceptance.

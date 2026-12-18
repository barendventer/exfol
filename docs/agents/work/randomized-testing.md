# Opt-in randomized properties

Owner: coordinator (test tooling). Independent static review: quickcheck_review,
approved after an initial duplicate stability check was replaced with an Exfol
semantic equality match. Existing evaluator changes remain a separate incomplete
callable-narrowing task; this slice changes no language semantics.

Five QuickCheck properties use shared Next probe APIs: ground reconstruction
meaning and canonical second reconstruction; redundant member guards under an
existing outer guard; closed guard conjunction laws; association alpha-renaming
and identity; finite table lookup against a set reference. Generators/shrinking
stay finite. Refusal/stopped work fails rather than being discarded. Positive
sample counts are required. Each property starts with the printed seed
independently, and line-buffered output preserves replay data on interruption.

Isolation: a manual Cabal flag defaults off. `test` and `next-test` explicitly
turn it off; `randomized-test` enables it. The pinned Nix shell includes optional
test dependencies, while ordinary Nix package checks leave the flag off. No
Nix pins changed. Existing process containment applies. See development.md for
commands. Discovered failures should become deterministic regressions.

Evidence: strengthened properties passed 5 x 200 with seed 22 and its separate
replay: `.agent-logs/quickcheck-replay-44w2c1db/output.log`. Deterministic isolation:
`.agent-logs/quickcheck-isolation-byp9w1p9/output.log`, 5 formatting tests pass with
the randomized flag disabled. No compiler warnings/resource exhaustion. Final
fresh random sampling after line-buffering change passed 5 x 200:
`.agent-logs/quickcheck-final-xdncl6b2/output.log`.

Coverage limits: initial laws use closed conditions, not arbitrary symbolic
constraint equivalence/shared-variable contexts. This is an extensible foundation,
not evidence that outstanding parity acceptance gaps are resolved.

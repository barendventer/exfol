# Exfol contributor guidance

Read `docs/requirements.md`, `docs/roadmap.md`, and `docs/implementation-approach.md`
before changing semantics. `docs/syntax-and-examples.md` is a proposal and semantic
example collection, not an implemented grammar. The current Haskell core is a
representation skeleton, not a solver or interpreter.

## Implementation style

- Prefer GADT declarations, explicit signatures, qualified imports, and clear names.
- Document invariants and algorithms with Haddock and executable doctests.
- Explain unfamiliar techniques using the author's Haskell/F#/C# background.
- Preserve correlations in joint constraints. Constraint normal form is deferred.
- Do not derive structural equality and present it as extensional or alpha equality.
- Keep diagnostic provenance outside semantic relation/constraint data.
- Analyzer termination is mandatory; document a termination argument for solver
  extensions. Symbolic recursion is returned data, not recursive definition execution.
- Evaluate `then` and `else` eagerly at compile time in this first pass.

## Development commands

Use the pinned Nix environment through `./scripts/dev`:

- `./scripts/dev build`
- `./scripts/dev test` (includes doctests)
- `./scripts/dev doctest`
- `./scripts/dev check` (Nix package checks)
- `./scripts/dev docs`
- `./scripts/dev repl`
- `./scripts/dev editor`

Do not fall back silently to a globally installed toolchain. If Nix or another
required tool is unavailable, state what could and could not be checked. Never
claim tests passed merely because source checking succeeded. Commit a generated
`flake.lock` when Nix is available; do not fabricate its hashes.

# Exfol contributor guidance

Read `docs/requirements.md`, `docs/roadmap.md`, and `docs/implementation-approach.md`
before changing semantics. `docs/syntax-and-examples.md` documents the implemented parser slice
and intended semantic examples. The general Core is a representation skeleton;
the separate Evaluator implements finite/cofinite tables, first-order symbolic
rules, and checked definitions. Exfol.Pattern has implicit local rule binders and
an occurs-checked unifier; this does not validate raw Core.Association values. Read docs/evaluation.md for its exact support boundary.

## Implementation style

- Keep built-in nonrelational values distinct from relations. `then` never
  implicitly pipes or lifts them. `this` is reserved without evaluation semantics.
  Programmer-defined data families use relations over existing value categories.
- Preserve closure: any admitted value, including relations and singleton
  associations, may appear on either side of an association. Restrict eager
  expression features rather than exclude value families when preserving
  terminating mandatory analysis.
- `higher-order-tests` contains deliberate failing acceptance cases for required
  functionality. Do not mark them pending or assert that unsupported errors are
  the desired behavior. Report these failures separately from regressions.

- Keep documentation current; delete superseded descriptions and leave historical
  evolution to Git history. Clearly distinguish implemented behavior from plans.
- Favor correctness over optimization until measured performance problems justify
  added complexity. Prefer derived information and enforced invariants over
  independently maintained redundant fields; do not assume a traversal is too
  expensive without evidence.
- The current Association constructor is unchecked: producers and transformations
  must preserve local/captured variable scope across input, output, and constraints,
  including nested binders. See the binder-safety milestone in docs/roadmap.md.
- Prefer GADT declarations, explicit signatures, qualified imports, and clear names.
  Import standard class operators such as `(<|>)` unqualified where that improves
  readability, from their defining abstraction (for example Control.Applicative).
- Document invariants and algorithms with Haddock and executable doctests.
- Use Hspec for regression tests, with useful expected/actual diagnostics and
  descriptive examples. Preserve exhaustive reference checks and report their
  failing inputs rather than combining them into an opaque Boolean.
- Explain unfamiliar techniques using the author's Haskell/F#/C# background.
- Preserve correlations in joint constraints. Constraint normal form is deferred.
- Do not derive structural equality and present it as extensional or alpha equality.
  Assertions use explicit proof results; differing symbolic rule representations
  can be unproved, never silently unequal. Preserve complete alternative-set
  comparison and the distinction between failed lookup and returned empty values.
- Keep CLI integration tests at the process boundary, using `.exfol` fixtures and
  expected output. Cover failure exit codes and diagnostics as well as success.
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
- `./scripts/dev parse examples/booleans.exfol`
- `./scripts/dev eval examples/evaluation.exfol`
- `./scripts/dev verify examples/assertions.exfol`
- `./scripts/dev editor`

Do not fall back silently to a globally installed toolchain. If Nix or another
required tool is unavailable, state what could and could not be checked. Never
claim tests passed merely because source checking succeeded. Keep the checked-in
`flake.lock` synchronized with dependency pins; regenerate hashes with Nix.

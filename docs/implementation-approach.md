# Prototype implementation approach

Use Haskell for the initial prototype, with GHC and Cabal provided through Nix. This meets the author's
existing experience while providing a direct representation of syntax trees,
symbolic constraints, and relational transformations. The initial scaffold now
pins Nixpkgs in `flake.nix` and `flake.lock`; the x86_64-linux editor package has
built successfully, while full developer-shell validation remains outstanding. See
[development instructions](development.md) for commands and validation limits.

## Reproducible development environment

- Use Nix to pin the toolchain and dependencies and provide the developer shell.
  Keep GHC, Cabal, Haskell Language Server (HLS), and test tooling compatible within
  that environment. Do not rely on a globally installed Haskell toolchain.
- Provide a documented build and test entry point alongside the development shell;
  verify both using the pinned environment when implementation begins.
- Provide `vscodeWithExtensions` with Haskell, Nix, and Codex support, launched
  inside the developer shell via `./scripts/dev editor`. Workspace tasks use the
  same launcher for builds and tests. The flake pins immutable dependencies;
  generate its lock file and verify it on a machine with Nix.

## Readable implementation

- Prefer GADT declarations where appropriate for values, association patterns,
  constraints, and diagnostics, with explicit pattern matching. Use indices when
  they express useful implementation invariants rather than inventing a type
  system for Exfol values. Begin with an initial encoding so definitions can be
  inspected and transformed directly.
- Prefer qualified imports and explicit names. Use clear module names or aliases;
  avoid obscuring meaning merely to shorten identifiers. Broad unqualified imports
  should not be the default.
- Use small named functions with signatures and explicit data flow. Introduce
  advanced abstractions only when a concrete need justifies them; explain their
  purpose and an ordinary alternative when teaching new techniques.
- Keep the finite-table reference semantics clear and separate from symbolic
  constraint machinery. Preserve eager compile-time composition and overlay.
- Make termination arguments visible beside solver/normalization algorithms:
  finite worklists, structural descent, or another stated decreasing measure.
  Haskell's type system does not by itself prove the analyzer terminates.
- Add parsing after core operations can be exercised through the Haskell API.
  Parser combinators fit the author's background; select a library when needed.
- Keep allocation and runtime effects explicit. Separate diagnostic provenance
  from the relation members used by equality and other semantic operations.

## Documentation and tests

- Document public operations with Haddock descriptions and executable doctests,
  covering ordinary use and important boundary cases.
- Turn the semantic examples into executable regression tests as their features
  are implemented. Include invalid definitions and expected diagnostics.
- Add property tests for relational laws and comparisons with finite reference
  semantics, especially correlated constraints, reversal, exclusions, and branch
  elimination. Doctests illustrate behavior; they do not replace these checks.
- Provide reproducible build/test instructions, including how to run doctests.
- Explain new implementation concepts using the author's Haskell, F#, and C#
  experience. The author is willing to learn other tools when they materially
  improve the experiment; familiarity is a preference, not a restriction.

## Why not begin with another language?

Prolog is a useful comparison for unification and constraints, but adopting its
ordinary search and negation behavior would not establish Exfol's terminating
analysis contract. A Haskell implementation can make the supported solver rules
explicit without requiring a new host language at the same time. Other languages
or external solvers remain options if concrete experiments justify them.

References: [Haskell tooling](https://www.haskell.org/get-started/) and
[doctest](https://hackage-content.haskell.org/package/doctest).

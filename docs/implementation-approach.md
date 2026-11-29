# Prototype implementation approach

Use Haskell for the initial prototype, with GHC and Cabal provided through Nix. This meets the author's
existing experience while providing a direct representation of syntax trees,
symbolic constraints, and relational transformations. The project
pins Nixpkgs in `flake.nix` and `flake.lock`; the x86_64-linux editor package has
built successfully, while full developer-shell validation remains outstanding. See
[development instructions](development.md) for commands and validation limits.

## Reproducible development environment

- Use Nix to pin the toolchain and dependencies and provide the developer shell.
  Keep GHC, Cabal, Haskell Language Server (HLS), and test tooling compatible within
  that environment. Do not rely on a globally installed Haskell toolchain.
- Provide a documented build and test entry point alongside the development shell;
  verify both using the pinned environment as implementation progresses.
- Provide `vscodeWithExtensions` with Haskell, Nix, and Codex support, launched
  inside the developer shell via `./scripts/dev editor`. Workspace tasks use the
  same launcher for builds and tests. The flake pins immutable dependencies;
  keep its checked-in lock file synchronized with those pins.

## Readable implementation

- Favor correctness over optimization until actual, measured performance issues
  justify optimization. Derive redundant information by traversal when practical;
  prefer encapsulation or representations that enforce invariants over relying on
  callers to update parallel fields consistently.
- Association scope is a known unchecked invariant in the initial skeleton.
  Traversing input/output alone is insufficient: constraints can mention variables,
  nested rules bind their own variables, and outer references must remain captured
  rather than be rebound. Resolve the scope representation before implementing
  general Core association transformations; the evaluator uses a separate private
  representation. Do not optimize binder bookkeeping prematurely.
- Prefer GADT declarations where appropriate for values, association patterns,
  constraints, and diagnostics, with explicit pattern matching. Use indices when
  they express useful implementation invariants rather than inventing a type
  system for Exfol values. Begin with an initial encoding so definitions can be
  inspected and transformed directly.
- Prefer qualified imports and explicit names. Use clear module names or aliases;
  avoid obscuring meaning merely to shorten identifiers. Broad unqualified imports
  should not be the default. Standard class operators such as `(<|>)` may be
  imported unqualified from their defining abstraction when that improves clarity.
- The scoped constraint library uses a rank-2 builder and existential bundles,
  analogous to `ST`, to prevent variable handles escaping their scope. Nominal
  roles prevent coercions between scopes. Whole-context import explicitly
  freshens binders, preserving correlations; this is separate from solving.
  Future imports and explicit re-exports must use sealed, independent logical
  contexts under the [module policy](module-boundaries.md). Ordinary imports
  preserve nominal tags; explicit generative instances replace local declaration
  identities consistently while preserving dependency-owned tags. Keep instance
  creation separate from cache loading or rechecking.
- Use small named functions with signatures and explicit data flow. Introduce
  advanced abstractions only when a concrete need justifies them; explain their
  purpose and an ordinary alternative when teaching new techniques.
- Keep the finite-table reference semantics clear and separate from symbolic
  constraint machinery. `Exfol.Evaluator.Table` owns the abstract `Table a` type;
  smart constructors preserve canonical rows, and consumers only receive a
  read-only view. `TableRelation` wraps a `Table Value`; table operations cannot
  receive symbolic rules through their signatures. Preserve eager compile-time
  composition and overlay.
- Keep evaluator ownership explicit: `Runtime` alone updates logical allocation,
  nominal-effect caches, and saved checkpoints; `Context` combines joint
  constraints; `Expression` traverses finite syntax; `Operation` operates on resolved values;
  `Guard` constructs finite scoped exclusions; `Resume` visits saved work once;
  `Bindings` handles declarations
  and final checks. `Types`, `Value`, and `Result` supply package-private
  representations and pure observation. See [the module map](evaluator-architecture.md).
  Internal constructors are not public library exports. Public-boundary contract
  tests protect effects, scope, correlations, and checking across extractions.
- Make termination arguments visible beside solver/normalization algorithms:
  finite worklists, structural descent, or another stated decreasing measure.
  Haskell's type system does not by itself prove the analyzer terminates.
- Use Parsec parser combinators for the surface syntax. Keep source locations
  and separate parsing from name resolution and evaluation.
- Keep allocation and runtime effects explicit. Separate diagnostic provenance
  from the relation members used by equality and other semantic operations.

## Documentation and tests

- Use Hspec for regression and behavioral tests, with descriptions and direct
  expected/actual assertions. Keep doctests for executable documentation.
  Exhaustive reference cases should identify their inputs on failure; do not
  collapse them into one opaque Boolean assertion.
- Document public operations with Haddock descriptions and executable doctests,
  covering ordinary use and important boundary cases.
- Maintain subprocess integration tests from Exfol source files through parsing,
  evaluation, and CLI output. Compare successful stdout exactly and verify exit
  status, stderr, and absence of partial results on failure.
- Turn the semantic examples into executable regression tests as their features
  are implemented. Include invalid definitions and expected diagnostics.
- Keep the explicitly requested higher-order acceptance suite active before its
  features are implemented. Missing functionality produces real failures, not
  pending cases or expected unsupported errors; distinguish these requirements
  from regressions in the supported fragment when reporting results.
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

See [lexical captures](captures.md) for implemented enclosing-scope references,
shared logical captures, nonrecursive supporting bindings and their termination argument.

## Candidate intermediate language

The existing multi-kind evaluator remains the working prototype. The
[relational-foundation design](relational-foundations.md) considers retaining it
as a specialized intermediate language under relational source encodings. Do not
remove primitive categories before specifying lowering, public reconstruction,
literal equality and constraint preservation. Compare accelerated execution with
small exhaustive relational references; compact arithmetic definitions must not
be expanded into enormous tables for reflection. This investigation revisits the
eager-materialization policy, not the meaning of `then` or `else`.

# Developing the prototype

The library provides core representations, a source-located surface syntax tree,
and a parser/evaluator for finite/cofinite tables and first-order symbolic rules.
Structural matching and unification are supported; general residual constraints
remain planned. Start with
[Exfol.Evaluator](../src/Exfol/Evaluator.hs) and [evaluation documentation](evaluation.md).
Constructor comments describe invariants not yet enforced by smart constructors.

## Nix environment

Use Nix with `nix-command` and `flakes` enabled. `flake.nix` selects an immutable
Nixpkgs revision and obtains GHC, Cabal, HLS, and doctest from the same Haskell
package set. A global GHC installation is not required. This is a Cabal project,
so HLS can discover the library without a separate `hie.yaml`.

```sh
nix develop
cabal test all --offline --test-show-details=direct
cabal haddock
```

Outside the shell, `nix build` builds the package and runs its tests.
`nix flake check` checks the package for the current system. The Cabal package is
converted with `callCabal2nix`, which uses import-from-derivation.
For an untracked working copy, use `nix develop path:.` / `nix build path:.`, or
stage the project files before using Git-backed flake commands: Git flakes omit
untracked files. The checked-in `flake.lock` records the pinned dependencies.

Run just the executable documentation examples in the developer shell:

```sh
doctest -isrc src/Exfol/Core.hs src/Exfol/Parser.hs src/Exfol/Evaluator.hs src/Exfol/Fresh.hs
```

The `documentation` Cabal test suite runs these same doctests. The `parser-tests`
suite uses Hspec to check grouping, malformed syntax, locations, and all example files. The `core-tests`
suite checks representation-level distinctions. `evaluator-tests` checks eager
operations and errors, including exhaustive small-relation reference comparisons.
The `integration-tests` suite invokes the built `exfol` executable as a subprocess
against `.exfol` files, checking exact successful stdout, diagnostic fragments,
exit status, and absence of partial output on failure. Cabal supplies the executable
through an internal build-tool dependency; Nix's direct Setup runner supplies the
fresh build path via `EXFOL_TEST_EXECUTABLE`. No separately installed Exfol is needed.
Golden fixtures live in `test/integration/` and are included in source distributions.
Each process has a timeout. Run just this suite inside `nix develop` with
`cabal test integration-tests --offline --test-show-details=direct`.

All regression suites use Hspec; executable documentation remains in the
separate doctest suite. To filter an individual suite inside `nix develop`, run:

```sh
cabal test evaluator-tests --offline --test-show-details=direct --test-options='--match converse'
```

## Common tasks and VS Code

Run these commands from the repository root. When invoked by its absolute path,
the launcher also works from other directories; it resolves paths relative to the
repository and enters the pinned Nix shell when needed:

```sh
./scripts/dev shell
./scripts/dev build
./scripts/dev test
./scripts/dev doctest
./scripts/dev docs
./scripts/dev repl
./scripts/dev parse examples/booleans.exfol
./scripts/dev eval examples/evaluation.exfol
./scripts/dev verify examples/assertions.exfol
./scripts/dev inspect examples/residuals.exfol 'accept(x)'
./scripts/dev check
./scripts/dev editor
```

`./scripts/dev lock` regenerates lock metadata when updating the pinned inputs. These commands use a `path:`
flake reference so new, untracked source files are included. Both the shell and
editor are built from the pinned package set. VS Code is proprietary; the flake
explicitly permits unfree packages for this project environment.

The editor includes Haskell language support, HLS integration, Nix IDE with the
`nil` language server and `nixfmt`, and the official Codex extension. Workspace
settings select the HLS on PATH rather than letting the extension download a
separate toolchain. VS Code tasks mirror the launcher commands; use **Terminal →
Run Build Task** or **Terminal → Run Task** for tests, doctests, Nix checks,
documentation, or the REPL.

The local extension in `editor/exfol` registers `.exfol` files with TextMate
highlighting, comments, brackets, and automatic pair insertion. It is included in
the managed editor; rebuild/relaunch `./scripts/dev editor` to pick up grammar
changes. It provides syntax coloring, not Exfol completion, diagnostics, or a
language server. `nix flake check` tests token scopes with VS Code's actual
TextMate/Oniguruma engines and tokenizes every example file.

The editor is also available as `nix build path:.#editor`. Codex is pinned in
`nix/codex-extension.nix` to version `26.51120.50957`, with independently fetched
SHA-256 hashes for Linux x64, Linux ARM64, and macOS ARM64. The other extensions
are pinned through Nixpkgs. Updating the managed extensions means updating these
Nix pins, not installing into the read-only Nix extension directory. The initial
Codex download is roughly 350 MB per platform. Only your platform is selected.

The editor launcher uses a dedicated user-data directory under
`${XDG_DATA_HOME:-$HOME/.local/share}/exfol/vscode`. This avoids attaching to a
running editor with a different PATH. Trust this repository when prompted if you
want its language services and tasks to run. No trust or approval bypass is set.

Open the Codex sidebar and sign in to continue with Codex in the editor. This
setup does not copy this conversation into a new IDE chat. Ask Codex to read
`AGENTS.md`, `docs/requirements.md`, and `docs/roadmap.md`; those files preserve the
project's decisions and conventions. Authentication remains outside the repository.
See [the official Codex IDE setup](https://learn.chatgpt.com/docs/codex/ide).

On non-NixOS Linux, the graphical editor may additionally need host graphics/GUI
integration appropriate to the machine. The shell and command-line tasks do not
require a graphical session. Editor launch has not been validated on this host.

## Validation status

`higher-order-tests` is an executable acceptance suite with deliberate failures
for functionality still missing from the evaluator. It reads complete programs
and expected results from `test/higher-order/`; failures are not marked pending or
converted into expected unsupported errors. All fixtures are also parsed by
`parser-tests`. Consequently `./scripts/dev test` and Nix package checks are
expected to fail until these requirements are implemented. Run the acceptance
suite alone inside the pinned shell with:

```sh
cabal test higher-order-tests --offline --test-show-details=direct
```

Current x86_64-linux Nix test results: all 21 acceptance programs parse; fifteen
of the 25 acceptance tests pass and ten fail on missing evaluator support. The passing
cases cover all currently implemented value families in association positions,
returned relations, singleton associations, extensional finite relation keys,
and alpha-renamed identity keys. Closed symbolic relation keys and transport are supported. Parameterized
application and output-mapping builders remain failing requirements. Parameterized
composition and overlay constructors are implemented. Captures have
a separate regression suite, including shared contexts and source reconstruction.
The seventeen supported suites (core, parser, evaluator, equality, residual results,
CLI integration, constraint scopes, structural solving, constrained results,
exclusions, binding inference, refactor contracts, resumption, reusable inspection, captures, parameterized combinations, and doctests) pass. The equality suite separates literal assertion mismatches from unprovable
semantic comparisons; integration tests exercise assertions through CLI check
and eval modes. Strict/permissive source forms for diagnostic equalities remain
planned. The package check fails because of `higher-order-tests`.

`round-trip-tests` passes its active CLI integration cases for reusable inspection,
including finite/cofinite/guarded relations, nominal restoration, explicit and
output-only constraints, correlated solution alternatives, and text escapes.
The suite checks meaning preservation through probes and stable reconstruction;
[the invariant](inspection-round-trip.md) remains mandatory as values and operations
grow. Run it separately with:

```sh
cabal test round-trip-tests --offline --test-show-details=direct
```

It is part of the normal aggregate test run. Only `higher-order-tests` currently
contains deliberate failures; do not confuse those with supported-suite regressions.

To check the currently implemented fragment separately, run:

```sh
cabal test core-tests parser-tests evaluator-tests equality-tests residual-tests integration-tests constraint-tests solver-tests constrained-tests exclusion-tests binding-tests refactor-tests resumption-tests round-trip-tests documentation --offline --test-show-details=direct
```

The x86_64-linux editor package builds successfully with Nix, including archive
unpacking and native executable patching for the pinned Codex extension. The
Marketplace's pinned response is gzip-encoded despite its `.vsix` suffix; the
package explicitly decompresses it before unzipping, retaining the original
verified download hash. Its decoded ZIP passed a full member integrity check and
its manifest identifies the expected extension and version.

`flake.lock` records the pinned input. The test-suite results above distinguish
implemented behavior from unmet acceptance requirements. The highlighting test
has passed using VS Code's actual
TextMate/Oniguruma engines. Other platforms, graphical editor launch, Codex
authentication, and HLS operation have not been verified. Interactive developer-shell
validation remains outstanding. Shell syntax, task/settings JSON, and launcher
help/error handling also pass their checks.

Licensing and distribution metadata are not selected yet. `cabal check` reports
release metadata issues; this repository is a local experiment, not a release.

## Mobile playground

`./scripts/dev playground-build` compiles the shared Haskell parser/evaluator to
WebAssembly, builds the CodeMirror UI, and runs the browser-engine tests.
`./scripts/dev playground-serve` serves it at `http://127.0.0.1:4173` for local
preview. The private Sites deployment provides HTTPS access from other devices
without leaving this preview server running. See the [playground documentation](../sites/exfol-playground/README.md)
for the browser adapter, reproducibility, source snapshots, and host limits.

The browser toolchain is an optional flake output; native builds and the regular
Haskell developer shell do not install it. Browser Cabal dependencies have their
own freeze file. The `Fresh.Source` capability is platform-independent, while the
native and browser entry points supply their own cryptographic UUID providers.

Use `./scripts/dev explain examples/symbolic-domains.exfol 'outsidePrimary([1,1])'`
for optional branch-elimination records. Explicit saved-work resumption is a
library API; see [the contract](resumption.md).

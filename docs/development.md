# Developing the prototype

The review-stage library defines representation only: no parser, solver, relation
operations, or evaluator is implemented. Start with [Exfol.Core](../src/Exfol/Core.hs).
Constructor comments describe invariants not yet enforced by smart constructors.

## Nix environment

Use Nix with `nix-command` and `flakes` enabled. `flake.nix` selects an immutable
Nixpkgs revision and obtains GHC, Cabal, HLS, and doctest from the same Haskell
package set. A global GHC installation is not required. This is a Cabal project,
so HLS can discover the library without a separate `hie.yaml`.

```sh
nix flake lock
nix develop
cabal test all --offline --test-show-details=direct
cabal haddock
```

Outside the shell, `nix build` builds the package and runs its tests.
`nix flake check` checks the package for the current system. The Cabal package is
converted with `callCabal2nix`, which uses import-from-derivation.
For an untracked working copy, use `nix develop path:.` / `nix build path:.`, or
stage the project files before using Git-backed flake commands: Git flakes omit
untracked files. Commit the generated lock file when available.

Run just the executable documentation examples in the developer shell:

```sh
doctest -isrc src/Exfol/Core.hs
```

The `documentation` Cabal test suite runs these same doctests. The `core-tests`
suite checks representation-level distinctions, not yet Exfol's relational laws.
Those laws need executable operations before they can be meaningfully tested.

## Common tasks and VS Code

The launcher works from any directory and enters the pinned Nix shell when needed:

```sh
./scripts/dev shell
./scripts/dev build
./scripts/dev test
./scripts/dev doctest
./scripts/dev docs
./scripts/dev repl
./scripts/dev check
./scripts/dev editor
```

`./scripts/dev lock` generates the lock metadata. These commands use a `path:`
flake reference so new, untracked source files are included. Both the shell and
editor are built from the pinned package set. VS Code is proprietary; the flake
explicitly permits unfree packages for this project environment.

The editor includes Haskell language support, HLS integration, Nix IDE with the
`nil` language server and `nixfmt`, and the official Codex extension. Workspace
settings select the HLS on PATH rather than letting the extension download a
separate toolchain. VS Code tasks mirror the launcher commands; use **Terminal →
Run Build Task** or **Terminal → Run Task** for tests, doctests, Nix checks,
documentation, or the REPL.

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

The x86_64-linux editor package builds successfully with Nix, including archive
unpacking and native executable patching for the pinned Codex extension. The
Marketplace's pinned response is gzip-encoded despite its `.vsix` suffix; the
package explicitly decompresses it before unzipping, retaining the original
verified download hash. Its decoded ZIP passed a full member integrity check and
its manifest identifies the expected extension and version.

`flake.lock` now records the pinned input. Nix was found in the store even though
it is absent from the authoring shell's PATH. Other platforms, graphical editor
launch, Codex authentication, and HLS operation have not been verified. The full
Haskell developer shell and test suites have not yet been validated through Nix.
Shell syntax, task/settings JSON, launcher help/error handling, and host GHC source
checking passed; no passing doctest run is claimed.

Licensing and distribution metadata are not selected yet. `cabal check` reports
release metadata issues; this repository is a local experiment, not a release.

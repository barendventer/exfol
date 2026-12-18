# Developing the prototype

For delegated work, start with [agent responsibilities and handoffs](agent-workflow.md)
and the [agent tooling guide](agent-tooling.md).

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
./scripts/dev test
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
./scripts/dev doctest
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
`cabal test integration-tests -j1 --offline --test-show-details=direct --test-wrapper="$PWD/scripts/test-bounded"`.

All regression suites use Hspec; executable documentation remains in the
separate doctest suite. To filter an individual suite inside `nix develop`, run:

```sh
cabal test evaluator-tests -j1 --offline --test-show-details=direct \
  --test-wrapper="$PWD/scripts/test-bounded" --test-options='--match converse'
```

## Test resource limits

### Concise output for agents

Keep full build/test output on disk and return a bounded summary:

```sh
./scripts/dev agent-check build -- ./scripts/dev build
./scripts/dev agent-check test -- ./scripts/dev next-test
./scripts/dev agent-check focused -- cabal test next-probe-tests -j1 --offline \
  --test-show-details=direct --test-wrapper="$PWD/scripts/test-bounded"
./scripts/dev agent-log test                         # last 30 lines
./scripts/dev agent-log test --match 'expected:'     # selected lines, with numbers
./scripts/dev agent-log --file LOG_PATH --start 120 --lines 30
./scripts/dev agent-check tooling -- ./scripts/dev agent-check-test
```

`agent-check` preserves the command's exit code, records its arguments, working
directory, elapsed time and full combined stdout/stderr, and prints selected suite
totals, warning/failure evidence and log locations. It runs the command once and
does not execute an LLM to summarize it. `.agent-logs/` is ignored by Git; each run
has `output.log`, `run.json` and `summary.txt`. Atomic `latest.json` and label
pointers support follow-up reads; use a run-specific file path for durable evidence
and concurrent work. Logs are local and remain until explicitly removed.
Set `EXFOL_CHECK_LOG_DIR` to choose another directory. On interruption the wrapper
forwards termination to its command process group and records a nonzero status when it can;
a forced kill of the wrapper itself may leave an unfinished run record.

Excerpts default to 30 lines, allow at most 80, and clip long lines. Full logs
remain unchanged, including very long JSON values. Summary extraction and matching
inspect at most the first 8 KiB of each physical line; use ordinary file tools for
details deeper inside a long JSON line. Summary extraction streams
the log with bounded memory; unfamiliar output may require a targeted excerpt.
Read the original log with ordinary file tools when a clipped line itself is
needed. No recognized test totals means exactly that; successful command exit
alone does not establish test execution. Invocation metadata is not a source
snapshot: freeze sources and record the validated revision separately.

This only changes presentation. Retain Cabal's process-boundary setup and the
resource containment below. Pure JSON probes, interactive commands and ordinary
terminal launches keep their existing output; agents explicitly use the wrapper
for noisy validation by default.

### Process containment

Use the launcher or the explicit wrapper above rather than an uncontained test
executable. A constraint-suite regression exhausted approximately 25.2 GiB of
resident memory before the kernel killed it; a reduction counter alone does not
bound host allocation or recursive environment traversal.

`test`, `next-test`, `next-prelude-test` and `doctest` now use bounded execution.
Cabal suites run serially. Each suite and its subprocesses have an aggregate
768 MiB cgroup memory limit, no swap allowance, a 256 MiB GHC heap ceiling per
Haskell process and a 120-second wall timeout. Compilation is outside the
per-suite wrapper. Haskell executables are linked with `-rtsopts` so CLI children
inherit the test heap limit; normal CLI launches do not acquire a default heap
limit from this change.

The default runner requires a working user systemd manager and fails before
starting a test if containment is unavailable. It does not silently fall back to
an unbounded run. Other environments can explicitly select
`EXFOL_TEST_LIMIT_MODE=heap`, which provides the GHC heap ceiling and process-group
timeout but **not** aggregate memory containment. The runner prints this weaker
guarantee. Native/non-Haskell allocations are not covered by a GHC heap ceiling.

Override limits with `EXFOL_TEST_TIMEOUT_SECONDS`, `EXFOL_TEST_MEMORY_MB` and
`EXFOL_TEST_HEAP_MB`. For example, a focused investigation can use a ten-second
wall limit without changing normal test defaults. A timeout, heap overflow or
cgroup termination fails the test run as an infrastructure/resource error; it
never establishes that an Exfol expression has no solutions or that an assertion
passed. Cooperative evaluator checkpoints are a separate mechanism; their
implementation and current source-reconstruction limits are described below.

### Detailed Next feedback (implementation in progress)

`./scripts/dev next-probe --limit 1000 FILE EXPRESSION` requests a cooperative
reduction allowance. The default remains 20,000,000. This is separate from the
hard host limits above; it does not bound all memory use or replace containment.
The additive version-1 probe report carries structured diagnostics separately
from values and residual source. Existing library `probe`/`renderJSON` wrappers
retain their compatibility contract.

The shared detailed API exposes opaque in-process checkpoints and a resume
operation. Completed nominal allocations survive resumption. Full ordinary-source
reconstruction of cooperative checkpoints remains an active acceptance gap;
consult the [work record](agents/work/solver-feedback.md) before relying on it.
The dedicated `next-feedback-tests` suite is included in `./scripts/dev next-test`
and can also be selected directly through Cabal. Diagnostic defaults are 32
entries and eight frames, configurable in the shared Haskell probe options.

`scripts/test-bounded-smoke` checks containment and timeout cleanup with tiny
controlled child processes. Nix package checks invoked directly by Setup do not
use Cabal's launcher wrapper; do not assume they have these aggregate limits.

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

The next iteration has required standard-library acceptance tests in
`next-prelude-tests`, runnable with `./scripts/dev next-prelude-test`. They use
actual Exfol `then`, `else` and `converse` definitions, explicit import fixtures
and isolated core capability checks. All 28 current cases pass through actual module execution, finite inverse
matching and reusable closure reconstruction. New required gaps must remain
failing acceptance, never pending tests or expected-error success. `./scripts/dev next-test` runs the supported bootstrap
regression slice; `./scripts/dev test` also includes required acceptance suites.
Passing the former does not mean parity or prelude completion.


`higher-order-tests` is an executable acceptance suite for relation values,
composition, captures and bounded parameterized application. All current cases pass.
Fixtures are also parsed by `parser-tests`; new unsupported requirements must
remain ordinary failures rather than pending or expected errors. Run the acceptance
suite alone inside the pinned shell with:

```sh
cabal test higher-order-tests --offline --test-show-details=direct
```

The original prototype has a passing native regression baseline, including its
higher-order and process-boundary cases. This does not describe the next-version
acceptance suite: all 28 current prelude cases pass. The supported next-version regression slice
has 614 passing cases, including 22 module and 12 nominal I/O cases.
The property suite covers every finite relation on two values and every finite
exception set from two inputs to three outputs over an identity background.
The property, induction and module implementations have not yet been checked by `nix flake check`.
The supported slice includes literal relation keys, captures, composition/overlay
builders and bounded parameterized application/output mapping. Calls into
call-bearing targets remain residual. Strict/permissive source forms for
diagnostic equalities remain planned.

`round-trip-tests` passes its active CLI integration cases for reusable inspection,
including finite/cofinite/guarded relations, nominal restoration, explicit and
output-only constraints, correlated solution alternatives, and text escapes.
The suite checks meaning preservation through probes and stable reconstruction;
[the invariant](inspection-round-trip.md) remains mandatory as values and operations
grow. Run it separately with:

```sh
cabal test round-trip-tests --offline --test-show-details=direct
```

It is part of the normal aggregate test run. The original prototype's current higher-order acceptance cases are included in
its passing baseline; next-version prelude acceptance remains incomplete.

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

## Sealed module commands

```sh
./scripts/dev compile examples/modules/config.exfol examples/modules/config.exfolm
./scripts/dev eval examples/modules/main.exfol
# Optional selected export names follow the output artifact:
./scripts/dev compile examples/modules/config.exfol /tmp/config.exfolm value pair read
```

Source imports ending in `.exfol` build their dependency graph through the root
`compile` command. Explicit artifact imports still require an existing artifact.
Unchanged source/export/dependency-interface inputs reuse the artifact and its
nominal identities; dependency provenance changes alone do not invalidate importers. The module suite tests freshening,
sealing, hidden constraints and reconstruction; CLI integration tests cover cache
reuse, invalidation, and imports without dependency source. See
[module boundaries](module-boundaries.md) for format and implementation limits.

## Active library-operator experiment

The 22 established native suites were validated separately. The additional
`library-operator-tests` suite currently has 262 passing and 774 failing acceptance
cases, so `cabal test all` is no longer green. These failures expose missing eager
materialization and parameterized absence guards; they are not expected-error
assertions or regressions in existing supported behavior. See
[the experiment and commands](library-operators.md).

The source-graph example can be built in one command:

```sh
./scripts/dev compile examples/modules/source-imports.exfol examples/modules/source-imports.exfolm
./scripts/dev eval examples/modules/source-imports.exfol
```

Evaluation loads compiled interfaces only. Compilation rejects dependency cycles,
including canonical-path aliases, and atomically replaces successfully checked
artifacts. Targeted verification of the graph work passes 103 CLI integration
examples and 21 module examples, with no GHC warnings. The separate active
library-operator acceptance failures remain unchanged.

Generative imports also pass all 274 browser engine tests. Build the demonstration
with `./scripts/dev compile examples/modules/generative.exfol examples/modules/generative.exfolm`,
then run `./scripts/dev eval examples/modules/generative.exfol`.

## Native GNOME scratchpad

On Linux, run `./scripts/dev desktop`. This builds the shared `exfol-next`
executable in the pinned developer environment, then launches a GTK4/libadwaita
editor using a separate pinned desktop runtime. The first launch may download
GNOME dependencies. This is a small interactive prototype, not an LSP or debugger.

Open or save local `.exfol` files, enter an expression and select **Probe**.
The probe runs against a temporary snapshot of the editor buffer and displays
versioned JSON from the existing shared evaluator, including its stopped status
and diagnostics. Missing reconstruction support remains a language-tooling gap;
the desktop app does not manufacture source or results. **Run I/O** is a separate
explicit action using the existing standard terminal/file driver. Relative file
paths use the opened file's directory (the repository directory for an untitled
buffer). Only run source whose requested file effects you intend to execute.

See [desktop usage and limitations](../desktop/README.md). The app does not
change the language, implement filesystem search logic or add host parsers.

## Evaluator profiling

Use `./scripts/dev next-profile [--limit N] FILE EXPRESSION` for a bounded pure
JSON cost report. `+RTS -s -RTS` adds native allocation/GC statistics on stderr.
See [profiling boundaries and comparisons](profiling.md).

## Randomized property testing

QuickCheck sampling is opt-in and separate from the deterministic regression
suites (including the older `property-tests`, which checks relation properties).
The manual Cabal flag `randomized-tests` defaults to off, so ordinary `test`,
`next-test`, and Nix package checks do not run randomized sampling. The pinned
Nix developer shell includes its dependencies.

```sh
./scripts/dev randomized-test
./scripts/dev randomized-test --seed 12345 --cases 300
```

The runner prints a seed and replay command before testing. Each property uses
that seed independently, reports counterexamples, and shrinks generated inputs.
Replay requires the same test code and QuickCheck version. Promote discovered
failures to deterministic regression tests; random sampling supplements rather
than replaces exhaustive finite checks and required acceptance cases.

The initial properties exercise bounded finite table lookup, association alpha
renaming, inspection reconstruction/stability, and closed guard laws, including
`{a:b; c}:b = {a; c}:b`. They do not assert that guards can escape a cloud or
that currently satisfiable free-variable constraints can be erased. Generator
bounds and probe reduction limits complement the usual process resource limits.
No discarded refusal counts as a successful sample.

Inside the Nix shell, the equivalent command is `cabal test -frandomized-tests
randomized-tests --offline --test-wrapper=./scripts/test-bounded
--test-show-details=direct --test-options="--seed 12345 --cases 300"`.

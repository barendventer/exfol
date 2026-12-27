# Artifact runner

This implements the validated artifact workflow from [issue #1](https://github.com/barendventer/exfol/issues/1).
**Trusted pushes to `master` and manual dispatches are enabled; pull-request triggers are absent.** No releases, Sites
deployments or global NixOS configuration are changed. A user timer can be
installed separately after explicit approval.

## Trust boundary and lifecycle

The image is Linux/amd64, based on a digest-pinned Debian image. The GitHub
runner and Nix archives are version- and SHA256-pinned in `ci/runner/Containerfile`;
actions are commit-pinned and compiler inputs use `flake.lock`. The action pins
use Node 24, matching runner 2.339.1's bundled runtime. Debian dependency packages
receive the repository's current security updates during image build;
the image is not claimed bit-for-bit reproducible. Record the resulting image ID
when operating it. Update the runner pin promptly: GitHub can stop scheduling
jobs on outdated runners even when automatic update is disabled.

Use only this repository's maintainer-reviewed `master` history. Manual dispatch
is restricted to `barendventer` on `master`; the input must be a full SHA already
in that history. **Never approve/run public PR code on this runner.**
Requested revisions must contain the CI tooling; retroactive builds of older
pre-CI commits are not implemented by this bootstrap workflow.
A personal repository runner is not cryptographically restricted to one workflow;
the operator must not authorize other workflows or untrusted jobs targeting its
labels. The queue controller below handles runner provisioning and cleanup for
trusted pushes. Manual dispatches use the explicit lifecycle commands. Each job
needs a fresh registration/container; when no runner is online, Actions queues
the job. An ephemeral runner is not a security boundary for untrusted code.

The container runs as an unprivileged internal user inside rootless Podman, with
all capabilities dropped, no-new-privileges, 12 GiB memory/no additional swap and
2048 PIDs. A minimal container init reaps orphaned test descendants after timeout.
Nix builds one job with two compiler cores; Cabal tests run serially.
The host currently delegates memory/PID controllers, not a CPU controller, so
there is **no claimed hard CPU quota**. A job times out after 180 minutes.
Per-test wall/heap limits reuse `scripts/test-bounded`. Container tests explicitly
select its weaker `heap` mode because no host systemd bus is mounted: aggregate
containment is the outer container's limit, not a per-test cgroup.

No privileged mode, host Podman socket, home, SSH files or host Nix store is
mounted. Three named volumes persist only Nix, Cabal and compiler caches. They
are trusted-build caches; never share them with PR jobs. The workspace and runner
credentials stay in the disposable container. Network access is required for
GitHub, pinned downloads, Nix substitutes, npm and the signed Hackage index.
Nix sandboxing is disabled **inside the container only**; the host is unchanged.

```sh
# Optional supported API route when agent descendants have NoNewPrivs=1:
export CONTAINER_HOST=unix:///run/user/1000/podman/podman.sock
scripts/ci/runner doctor
scripts/ci/runner build
scripts/ci/runner smoke
scripts/ci/runner start
```

`start` requires host `gh` authentication with repository runner administration
permission. It obtains a short-lived registration token, pipes it through stdin
and registers an ephemeral, one-job runner. Do not run this command with shell
tracing. The host GitHub credential is never passed into the container. Default
runner name/label: `exfol-artifact-runner` / `exfol-artifacts`. Optional custom
labels must start `exfol-artifacts-`.
Default generic runner labels are disabled; jobs must request the custom label.

A new `workflow_dispatch` workflow must be present on the default branch before
GitHub permits dispatch. **Review/merge the manual-only PR first**; no automatic
merge is authorized by these scripts. Then:

```sh
commit=$(git rev-parse origin/master)
gh workflow run artifacts.yml --ref master -f revision="$commit" -f runner_label=exfol-artifacts
gh run list --workflow artifacts.yml
scripts/ci/runner status
scripts/ci/runner logs
# After the one job exits:
scripts/ci/runner remove
```

For cancellation use `gh run cancel RUN_ID`, wait for the job to stop, then
`scripts/ci/runner stop` if needed and `remove` (which also removes a stale GitHub
registration of this exact runner name). If registration was interrupted,
inspect `gh api repos/barendventer/exfol/actions/runners` and delete only this
runner's stale ID with `gh api --method DELETE .../actions/runners/ID`.
`purge-caches` explicitly removes the three named volumes and refuses active
users. No other Podman resources are removed. A native NixOS GitHub runner could
avoid nested tool downloads, but exposes a larger host boundary and requires
separately approved host configuration. GitHub-hosted disposable runners are the
preferred future route for public PR validation.

## Packages and provenance

Every output group is a separately downloadable Actions artifact named
`GROUP-SOURCE_SHA-RUN_ID-ATTEMPT`, retained for **14 days**. `evidence` contains the shared
machine-readable manifest with exact checked-out commit/tree, workflow SHA/ref,
run/attempt identity, lock hash, platform, individual exit statuses and SHA256 for
each available file. Source SHA and workflow SHA may differ when requesting an
older reviewed commit. The workflow-version manifest formatter describes that
source checkout, so historical builds use the current artifact naming protocol.
Attempt-qualified names preserve earlier evidence when rerunning failed jobs.
Each build/test command has a 100-minute outer deadline;
its log retains at most 16 MiB plus a truncation marker (bounded head and tail),
while fully draining output and preserving the command's original exit status.
The existing agent-check wrapper records original versus retained byte counts.
Missing files/statuses are not success.
The entry point refuses stale generated browser outputs and nonempty artifact
directories; each run needs a fresh checkout/output. Playground packaging checks
all required loader/assets/notices. The engine snapshot is rebuilt independently
before its source archive is produced; build intermediates are excluded. Source
example and extension bundles use the committed Git tree, not a filesystem walk.
Failing acceptance suites remain failing; available outputs and evidence upload with
`always()` even when build/test steps fail. No binaries enter Git history.

| Group | Contents and consumers |
| --- | --- |
| `wasm` | `exfol.wasm`, Node WASI CLI adapter and validation script; research agents and command-line users |
| `playground` | Complete `dist` including loader/assets/licenses in a tarball; manual Sites publication |
| `engine-source` | Generated exact evaluator/toolchain snapshot for reproducing the Site build |
| `native` | Both CLIs and required Nix runtime closure in `closure.nar.xz`; Linux x86_64 hosts with Nix |
| `inventories` | Deterministic `tracked-files.txt`, documentation-format paths and source commit, checked against the Git tree |
| `editor-syntax` | Existing editor extension source; unpack and copy into a VS Code extension directory, not a VSIX |
| `sources` | Current example/library bundles and license; no stable compiled Next module format is invented |
| `evidence` | Manifest, toolchain/build/test logs, original failure exit statuses |

The native package deliberately skips tests only during packaging. The separate
existing `./scripts/dev test --keep-going` step still executes all enabled tests
and makes the job fail on required gaps. `native-cli` strips unused Haskell
library outputs to reduce its runtime closure; it is not a universal static Linux
binary. On the matching architecture:

```sh
xz -dc closure.nar.xz | nix-store --import
package=$(cat package-path.txt)
"$package/bin/exfol-next" probe source.exfol '5'
printf 'x = 5\n' > original.exfol
"$package/bin/exfol" eval original.exfol x
```

Flatpak distribution is deferred: the existing builder installs/uses a GNOME
runtime and validates desktop/Flatpak integration that is not established in this
container. Standalone Haddock distribution and a pinned VSIX packager are also
deferred, explicitly recorded in the manifest. No unsupported package is claimed
portable or install-tested.

## Download and execute

```sh
gh run list --workflow artifacts.yml --json databaseId,displayTitle,headSha,conclusion
gh api repos/barendventer/exfol/actions/runs/RUN_ID/artifacts
gh run download RUN_ID --name wasm-SOURCE_SHA-RUN_ID-ATTEMPT --dir downloaded/wasm
gh run download RUN_ID --name evidence-SOURCE_SHA-RUN_ID-ATTEMPT --dir downloaded/evidence
node downloaded/wasm/wasi-probe.mjs downloaded/wasm/exfol.wasm source.exfol '(3=>9) 3'
# Original mode:
node downloaded/wasm/wasi-probe.mjs downloaded/wasm/exfol.wasm source.exfol '5' inspect
node downloaded/wasm/verify-wasi.mjs downloaded/wasm/exfol.wasm
```

The adapter preopens only a temporary directory holding a copied source file,
cleans it afterwards, and exposes pure probes only. It executes trusted repository
WASM; Node WASI is not claimed as a hostile-code security sandbox. Use outer
process/container limits for untrusted inputs. Validation covers a primitive,
product, application, stopped outcome, Original mode and native comparison.
Verify each downloaded file against its path's entry in `manifest.json` (for the
WASM group, `files["wasm/exfol.wasm"].sha256`). GitHub's uploaded ZIP digest is
separate from these payload hashes.

Connector enumeration, ZIP download, transfer and checksum verification were
validated on the real manual run below. The embedded Node tool forbids WASM
compilation; Python Wasmtime successfully executes that same downloaded artifact
through the agent terminal. This does not claim that every agent environment
supports execution. Push builds were enabled after the user accepted Python
validation and the remaining package checks completed.

## Local validation and remaining gates

The bootstrap package pipeline was exercised from clean commit `2a6c1cd` in a
rootless container with no host mounts. Both native CLIs ran after importing its
18 MiB runtime archive into a fresh, network-disabled container; the standard I/O
library also passed the existing echo smoke. The copied WASM passed primitive,
product, application, stopped-result and Original-mode checks with the runner's
bundled Node 24, including native result comparison. Inventory/manifest/log-bound
tests and the existing agent-tool tests pass, as do actionlint and shellcheck.
Registration reached `online`, with only the requested custom label, then was
stopped and removed (including its GitHub registration).

That language baseline is not green: 32 native suites passed and 13 failed,
including one test resource timeout. The browser engine ran 457 tests: 414 passed
and 43 failed, with none skipped. These are recorded failures, not accepted
unsupported results. The pipeline still produced packages, checksums and logs and
returned failure. This infrastructure change does not repair evaluator semantics.

## GitHub distribution validation

PR #2 was merged as `53268d6186f152a11eb34e5ecff500f3ce552801`.
[Manual run 52050002510, attempt 1](https://github.com/barendventer/exfol/actions/runs/52050002510)
completed checkout, builds, finalization and all eight uploads. All 115 payload
hashes verified, inventories matched the merged Git tree, and archive paths and
source-only engine packaging were checked. All packaging/smoke stages passed;
the overall run correctly failed on the existing native/browser language tests.
This is validation of artifact delivery, not a green language baseline.

The GitHub connector independently discovered the run and enumerated artifacts.
Its WASM and evidence ZIPs were downloaded and matched GitHub ZIP digests. The
embedded Node execution tool refused WASM compilation. Python Wasmtime 51.0.0
then executed the connector-downloaded WASM successfully: `5`, `(3,5)`, `(3=>9) 3`,
`free 5` (stopped), and Original-mode `5`. Python execution had a 256 MiB linear
memory cap, finite instruction fuel, and only a temporary source directory exposed
to WASI. Python/package downloads used approved network access; execution ran
with the package cache offline. Reproduce with:

```sh
uv run --with wasmtime==51.0.0 python scripts/ci/verify-wasmtime.py downloaded/wasm/exfol.wasm
```

The downloaded native Nix closure also ran Original and standard-I/O smoke checks
in a network-disabled rootless container with no host mounts. The downloaded WASM
passed all five Node WASI checks there, including comparison with the downloaded
native executable. Runner registration was ephemeral and removed after the job.

Push builds use the exact pushed SHA, retain the same owner/master trust guard,
and publish failure evidence without disguising language-test failures. Each
push needs an available one-job runner; automatic local provisioning is described
below. Manual lifecycle commands remain available.

## Automatic local provisioning

`scripts/ci/runner-auto` polls only `artifacts.yml` push runs from this repository's
`master`, created and retriggered by `barendventer`. It requires the source SHA to
remain in master history, a queued `artifacts` job, and the exact run/attempt label
`exfol-artifacts-RUN_ID-ATTEMPT`. This prevents the newly registered runner from
accepting a different queued build. Manual dispatch still uses its explicit label
and the manual lifecycle commands; automatic provisioning does not claim it.
The repository remains the trust boundary: maintainers must not add untrusted
workflows targeting these labels. No public-PR autoscaling is provided.

The controller calls the existing `runner start/stop/remove` commands. It preserves
the image, three named caches, resource limits, one-job registration and host-only
GitHub credential. Only ownership/job labels are added to the container. No extra
host mounts, tokens, sockets or services are exposed to builds. It does not build
or update the runner image automatically; use `runner build` when updating pins.

A private state directory (`$XDG_STATE_HOME/exfol-ci`, normally
`~/.local/state/exfol-ci`) records intent before provisioning. A host file lock and
fixed Podman container name prevent duplicate launches. It handles stopped owned
containers and stale registrations, including partial startup after a controller
restart. Unmarked/manual containers are left alone. Registration retries have a
10-minute cooldown and at most three launches per job/attempt; rerunning the
GitHub job starts a new attempt. Recent retry history is bounded to 100 entries.

After each job the runner normally exits and deregisters itself. The next tick
saves up to 1 MiB of recent listener logs in `last-runner.log`, removes the container
and removes any leftover registration. An unclaimed runner is stopped after ten
minutes; completed jobs get three minutes to finish listener shutdown. A known
owned container has a hard 210-minute lifetime, including during API outages.
Network errors otherwise defer provisioning instead of guessing that work is safe.
The controller does not stop an active build just because local launching is paused.

For a temporary foreground session (no service installation):

```sh
export CONTAINER_HOST=unix:///run/user/$(id -u)/podman/podman.sock
nix develop .#runner --command python3 scripts/ci/runner-auto watch
# Or reconcile once:
nix develop .#runner --command python3 scripts/ci/runner-auto once
```

A minute-scale **user timer is prepared but installation requires approval**:

```sh
# Preview the exact units; makes no host changes:
nix develop .#runner --command python3 scripts/ci/install-runner-service.py
# Only after approval; installs two files under ~/.config/systemd/user:
nix develop .#runner --command python3 scripts/ci/install-runner-service.py --install
systemctl --user status exfol-artifact-provision.timer
journalctl --user -u exfol-artifact-provision.service
```

The unit runs `nix develop .#runner` from this checkout, uses the existing user
`podman.socket`, and reconciles once every minute. The small pinned runner shell
contains Python, GitHub CLI and Podman; it does not build the language evaluator.
Existing host `gh` authentication must permit repository runner administration.
Credentials stay in the host user's existing credential store. No configuration of
NixOS, system services, user lingering or credentials is performed by the installer.
The checkout must stay at a stable path and contain the launcher. Keep its trusted
CI scripts current without overwriting unrelated uncommitted development work.

Pause and resume launches without interrupting active builds or their cleanup:

```sh
nix develop .#runner --command python3 scripts/ci/runner-auto pause
nix develop .#runner --command python3 scripts/ci/runner-auto status
nix develop .#runner --command python3 scripts/ci/runner-auto resume
```

A launch already committed when pause is requested may finish provisioning. To
stop polling entirely, `systemctl --user disable --now exfol-artifact-provision.timer`;
leave polling enabled while paused if an active build still needs cleanup.
For removal, disable the timer, wait for any service invocation/build to finish,
remove the two `exfol-artifact-provision` units, then reload the user manager.
Persistent caches are retained unless separately purged through the lifecycle tool.

Limitations: polling adds about a minute of latency and requires this host to be
awake, its user manager/socket available, GitHub reachable and host authentication
valid. Surviving logout/reboot requires user-manager lingering to be configured
separately (not changed by these tools). One host/runner processes jobs serially;
GitHub's existing concurrency policy can replace pending runs. Each queue query
examines at most 100 queued and 100 in-progress runs; workflow jobs are limited to
100 per attempt. This workflow has one job. Listener logs keep only the last
cleaned runner; Actions logs/artifacts retain build evidence for 14 days. The
existing evaluator acceptance failures continue to make build conclusions red
while packages and failure evidence are uploaded normally.

### Automatic provisioning acceptance run

[Push run 52064157965, attempt 1](https://github.com/barendventer/exfol/actions/runs/52064157965)
validated the complete lifecycle on source
`68db3323bbe67d88e69b4c494cd127f660386068`. A temporary foreground watcher detected
the queued job and registered the run-specific runner without a manual start.
The container retained exactly the original three cache volumes and isolation
settings. A second reconciliation kept the launch count at one. Pausing new
launches during the build did not interrupt it or prevent cleanup.

All eight artifact groups were published. The downloaded manifest identified the
exact source SHA and all packaging/smoke/verification stages passed. The existing
native/browser language-test stages failed and kept the overall conclusion red.
The watcher subsequently removed the stopped container and confirmed there was
no remaining GitHub runner registration, even while launch pausing remained on.
No persistent host service was installed for this acceptance run.

The final infrastructure suite has 22 passing tests, including trust rejection,
run/attempt targeting, single-launch recovery, pause/drain, retry limits,
completed/idle/hard-limit cleanup, host-command descendant timeouts and unit
rendering. Actionlint, shellcheck and systemd unit verification passed. A temporary
one-shot user-service preflight also accessed the existing host GitHub login and
rootless Podman API under the prepared service restrictions (about 207 MiB peak
memory). Persistent timer installation remains a separate approval step.

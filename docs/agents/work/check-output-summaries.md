# Summary-first build and test evidence

Implemented by the coordinator as standalone process/tooling work. No evaluator,
solver, probe protocol or test-containment semantics changed. Existing runtime
acceptance failures remain unresolved and were not rerun for this change.

`./scripts/dev agent-check LABEL -- COMMAND...` executes the command once and
saves full combined stdout/stderr, invocation metadata and a bounded deterministic
summary under ignored `.agent-logs/`. It preserves the exit code, including
failure and interruption. Summary evidence includes recognized suite totals,
selected warning/failure lines, resource-exhaustion markers and original log line
numbers. Unrecognized output does not become an invented test result. This is
not an LLM summarizer and does not replace `scripts/test-bounded`.

`./scripts/dev agent-log [LABEL]` returns the latest bounded tail. Use `--match`
or `--file LOG_PATH --start N --lines N` for requested evidence. Full logs remain
unchanged; summary/excerpt lines are clipped, and matching examines bounded line
prefixes. Run-specific paths are durable evidence; latest/label pointers may
change with concurrent checks. No automatic log deletion is performed.

Agent guidance now requires summaries by default and targeted log requests instead
of retransmitting passing-test streams. Ordinary CLI/probe output is unchanged.
Python is explicitly supplied by the existing pinned Nix environment. The launcher
also now admits its existing `next-callable-test` case through the task whitelist.

Validation: `./scripts/dev agent-check tooling -- ./scripts/dev agent-check-test`
passes all 8 process regressions in the pinned environment under existing resource
limits. Evidence: `.agent-logs/tooling-v7x4_qmg/run.json` and `output.log`.
Cases cover 1,000 passing test lines kept out of the summary, nonzero status and
expected/actual evidence, resource-exhaustion reporting, no invented test totals,
a million-character log line, named/run-specific excerpts, missing commands and
interruption cleanup. `bash -n scripts/dev` and scoped `git diff --check` pass.

Work-cost observation: verbose logs previously risked loading passing-test names
and large expected/actual expressions into multiple agent contexts. The wrapper
retains this evidence on disk and exposes a fixed-size selection. No measured
token-saving claim is made. Compiler/test correctness still requires reading
relevant omitted evidence; summary extraction is presentation, not proof.

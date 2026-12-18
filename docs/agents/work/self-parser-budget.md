# Capability request: measured self-parser resource regression

- Application owner and language slice: comprehension syntax/application worker;
  Next Exfol grammar in `examples/next/parser/expression.exfol`.
- Minimal Exfol program: that grammar's `parseProgram` entry applied to its own
  source, via its existing stdin `program` entry. This is the smallest confirmed
  reproducer; a smaller reduction-boundary reproducer has not been established.
- Exact pinned reproduction command:
  `./scripts/dev shell --command cabal test self-parser-tests -j1 --offline --test-wrapper="$PWD/scripts/test-bounded" --test-show-details=direct`.
  The coordinator made Nix available by prepending
  `/nix/store/1p2387dqm0plf5ijzi79rzzqc7sk31gn-nix-2.35.6/bin` to `PATH`, setting
  `XDG_CACHE_HOME=/tmp/exfol-nix-cache`, and setting
  `NIX_CONFIG='experimental-features = nix-command flakes'`. Output was redirected
  to `/tmp/exfol-comprehensions-self-parser-boundaries.log`.
  Latest coordinator run: **133 cases, 1 failure**, in **90.6784 seconds**;
  `/tmp/exfol-comprehensions-self-parser-boundaries.log`. Own-source parsing exits
  1 with `evaluation reduction budget exhausted; unresolved work was not executed`.
  All other 132 cases pass, including every frontend example and new collection
  syntax. The test remains an actual failing acceptance test.
- Bounded resource conditions: existing **20 million reductions per pure
  evaluation stage**; test wrapper **120 seconds wall time, 768 MiB cgroup memory,
  256 MiB GHC heap**. This failure is the reported reduction cap, not a wall-time
  kill or proof of absence. No default budget increase is requested.
- Baseline evidence on the same current engine: prechange grammar
  `/tmp/exfol-parser-baseline.exfol`, stdin `/tmp/exfol-parser-baseline.input`
  (`program` line followed by that grammar), output
  `/tmp/exfol-parser-baseline.output` (**123784 bytes**), wrapper log
  `/tmp/exfol-comprehensions-self-parser-baseline.log`. Coordinator reports this
  bounded run successful within 120 seconds under the same reduction allowance.
- Controlled-input follow-up: current grammar on the original baseline input
  also reaches the same reduction cap; `/tmp/exfol-parser-current-on-baseline.log`.
  Thus input growth alone does not explain the resource regression. Grammar
  source sizes are 15119 bytes (baseline) and 17176 bytes (current); loading cost
  still varies with the implementation and needs measurement separately from
  parsing the controlled input. Baseline parser on current input also reaches the reduction cap;
  `/tmp/exfol-parser-baseline-on-current.log`. Both grammar growth/loading and
  input growth therefore need separate reduction measurements.
- Expected behavior and governing specification: maintain the existing
  self-parsing regression while adding the accepted collection grammar;
  `docs/exfol-parser.md`, `docs/proposals/cloud-comprehensions.md`, and the
  application/runtime ownership boundary in `docs/agent-workflow.md`.
- Existing facilities tried and why insufficient: pure Exfol reserved-word
  indexing, fixed-prefix atom dispatch, direct whitespace/comment transitions,
  complementary word/digit-tail rows, and removal of incomplete application,
  association and guard prefixes preserve tested language behavior but still
  reach the reduction cap. Earlier logs are
  `/tmp/exfol-comprehensions-self-parser-optimized.log`,
  `/tmp/exfol-comprehensions-self-parser-dispatch.log`,
  `/tmp/exfol-comprehensions-self-parser-scanning.log`.
- Proposed general capability / unresolved design question: obtain a measured,
  general evaluator phase/reduction profile separating grammar loading,
  execution of the parser request machine, and output reconstruction/printing.
  Locate the dominant work and formulate a justified general optimization or
  smaller capability request before further changes. Do not add parser-specific
  host grammar logic, minify the source, raise the default allowance, or skip the
  regression. Instrumentation must remain nonsemantic diagnostic tooling.
- Termination, scope and reconstruction concerns: preserve finite-budget refusal
  as unresolved work, lexical captures and shared identities, complete parse
  alternatives, and source reconstruction. Reduced work must preserve the
  successful parse set rather than selecting one arbitrary parse.
- Application acceptance case: all `self-parser-tests`, including own-source
  parsing, pass under the existing bounds and through the actual Exfol program.
- Runtime owner and writable scope: coordinator to assign under the prioritized
  [profiling plan](evaluator-profiling.md); no runtime changes made by this request.
- Independent reviewer: coordinator to assign; grammar optimizations already
  received independent static review, which is not execution acceptance.
- Status: first profiling slice implemented; parser acceptance remains open.

Implementation evidence: the shared profiling API/CLI is implemented and tested;
see [current measurements](evaluator-profiling.md). Full 20M pure self-parser
probe spends 27,477 reductions loading, 3 preparing the query and 19,972,520
evaluating, then reports stopped. Large cumulative allocation with low residency
points toward repeated transient work. The coarse operation buckets do not yet
identify the expensive Haskell functions. Native function profiling or justified
subdivision should precede further grammar changes. No host parser was added.
Application retry: no successful self-parse; acceptance remains failing. The
profile command reports a cooperative stop, not completion or semantic absence.

# Quantified cloud comprehensions

## Objective and assignments

Implement Next `collect head from { condition; ... }` with the accepted
all-satisfying-local-assignment semantics. See the
[contract and plan](../../proposals/cloud-comprehensions.md). Basic exact finite
projection must work; incomplete/unrestricted collections retain reusable source.

- Coordinator/tooling: parent; writable shared Cabal/scripts, Next IO annotation
  traversal, docs, highlighters, example catalogs and process-boundary coverage.
- Surface: `comprehension_syntax`, runtime/syntax role; writable Next Syntax,
  Parser, Check and test/Next.hs. Surface constructor `Collect head [conditions]`.
  Frozen handoff: parser/AST/render and syntax regressions implemented; no builds.
- Runtime: `comprehension_runtime`, runtime role; writable Next Core/Evaluation
  and test/NextComprehensions.hs. Explicit Core collection; branch-local joint
  constraints; full capture/transformation/reconstruction coverage.
- Independent review: `comprehension_review`, conformance role, read-only actual
  diff/tests/evidence; correctness and architecture. No author self-approval.

Parent is sole validation owner. Workers do not build, stage, commit or publish.
Preserve preexisting dirty checkpoint work, desktop changes, design documentation
and earlier acceptance fixtures. Stop and escalate semantic gaps rather than
change quantified meaning or use example-specific host algorithms.

## Delivered support

The initial implementation is complete for exact finite body worlds and closed
head images. Finite intersections, grounded negation in both discovery orders,
association/callable heads, duplicates, nested inline grouping, constant images
of unrestricted locals and later captured-parameter refinement pass. `Collect`
is explicit Core data; shared guard/admission APIs perform general solving.
Universal/open images, head-carried restrictions, known members with incomplete
remainder and reverse obligations retain reusable quantified source.

The checkpoint certificate covers allocation-free query syntax with lexical
collection binders. The active source leaf retains the whole collection; private
local IDs from an unfinished enumeration have not escaped. Reconstructing this
whole allocation-free search preserves meaning; in-process continuation resumes
exactly. This does not extend the old declaration/module checkpoint certificate.
Pending captures and potentially allocating closure bodies conservatively suspend
before any replayable collection attempt via the shared `matchingMayAllocate`.

## Validation (runtime snapshot; parser integration in progress)

All commands used the pinned Nix toolchain and process containment. Parent owned
builds; sources were frozen while compiling. No GHC warnings remain.

- Eight native suites: **1,071 examples pass**, including **32 comprehension
  examples** and a **301-cut reconstruction/completion matrix**.
  `/tmp/exfol-comprehensions-final-native.log`. A subsequent focused run adds a
  captured-logical-variable closure case: **33/33 pass**;
  `/tmp/exfol-comprehensions-final-scope.log`.
- Actual Haskell Wasm build and browser tests: **457/457 pass**, including a
  **301-cut collection reconstruction matrix** and the Exfol-written parser's
  exact comprehension AST/malformed/reserved-name cases.
  `/tmp/exfol-comprehensions-wasm-final.log`. Engine and parser snapshots match
  their source files. This is a local build, not hosted publication.
- Native Exfol-written parser: **133 cases, 1 failure**. All new syntax and
  frontend examples parse; own-source parsing exceeds the unchanged 20M
  reduction budget. All other 132 cases pass. Independent review passes for
  reserved-word indexing, atom/whitespace/scanner dispatch and prefix pruning.
  `/tmp/exfol-comprehensions-self-parser-boundaries.log`.
  The earlier old-grammar/old-input success versus new-grammar/larger-input
  failure confounded input size with implementation. A controlled follow-up
  confirms current grammar also exceeds the cap on the old baseline input:
  `/tmp/exfol-parser-current-on-baseline.log`. Input growth alone therefore does
  not explain it; distinguish grammar loading from actual parse reductions in
  further profiling. The old grammar on the larger new input also reaches the
  cap (`/tmp/exfol-parser-baseline-on-current.log`). The acceptance remains
  failing, not an expected refusal.
  [Measured resource request](self-parser-budget.md) tracks the next step;
  no host grammar implementation or default budget increase was introduced.
- Isolated bounded GTK/native probe/I/O suite: **pass**, including actual
  `collect`/`from` highlight tags, keyword-port consistency, selection/probe,
  expansion and 2 MiB streaming/cancellation. Existing 315/310px narrow warning
  remains recorded; not a GNOME compositor validation.
  `/tmp/exfol-comprehensions-desktop.log`.
- Pinned TextMate/Oniguruma highlighting derivation: **pass**. The full-example
  check exposed stale classifications of already implemented prototype
  `function`/`injective`/selector/reducer keywords; corrected them and added token
  regressions. `/tmp/exfol-comprehensions-highlighting-complete.log`.
- Independent `comprehension_review` conformance and maintenance signoff: **pass**
  for finite completion, shared constraints, binder/capture scope, replay gate,
  suspended obligations and query checkpoint source. Reviewer read actual code
  and logs; did not repeat builds or author fixes.
- The separate parity acceptance suites remain deliberately red:
  `next-prelude-tests`: **634 cases, 5 failures** (four existing island/converse/
  beta-under-input gaps plus one new required computed-key grouping gap).
  `/tmp/exfol-comprehensions-acceptance-gaps.log`.
  `next-feedback-tests`: **74 cases, 4 existing declaration/module/nominal
  checkpoint failures**, unchanged. `/tmp/exfol-comprehensions-feedback-gaps.log`.
  No required case was marked pending or changed to expect refusal.

## Remaining capabilities

General inverse and universal-membership proofs; allocating computations and
closures with allocation-capable bodies; unresolved outer dependencies and
non-ground disequalities; arbitrary domain enumeration; broader declaration/
module checkpoints. These preserve symbolic obligations, not invented results.

Inline nested grouping passes. The ordinary reusable `groupBy` example with
computed keys still suspends; `test/next-prelude/comprehension-grouping.exfol`
and its real expected-result test preserve that requirement for later solver
work. Do not infer full finite-comprehension completeness from the passing basic
suite or report refusal-boundary coverage as completion of those capabilities.

## Next owner and work cost

Finish the Exfol-written self-parser resource acceptance gap before claiming
full integration. Its browser snapshot is regenerated and passes. Preserve these
constructors and tests. Shared parser grammar migration remains deferred;
Haskell-defined grammar generation was selected for that later work.

Repeated bounded full self-parses exposed a need for controlled reduction
profiling: source growth and engine changes must be measured separately before
attributing a performance regression or attempting further optimizations.

The largest work costs were recompiling the monolithic evaluator after boundary
fixes and manually checking the new binder through source/equality/capture
traversals. One new nonexhaustive test traversal was found by GHC and repaired.
Shared guard/admission/purity APIs avoided a parallel solver; explicit Core data
keeps unsupported semantics inspectable. Do not add a traversal framework or
split cyclic evaluator state without a separately justified seam.

Changes are local; neither Git commit nor hosted Site publication was performed
for this feature. The local sandbox build includes the new example.

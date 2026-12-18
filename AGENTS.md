# Exfol contributor guidance

Read `docs/principles.md` for the cross-cutting policies and review invariants.

Read `docs/requirements.md`, `docs/roadmap.md`, and `docs/implementation-approach.md`
before changing semantics. `docs/syntax-and-examples.md` documents the implemented parser slice
and intended semantic examples. The general Core is a representation skeleton;
the separate Evaluator implements finite/cofinite tables, first-order symbolic
rules, and checked definitions. Exfol.Pattern has implicit local rule binders and
an occurs-checked unifier; this does not validate raw Core.Association values. Read docs/evaluation.md for its exact support boundary.

## Delegation and responsibility boundaries

Follow `docs/agent-workflow.md`. The coordinator assigns a role from
`docs/agents/roles/`, explicit writable paths and acceptance evidence before substantive
worker tasks. Keep one writer per file and preserve existing dirty work.
Default to fresh workers without conversation history and concise file-based
handoffs. Keep current state in `docs/agents/current.md` and its linked capability
record; batch coordination and reuse valid evidence. See the token-efficient
execution rules in `docs/agent-workflow.md`; they do not relax correctness or
independent review.

- Exfol application/library authors must not implement missing application logic
  in Haskell, JavaScript, host primitives or test harnesses. Send a minimal
  capability request using `docs/agents/templates/capability-request.md` instead.
- Runtime owners implement general language capabilities with independent
  regressions, termination arguments and applicable reconstruction checks.
  Application work and its requested runtime work need different owners.
- Tooling reuses shared semantic APIs; pure probes do not execute external effects.
- Cross-boundary runtime/tooling work receives independent conformance review.
  An author cannot approve their own boundary review. Required missing features
  remain acceptance gaps; refusal-boundary tests do not complete them.
- Workers report actual checks and unresolved cases to the coordinator. Do not
  stage, commit, publish or create separate user chats unless explicitly assigned.
  Role instructions are process boundaries, not filesystem enforcement.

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

- Reusable inspection is an invariant: reconstruction preserves meaning and a
  second round trip preserves canonical representation. Extend `round-trip-tests`
  for new value forms and transformations. The first-order suite must pass; new
  required acceptance cases must never be marked pending or expected errors. See
  docs/inspection-round-trip.md.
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
- Source bindings retain successful alternatives and shared module contexts.
  Required uses refine named logical variables; inspection refines immutable
  copies. Keep call-local parameters fresh per expression and preserve escaping
  output identity. `assert empty` checks no outputs; `empty` names an empty relation value.
  See docs/binding-inference.md. Effect reuse must depend on structural source
  occurrence, never diagnostic spans; final checks do not replay effects.
- Keep residual existence separate from completion. A successful output-only
  variable is not stopped work; a pending lookup is neither proved success nor
  proved failure. Inspectable residuals must retain scope and resolved effects,
  with diagnostics outside their semantic representation. See docs/residual-results.md.
- Preserve correlations in joint constraints. Constraint normal form is deferred.
  Constrained inspection results are successful joint solution spaces, not stopped
  work or unconditional outputs. Never drop their restrictions or mutate the
  lexical environment when combining branches; strict value-only APIs reject them.
  Retained disequalities are part of those contexts. A satisfiability witness is
  proof machinery and must never replace the symbolic solution space.
- Ordinary relation-key matching uses canonical literal equality of closed values,
  not diagnostic semantic comparison. Caller logical variables still unify.
  Preserve unordered association sets, association-local alpha-renaming, tuple
  order, sharing and nested scope. See docs/relation-value-equality.md.
- Do not derive structural equality and present it as extensional or alpha equality.
  Bare assertions compare representations, not semantic interpretations.
  Diagnostic partial equalities use explicit true/false/unprovable results;
  differing rule representations do not alone establish semantic inequality.
  Preserve complete alternative-set comparison and the distinction between failed
  lookup and returned empty values. Strict/permissive diagnostic assertion forms
  are separate from bare assert; permissive acceptance never turns unprovable true.
- Keep CLI integration tests at the process boundary, using `.exfol` fixtures and
  expected output. Cover failure exit codes and diagnostics as well as success.
- Keep diagnostic provenance outside semantic relation/constraint data.
- Analyzer termination is mandatory; document a termination argument for solver
  extensions. Symbolic recursion is returned data, not recursive definition execution.
- Evaluate `then` and `else` eagerly at compile time in this first pass.

- Nested evaluator patterns distinguish local binders, nested scoped constructors,
  and explicit `^(expression)` enclosing references. Inner input parameters shadow
  outer names. Traverse captures without rebinding child locals. Follow session
  variables inside captured relations for occurs checks; ignore formal binders.
  Source reconstruction uses nonrecursive `let` bindings to preserve shared hidden
  variables across alternatives and later calls. See docs/captures.md.

- Stopped work must expose reusable ordinary expressions, retaining scope,
  constraints and resolved effects. Keep stopped status distinct from success.
  `renderResidualSource` and `renderSourceBranches` cover individual alternatives;
  a combined mixed-outcome expression is not implemented. See docs/residual-source.md.

- Parameterized `then`/`else` operands use finite `Pattern.Combine` templates.
  Traverse both operands in every scope transformation. Incomplete construction
  retains a specialized lookup with the already allocated output-only IDs, never
  the original uninstantiated rule. Keep invalid operands distinct from incomplete
  work and from an empty relation value. See docs/parameterized-combinations.md.

## Development commands

Use the pinned Nix environment through `./scripts/dev`:

Agents default to summary-first validation:
`./scripts/dev agent-check LABEL -- COMMAND...`. Full build/test output stays in
ignored `.agent-logs/`; use `./scripts/dev agent-log LABEL --match TEXT` or
`--file LOG_PATH --start N --lines N` for explicitly requested details. Share
summaries and run-specific evidence paths, not passing-test streams. Keep the
existing bounded test runner and original exit statuses. See docs/agent-workflow.md.

- `./scripts/dev next-probe FILE EXPRESSION` (pure versioned JSON; no external effects)
- `./scripts/dev next-prelude-test` (required library acceptance; unsupported gaps fail)
- `./scripts/dev next-test` (next-iteration suites including probe tests)
- `./scripts/dev build`
- `./scripts/dev test` (includes doctests)
- `./scripts/dev doctest`
- `./scripts/dev check` (Nix package checks)
- `./scripts/dev docs`
- `./scripts/dev repl`
- `./scripts/dev parse examples/booleans.exfol`
- `./scripts/dev eval examples/evaluation.exfol`
- `./scripts/dev verify examples/assertions.exfol`
- `./scripts/dev inspect examples/residuals.exfol 'accept(x)'`
- `./scripts/dev source examples/explicit-constraints.exfol 'apart'`
- `./scripts/dev sources examples/residuals.exfol 'x(1)'`
- `./scripts/dev editor`

Do not fall back silently to a globally installed toolchain. If Nix or another
required tool is unavailable, state what could and could not be checked. Never
claim tests passed merely because source checking succeeded. Keep the checked-in
`flake.lock` synchronized with dependency pins; regenerate hashes with Nix.

## User interface work

Read `docs/ui-design-guidelines.md` before editor/playground UI changes. Preserve
user interaction preferences, validate real wide/narrow layouts, and update the
guidelines with newly observed usability lessons and their validation. Keep
implementation policies out of control labels and tooltips.

## Browser playground

- `./scripts/dev playground-build` builds/tests the actual Haskell evaluator as
  WebAssembly and the mobile editor. `./scripts/dev playground-serve` previews it.
- Keep language semantics in the shared Haskell modules. The CodeMirror layer is
  lexical assistance, not a substitute parser, solver, or language server.
- Browser host limits/cancellation are not proofs of lookup failure. Keep each
  run's session-local variable IDs separate. Fresh tags require cryptographic
  entropy; never use the WASI shim's weak fallback.
- Regenerate the Site's `engine/` snapshot through the build script; do not edit
  copied evaluator files. See sites/exfol-playground/README.md for publication.

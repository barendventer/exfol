# Evaluator module map

`Exfol.Evaluator` remains the public API. It starts allocation sessions, runs the
selected eager operation, and returns the same abstract values, outcomes, errors,
and environments. The modules below are Cabal `other-modules`, not additional
public entry points. The module split provides the foundation for scoped domains
and explicit resumption.

| Module | Responsibility and boundary |
| --- | --- |
| `Table` | Generic finite/cofinite association data and eager operations. Its constructor is hidden; `canonical`, `empty`, and `identity` establish invariants. `view` is read-only. |
| `Types` | Shared recursive representation: values, relations, scopes, contexts, outcomes, and checkpoints. Constructors are available only inside the package. The public facade exports abstract semantic values and the established read-only views. |
| `Value` | Inspection, rendering, rule/table conversion, literal representation equality, and separate conservative diagnostic equality. No source execution or mutable session state. |
| `Result` | Outcome/residual observation and finite alternative bookkeeping. Diagnostic provenance is excluded from semantic branch identity. |
| `Runtime` | Sole owner of logical-ID supply, issued nominal tags, structural-occurrence effect cache, saved checkpoints, and nonsemantic elimination records. Named state fields replace the positional tuple. Narrow operations preserve unrelated state. |
| `Context` | Scoped solver conversion, joint context merging, specialization, call-local projection, and ambient discharge. No expression execution or residual retry. |
| `Expression` | Source-expression traversal, local parameter scope, and structural occurrence paths. Delegates effects to Runtime and joint refinement to Context. |
| `Operation` | Matching, lookup, and relation operations over already resolved operands, shared by source traversal and resumption. |
| `Guard` | Eager finite guarded-association construction, whole-scope normalization/freshening, partial domain membership, and checked nonemptiness witnesses. |
| `Reduction` | Generic optional application/self/quote driver; checked structural decrease and bounded expansion, with reusable request data on refusal. |
| `Nominal` | Finite, simultaneous tag substitution through values and joint constraints, preserving canonical constructors. |
| `Modules` | Restores one sealed export tuple with effects disabled, then explicitly allocates owned-tag replacements for generative imports; preserves joint alternatives and freshens logical scope. Artifact encoding is in `Exfol.ModuleArtifact`; filesystem/cache policy is in the CLI. |
| `Resume` | Explicit one-pass saved-work traversal and compatible equation refinement. No effect provider or automatic retry loop. |
| `Bindings` | Sequential declarations, required-binding existence, immutable module-context refinement, and final validation of saved operands. Never replays source to perform a final check. |

Dependencies point from binding orchestration through expression evaluation and
context solving toward pure representations and the table kernel. The shared
recursive types live together to avoid cyclic module imports. The table module
is independent of evaluator values and solver state; its read-only pattern in
Types cannot construct a noncanonical table.

## Invariants protected during extraction

- Logical parameters freshen per expression/rule instantiation, while aliases of
  escaped variables retain identity. A residual snapshot reserves allocated IDs.
- Alternative contexts remain correlated disjunctions. Simultaneous requirements
  conjoin; no arbitrary satisfying witness becomes a returned value.
- A source `new` occurrence runs once across alternative contexts, using structural
  paths rather than diagnostic spans. Distinct operands/tuple elements/rows retain
  distinct occurrences. Session collision detection persists across public calls.
- Strict value-only queries stop before later effects after an unsupported child.
  Binding construction can inspect later operands before rejecting stopped work;
  those effects likewise run once. Refactoring must preserve that distinction.
- Final checkpoints specialize saved operands. They neither allocate tags again
  nor execute definitions again. Later pruning cannot hide a now-false assertion
  or a required binding consisting only of an unacknowledged empty relation.
- Failed lookup remains distinct from successful false, `{}`, or `[]` results.
  Table holes remain distinct from rows returning an empty relation.
- Public constructors remain encapsulated. `Core.Association` is still the separate,
  unchecked representation skeleton; this split does not implement its safety milestone.

`refactor-tests` exercises these boundaries through parsed programs and public APIs.
CLI fixtures additionally cover correlated refinement and a final-check failure
through the executable. Existing exhaustive concrete table references, scoped
solver tests, doctests, and browser tests provide independent checks. The deliberate
higher-order acceptance failures remain active and separate from regressions.

## Termination and limits

Evaluation preserves finite syntax/table traversal, finite products of
alternatives, and occurs-checked unification. Runtime state has no definition
thunks or automatic resumption loop. Guarded construction traverses finite rules and descends through already
constructed excluded relations. Its finite witness checks prove existence only;
failed searches stay unknown. Resumption visits each saved child once and never
replays source effects. No external proof claim is trusted. See
[domain exclusions](domain-exclusions.md) and [resumption](resumption.md) for their
termination arguments. Injected effect providers must still terminate; resource
expansion is possible.

The browser build regenerates its Site snapshot from these same canonical source
modules, including subdirectories. Edit source here, not copied engine files.

See [lexical captures](captures.md) for implemented enclosing-scope references,
shared logical captures, nonrecursive supporting bindings and their termination argument.

The environment tracks issued tags separately from source-owned tags. Restored
nominal identities and generative dependency allocations reserve identities but
do not become local declarations; sealing records only source ownership.

## Next evaluator boundaries

`Exfol.Next.Feedback` is the evaluator-independent contract for resource options,
diagnostic reasons and diagnostic/failure records. Tooling imports these types
without reading or depending on Work, Environment, Value or evaluator state.
`Exfol.Next.Evaluation` reexports the existing names for compatibility. This is a
declaration extraction, not a change to solving or checkpoint semantics.

Keep further extractions small and behavior-preserving. Separate stable public
contracts first; then identify a private shared representation boundary for the
mutually recursive Value/Work/Environment/state cluster before moving algorithms.
Matching/context solving, inspection/resumption and source reconstruction are
future candidates after that dependency seam is stable. Do not force an import
cycle, duplicate state or combine extraction with unfinished solver behavior.
Require focused regressions and independent actual-diff review for each slice.

## Shared checkpoint support (planned)

Transactions with nested savepoints are an expected pattern across branching
solvers and evaluators. Internal savepoints do not cross semantic component
boundaries: unfinished work returned to another component is reified as a scoped,
constrained suspension, not a private state snapshot or host closure.

Solver resumption and I/O transaction savepoints motivate a small Haskell-side
checkpoint library. Share immutable snapshot and branch-management machinery,
not a universal restore of all runtime state. Existing Next saved `Work` and I/O
immutable transaction overlays are separate implementations; a shared library
and running I/O checkpoint format are not implemented.

Distinguish three operations: pause/resume the same computation; fork and discard
speculative branch-local state; and instantiate a sealed context with refreshed
logical variables. Resuming preserves identities, while import instantiation
refreshes logical identities together. They must not be interchangeable.

A checkpoint must include the continuation and the correlated semantic context
it needs. Each consumer explicitly identifies rollbackable state and retained
state: branch-local substitutions or buffered writes may roll back, while issued
nominal identities, allocation/observation records and committed external effects
must not be naively rewound. Branch rollback restores another context; it does
not broaden variables within a surviving refinement context. Reusing a checkpoint
must not replay completed allocations or external interactions. General live I/O
checkpoints may require driver-owned handles and are not automatically portable
Exfol values; distinguish these from serializable symbolic effect descriptions.

Before extracting a common API, specify the state partitions for each consumer
and test resume equivalence, nested savepoints, sibling isolation, retained
correlations, no replay and commit boundaries. Prefer explicit component policies
over copying an entire mutable evaluator state. A cooperative stop may return a
checkpoint; hard process termination cannot guarantee one.

The core evaluator is the authority for the context supplied to a specialized
evaluator. Each invocation receives a root context: its rollback floor. The
specialized evaluator may refine that context and create nested speculative
checkpoints, but may not restore a context preceding the root, erase root
constraints, or change root-established identities and correlations. Discarding
a child branch restores its ancestor within this invocation; it does not undo
the caller's established knowledge. Nested delegation receives its own root at
the point of delegation and obeys the same rule. The checkpoint API should make
out-of-root restoration unavailable, rather than relying only on convention.
This root is an authority boundary, not necessarily a module sealing boundary.
Driver-owned effect commitment and retained observation records still obey their
separate no-replay policies; a logical checkpoint cannot undo an external effect.

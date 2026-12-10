# Next-iteration parity and desktop review

## Status

[Dependency-scoped refinement](dependency-scoped-refinement.md) now preserves
independent module values when another binding becomes impossible. Saved partial
relations, captured closures and surviving exports are covered. Whole-context
ordinary import freshening now retains logical variables and stopped export work;
importers can refine and resume their own instances. Generative imports and
separate compilation remain Next module parity gaps. See
[logical module contexts](next-module-contexts.md).

The next implementation is an executable bootstrap slice, not a feature-equivalent
replacement for the original prototype. Development can focus on it without
removing the prototype, changing existing CLI meanings, or claiming that old
examples have been translated. The CodeMirror/Wasm entry point now has explicit Next and Original modes over
their respective shared Haskell modules.

Parity means preserving required capabilities under the new semantics, not
reintroducing old surface forms. For example, cloud construction and precipitation
intentionally differ from the original relation syntax and implicit alternatives.
`then`/`else` need demonstrated prelude counterparts where required, rather than
necessarily new reserved operators. Both implementations have known limits;
comparison does not certify complete support in the original prototype.

| Capability | Original prototype | Next bootstrap |
| --- | --- | --- |
| Forward concrete lookup and alternatives | Implemented | Implemented under cloud/precipitation semantics |
| Arrays/products | Primitive tuple representation | Indexed association desugaring, including complete products |
| Recursion interpretation | Generic symbolic structural protocols | Generic fueled Rec protocols; Exfol parser demonstrates them |
| Output-only and named logical variables | Implemented refinement/alias contexts | Implemented finite joint refinement, aliases and call-local freshness |
| Joint equations/disequalities, retained constraints | Implemented supported fragment | Finite structural equations/disequalities and joint reconstruction |
| Prelude composition, overlay and converse | Primitive operations plus library experiments | Actual Exfol definitions; finite-table materialization plus lookup/reconstruction tests |
| Converse and inverse solving | Supported prototype fragment | Finite/structural inverse matching; underdetermined cases refuse |
| Higher-order matching/equality | Richer scoped support, with documented limits | Canonical literal equality for supported closed callable structures; general open higher-order solving remains limited |
| Nominal freshness | Injectable allocation implemented | Injected nominal allocation and explicit tag registries; generative imports still refuse |
| Modules, sealing and separate compilation | Implemented supported imports/artifacts | Ordinary imports retain/freshen logical contexts and stopped exports; generative imports and separate compilation remain missing |
| Quoted symbolic syntax | Prototype symbolic expression facilities | Quotation/embed/splice syntax only |
| Reusable inspection | Successful contexts and individual stopped alternatives | Captured rules, joint constrained outputs, structural/mixed stopped work and unfinished modules reconstruct; nominal references use extraction scope |
| Assertion checks | Integrated checks | Metadata/check protocol exists; probe/driver does not execute checks |
| External I/O | Separate next-iteration addition | Native/simulated handlers and transaction harness available |
| Browser/CodeMirror | Preserved Original mode | Explicit Next mode, eighteen examples and actual shared Wasm probe |

Evidence lives in docs/evaluation.md, docs/module-boundaries.md,
docs/inspection-round-trip.md, Exfol.Next.Core, Exfol.Next.Evaluation,
Exfol.Next.Check, Exfol.Next.Probe, and browser/app/Main.hs.

The prelude policy is now [explicit imports](spec/standard-library.md), with
actual candidate source in `library/next/relations.exfol`.
`./scripts/dev next-prelude-test` checks imported and isolated definitions,
finite-table materialization, lookup and source stability. Exhaustive two-value
reference tables cover composition, left-biased overlay and converse. Symbolic
identity remains unbounded; a finite downstream selector can bound its composition.
This is finite-fragment progress, not full solver parity.

## Suggested desktop review

1. **Surface/core boundary:** src/Exfol/Next/Syntax.hs and
   src/Exfol/Next/Core.hs. `lower` expands arrays into association clouds.
   Complete fields use `Share` and generated references in a separate namespace;
   these retain entire alternative sets rather than choosing witnesses.
   Pattern elaboration is context-sensitive and deliberately conservative.
   This is the most useful first design review.
2. **Execution and matching:** src/Exfol/Next/Evaluation.hs. `Value` still has
   host text/integer and request representations. Rules capture an environment
   map; this is not the planned scope-safe logical-variable solver. `matchMembers`
   explores finite exact-set correspondences. Unknown membership refuses instead
   of manufacturing a negative result. `Eq Value` is a bootstrap comparison, not
   a general alpha/extensional equality procedure. Closed modules and finite
   inverse solving now work; their limited scope deserves review too.
3. **Termination versus induction:** test/next-evaluation/induction.exfol, then
   the Rec interpreter in Evaluation.hs. The example copies a finite cons list.
   Definitions build symbolic requests; `Rec.run` executes them under fuel.
   This proves bounded execution of the implementation, not certified structural
   descent of every user program. Exhaustion currently reports refusal without
   a reusable scoped checkpoint. That gap matters to the reconstruction invariant.
4. **A substantial Exfol application:** examples/next/parser/expression.exfol.
   Begin with `parseExpression`/`parseProgram` and the grammar's final entries,
   then follow a small production through `call`, `bind` and `ret`. The first
   input line selects expression/program mode. The parser returns ordinary tree
   data; numeric/string payload elaboration and source-aware errors remain work.
5. **Acceptance evidence:** test/SelfParser.hs and test/NextProbe.hs. Compare sugar
   with explicit associations, inspect failure versus returned empty values, and
   follow two reconstruction cycles. Parsing its own source is a real application
   test; it does not imply that the system is self-hosted or solver-complete.

Try these in the editor terminal:

```sh
./scripts/dev next-probe test/next-probe/scope.exfol 'identity(5)'
./scripts/dev next-probe test/next-probe/scope.exfol '(5, ...{})'
./scripts/dev next-probe test/next-probe/scope.exfol '[5, ...{}]'
./scripts/dev next-probe test/next-probe/scope.exfol 'identity'
printf 'program\nx = ?a => a;' |
  ./scripts/dev next-run examples/next/parser/expression.exfol
```

The first returns 5. The partial array retains index 0; the complete product has
no outputs. Inspecting identity now emits reusable association source. Captured relations
and whole-association patterns also have reconstruction tests. Pending applications,
structural constructors, guard conditions and mixed alternatives retain reusable
source. Imported contexts can resume stopped exports. Budget checkpoints remain a gap.

`examples/next/higher-order.exfol` now exercises the supported closed namespace
and finite converse fragment. Annotations on examples remain unexecuted and are
not passing integration assertions. Library acceptance uses independent process
tests, not those annotations.

## Transition gates

1. Establish scoped variables/captures, refinement and inverse/nested matching
   needed for the prelude. Port behavior tests, preserving required acceptance
   gaps rather than testing that unsupported errors are desirable.
2. Restore reusable source for relations, joint constrained values and refused
   work, including sharing and resolved effects. Preserve canonical second rounds.
   [Query-local introductions](roadmap.md#query-local-variable-introductions-implemented)
   are implemented, including `cond(false, ?x, ?y)`, lexical sharing, isolated query contexts and
   faithful reconstruction of successful and stopped results. Structural/mixed
   continuations and ordinary logical module contexts are implemented; budget
   checkpoints remain open.
3. Extend implemented joint logical module contexts and nominal identity to
   generative imports and incremental builds.
   Integrate assertion observations.
4. Maintain the implemented explicit next-version browser mode over shared APIs.
   Extend its matched grammar assistance/examples as supported capabilities grow.
   The current 437 Wasm tests cover prelude operations, nominal request inspection,
   dependency-scoped contradiction elimination, cloud membership intersection,
   query-local scope/reconstruction and the Exfol parser. Visual browser interaction
   QA was unavailable in this environment; do not claim it was performed.
5. Once those capabilities are reviewed, promote the new commands/examples in
   place and retire the old implementation in a separately reviewable change.
   Decide the legacy compatibility/archive policy then. No retirement or command
   reassignment has happened yet.

A browser preview need not wait for every parity gate, but it is a distinct tool
integration task, not evidence that the full transition is ready.

## Finite library materialization

The evaluator derives a finite candidate domain from ordinary rule syntax and
captured relations, then applies the rule at every candidate, preserving all
successful outputs. Candidate sets may overapproximate; failed lookups remove
rows. Composition and overlay remain ordinary Exfol definitions, not recognized
host operation names. Converse derives candidate inputs from the source relation's
finite range. Raw cloud construction always produces a value, even when its members
produce nothing, so it does not by itself restrict a rule's domain.

Finite downstream keys can also bound the preimages of structural upstream
rules. The evaluator matches closed rows and clouds, preserving repeated fields,
set duplicate collapse and closed captures. Every surviving input must be fully
determined; projections and constant-output rules retain their unbounded inputs.
This proof inspects templates without running them. Computed upstream outputs,
nested guards, nested binders and uncertain higher-order comparisons remain outside
this fragment. A whole-output guard may filter a finite candidate set, while a
nested guard can change the shape of a cloud and cannot simply be ignored.

Materialization retains unrestricted rules when no finite bound is established.
It must not choose witnesses for logical parameters or speculate fresh allocation.
Already resolved nominal tags retain identity. Normalization occurs at construction
boundaries; repeatedly traversing accumulated immutable data is unnecessary.
The bootstrap's global budget remains a documented limitation rather than the
intended default termination policy.

### Joint-context parity

[joint logical contexts](next-constraints.md) now support named refinement,
correlated alternatives, structural disequalities, occurs checks and joint reusable
source. The active acceptance suite also checks set duplicate collapse, symmetric
conditional equality, partial versus complete products, whole-association guard
scope and fresh variables after earlier source branching. Strict I/O preparation
rejects unresolved main values. These close the eight previously recorded failures.

Ordinary imports retain whole logical contexts and stopped exports. Structural
continuations and mixed known/pending outcomes are implemented. Completion sharing
under query-local refinement preserves allocation identity across captured readers,
partial progress and reconstructed source; a positional trace is never used as
identity. Full
higher-order matching, generative imports, separate compilation, checking
annotations and the default execution policy remain parity work.

Bounded validation passes **920 Next regression cases and 599 prelude cases**,
including 84 constraint, 69 module, 49 residual and 86 nominal/I/O cases.
The actual WebAssembly engine passes 437 browser tests. Dependent computed-pattern cardinality remains an explicit refusal
boundary; the `dependent-pattern.exfol` test does not demonstrate a successful
match. See [the exact constraint boundary](next-constraints.md).

Independent review covers conditional equality, duplicate collapse, capture,
nominal reconstruction and allocation sharing. Conditional member normalization
retains only restrictions not already supplied by the enclosing context, so
reconstruction does not accumulate guards on subsequent round trips.
Body spreads contribute exports without introducing lexical names; stopped
module and namespace projections retain this distinction. Reusable stopped data
also keeps established refinements outside its whole constructor, preserving
mandatory fields. See [spread-scope verification](agents/work/module-spread-scope.md).

Ten prototype examples have next-language ports in `examples/next/ported/`.
The playground reads those canonical files at build time and tests every displayed
query in the actual WebAssembly engine. They cover Boolean guards, equality and
occurs checks, higher-order builders, fanout, relation keys, knights and knaves,
shared versus independent choices, captures, partial evaluation and stopped
application continuations. Strings name the Boolean cases; no new
primitive Boolean kind or application-specific host implementation is introduced.

Validation also includes 93 doctests and 95 reconstruction cases (89 original and
six Next cases).
All 51 displayed queries in the ten ports have exact status/output expectations.

The [stopped application slice](next-stopped-lookups.md) has independent
conformance review. It retains surrounding function/argument applications and
resumes saved work when later operands supply decisive refinements, without
replaying evaluated leaves. Tests also narrow saved unknowns to concrete relations
to check continuation behavior. Generated logical/formal binders avoid extraction
names such as `free0` and `q0`. Structural constructors, guards, mixed outcomes and
multiple pending alternatives now have native reconstruction tests; final browser
validation of that increment remains open. Strict APIs remain unchanged. The sandbox's shared-variable
example includes `pending(5)`, an ignored-argument continuation and a pending callee.

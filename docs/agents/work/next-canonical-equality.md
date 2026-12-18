# Next canonical literal equality

The structural implementation recorded below is incomplete against the accepted
[extensional core comparison contract](../../core-reduction-and-replacement.md).
Its lack of comparison-time materialization is an implementation fact, not a
policy limit. Redundant associations cannot justify inequality under set semantics;
core reductions and constraint-context comparison may prove equality, otherwise
retain the obligation symbolically. No key-position reduction restriction applies.


Status: complete. Native and actual WebAssembly acceptance pass; independently reviewed.

## Ownership

- Runtime: `canonical_runtime`, sole writer `src/Exfol/Next/Evaluation.hs`.
- Coordinator: tests, fixtures, documentation, builds and integration.
- Independent actual-diff conformance: `canonical_review`, read-only.
- Preserve all dirty work. Baseline snapshot: `/tmp/exfol-before-canonical-equality.hs`.
- No staging, commits, publishing, new syntax/primitives or application dispatch.

## Contract

Canonical relation comparison targets extensional set representations and respects
core association reduction, scoped alpha-renaming, joint constraints and nominal
identity. Structural canonicalization is a supported proof technique, not the
semantic boundary. Sound materialization is permitted during comparison and in
keys. Redundant associations do not distinguish identical behavior. An unfinished
comparison suspends rather than deriving inequality from unreduced syntax.
Specialist descriptions remain literal data unless explicitly interpreted.

Acceptance includes alpha-renamed/reordered keys, nested captures, shared versus
independent variables, nominal distinctions, reconstruction stability, immediate
core reduction, redundant coverage and symbolic-context equality. The structural
slice below does not complete these broader requirements. No speculative nominal
allocation or external effect execution is permitted as a comparison shortcut.

Coordinator owns all bounded pinned-Nix test/probe invocations; worker must freeze
before builds. Require independent review and actual native/browser evidence.

## Implementation and support boundary

Literal comparison constructs a private finite structural tree. Association-local
binder permutations choose a canonical tree independent of unordered input-member
traversal; nested output binders and generated sharing binders have lexical scopes.
Cloud trees sort and deduplicate members. Captured names refer only to their used,
already constructed values, rather than the whole environment or source spelling.
Nominal identities and ordered application/association positions remain visible.
This implementation path currently does not invoke `evaluate` or `materialize`;
that is a support limitation, not a prohibition. Recursion specialists and external
handlers are not implicitly executed. The existing machinery `Eq Value` remains a separate identity check for
internal stores; ordinary literal matching uses the new comparator.

Reconstruction uses ordinary source expressions for shared computations and
captured alternative sets. The comparator uses those same prescribed structural
encodings, without arbitrary beta reduction. Inputs retain the enclosing
association's pattern binders; returned nested associations introduce fresh
lexical scope. Unresolved capture keys or pending projections cannot be treated
as absent members.

Unsupported scoped/logical capture contexts and unimplemented expression forms
remain a refusal boundary. This does not implement general alpha-unification or
semantic/extensional equality. Existing annotation execution remains separate.
The finite binder-permutation proof can be expensive; the shared work budget may
interrupt it, without reporting unequal or absent. It does not traverse completion
caches or unfold recursive programs.

The coordinator's regression matrix checks keys, repeated-variable equations,
both compared values' reconstruction, and stable second reconstruction. It covers
unordered variable patterns, nested input versus output scope, capture aliases,
complete-product sharing, multivalued captures, tuple positions, parameter sharing
and the absence of application reductions. Nominal regressions check allocation-
bearing bodies without executing them and distinguish independent fresh tags.
Independent actual-diff review approves the structural comparison, scope/context preservation and conservative comparison shortcuts. Native and actual WebAssembly validation pass.

## Semantic set consumers and reconstruction

Canonical equality also governs duplicate callable alternatives. Otherwise two
alpha-equivalent rules containing `new` could allocate twice before inspection but
only once after their emitted source is read. A shared positive-only duplicate
proof now serves application, precipitation, cloud construction/materialization,
inspection aggregation, known pending-cloud leaves and source emission. It never
executes unfinished work or treats a failed proof as inequality. Internal cache
identity remains separate.

The positive proof may retain rigid logical identities and explicit correlated
contexts solely to recognize the same open capture twice. Different identities do
not establish inequality. Relevant saved-context records are selected by finite
transitive support, retaining connected alternative records whole and omitting
unrelated facts. Regressions count allocations before and after reconstruction for
closed duplicates, shared and independent logical captures, unrelated refinements,
pending alternatives and module-producing bodies.

Future module/import syntax is compared structurally too. Module declarations keep
sequence and observable export keys; initializer expressions see only preceding
local bindings, namespace children have their own lexical sequence, and spreads do
not introduce names. Internal module labels are diagnostic and excluded. Comparing
these trees neither constructs a module nor realizes its allocations/imports.


## Captured applicability and scope

Closure resolution preserves proof wrappers throughout captured rows, clouds,
sealed values and operation arguments. Normalization of a closure's used captures
starts from an empty proof context, so facts already known to its enclosing caller
do not erase the closure's applicability. In particular, independently supported
captures constrained to the same concrete value retain their distinct dependencies.
Native regressions check allocation counts before/after reconstruction, including
nested captured tuples, and confirm an importer may refute one sibling while the
independently supported callable survives.

Captured callable subtrees are inserted at their current lexical depth, rather
than restarting binder numbering at zero. Identity and curried-callable fixtures
compare capture versus inline syntax, with negative cases preserving outer sharing.

## Resource checks

Canonical duplicate proofs are unnecessary for empty/singleton alternatives and
plain association tables with pairwise distinct primitive keys. A conservative
structural discriminator also recognizes differing primitive identities, ordered
operation/association fields and uniquely keyed primitive tables. It leaves
arbitrary sets, logical values and contextual fields unknown. These shortcuts
retain all alternatives only after proving them distinct.

Profiling the parser found roughly 19.7 million of 20 million charged steps were
closed captured-value traversal. Closed rule-free data now uses the same canonical
tree encoding through a pure finite conversion, removing per-child State actions
and ticks. Support checking still traverses the subtree; this is not a claim that
all data traversal disappears. Rules and logical/proof contexts retain the scoped
comparison path. The reduction budget and wall/heap limits are unchanged.
Temporary profiling instrumentation has been removed.

Within a cloud, canonical keys are computed only for potentially equal pairs,
with a per-call memo distinguishing an unsupported key from an uncomputed one.
Proved-distinct siblings do not trigger capture canonicalization. Completed work
leaves share this proof; pending checkpoints retain their original positions.

Symbolic requests containing callable continuations use the same duplicate proof;
bootstrap operation references and captured aliases share the evaluator's inert
name lookup, without invoking any operation. Allocation regressions distinguish
duplicate requests from distinct seed requests. Parser acceptance now passes under the unchanged limits; resource exhaustion is
not semantic absence or an accepted test outcome.


## Validation

The final bounded native runs pass:

- 899 Next regression cases, including all 79 Exfol-written parser cases and
  parsing that parser's own source;
- 599 imported prelude acceptance/reference cases;
- 93 reconstruction cases, including four new Next scoped callable cases;
- 93 executable documentation examples.

The focused matrix includes 61 probe and 84 nominal/I/O cases. A twelve-parameter
reordered input-table case checks lexical canonical index ordering above nine.
The parser regression required avoiding unnecessary closure expansion: a
conservative fixed-syntax discriminator can prove a mismatch without traversing
captures. Unknown names, generated sharing, arbitrary clouds and scoped constructs
remain eligible for the full proof. Ordered patterns use the same minimum tree as
exhaustive binder search; general unordered patterns retain that search.

Independent actual-diff reviews approve these changes. No GHC warnings appeared;
the pinned Nix environment emits its existing nixfmt alias deprecation. Temporary
profiling code is removed; no evaluator/test budgets were raised. The actual
WebAssembly build and all 430 engine tests pass; the engine snapshot was
regenerated by the build script. No commit or publication has been made.

# Requirements and extension boundaries

## Accepted direction

The [core principles](principles.md) collect the cross-cutting contracts:
closed sealed contexts with whole-context refresh on import; monotone refinement
whose discovery order does not change solution-space meaning; and symbolic
reification of work the core cannot complete without compromising relational
reasoning. These are design requirements, not claims of complete solver support.

- Refinement is dependency-scoped: an inconsistent binding removes dependent
  contributions, not unrelated cloud branches or module exports. Sealing exports
  the surviving relation and correlated constraints; eliminated bindings are
  absent. Next implements dependency-scoped local refinement and pruning of closed
  exports. Next also retains logical export contexts and stopped work across
  ordinary imports; generative imports and separate compilation remain planned.
  A sealed interface must also retain stopped export computations and their shared
  variables. Refining an imported instance can resume those computations, without
  replaying completed allocations or modifying another instance. Pending export
  existence is distinct from proved absence. See the
  [active acceptance cases](agents/work/structural-stopped-work.md).
  See [acceptance requirements](dependency-scoped-refinement.md). Explicit checking
  failures remain separate from these value semantics.

- Application algorithms must be implemented in Exfol. Host support may provide
  generic evaluation/solving, external I/O and temporary representation marshalling;
  it must not bypass missing language capabilities with host parsers or application
  algorithms. The current priority is the [Exfol-written parser](exfol-parser.md).

- Relation synthesis retains unconstrained parts as constrained symbolic
  remainders rather than choosing a minimal completion or enumerating all
  candidate relations. Fresh association-local parameters describe possible
  remainder associations; the unresolved subset is not a completed universal
  relation. Preserve joint membership/absence obligations and reusable inspection.
  General synthesis remains unimplemented; see
  [the remainder decision](relation-synthesis.md#accepted-direction-constrained-symbolic-remainders).

- Keep primitive atoms (including numbers, strings and fresh symbols) distinct
  from relations. Associations may still relate any admitted values. An
  everything-is-a-relation foundation is not the accepted target for the next
  version; wrapping an atom in a selector merely moves the atomic boundary.
  Relational encodings remain useful library experiments, not a requirement to
  eliminate primitive kinds. Noncallable atomic alternatives in application
  position contribute no outputs; successful application constrains an unknown
  operand without inventing its associations. Implementation parity remains work
  in progress.

- Distinguish interpreter relations from evaluator execution policies. The core
  should aggressively precompute when its terminating reasoning justifies
  execution; symbolic refusal is not divergence. Entry points may select more
  permissive evaluators; explicitly fueled policies can impose tighter budgets.
  Neither untrusted execution nor asserted algebraic laws certify core checks.

- Symbolic application/self requests are ordinary inspectable values. The core
  evaluator may reduce selected request symbols but is obligated only to
  terminate, not to complete normalization. Preserve unreduced requests as
  defined data, separately from failed lookup and unproved evaluator obligations.
  See [the implemented generic protocol](inductive-evaluation.md).

- Extend the recursion specialist incrementally with verified detection of
  specified nonproductive recurrences. A recognized hang is an ordinary symbolic
  result distinguished by its contracted proof method, kind, computation,
  retained context and semantic provenance; normal matching and literal equality
  apply, without exceptional control flow or automatic propagation. The solver
  immediately submits new certificates to a trusted verifier, which caches
  successful checks for later consumers. Unrecognized divergence remains
  unresolved under mandatory terminating analysis. Materialize a recursive
  relation when finite completion is established; otherwise retain known
  associations and their correlated symbolic remainder. This is accepted planned
  specialist work, not implemented behavior or a family-wide choice of bottom
  semantics. See [the recursion-solver plan](roadmap.md#verified-recursion-solving-and-symbolic-hangs-planned)
  and [recognition contracts](proposals/execution-drivers.md).

- Aim for eventual self-hosting over a small documented runtime. Effects are
  explicit request data interpreted by selected handlers; inspection does not
  execute them. Preserve the trusted static boundary independently of unrestricted
  or speculative evaluators. See [effects and self-hosting](effects-and-self-hosting.md).
  Only the selected runtime driver realizes I/O. Solving, narrowing, backward
  reasoning and unrestricted reduction manipulate descriptions without executing
  them. Ordering, commitment, observation reuse and rollback policies constrain
  the driver, not incidental solver/evaluator traversal order. Responses may
  refine the remaining branch without replaying completed interactions.

- Primitive domains must propagate positive constraints on unresolved operands.
  In particular, a relation-taking primitive must retain “this variable is a
  relation” without choosing its associations. Constraints are branch-local,
  follow aliases and captured identities, survive module-context freshening and
  faithful source reconstruction, and refute incompatible later assignments.
  A proven operand kind does not prove the pending operation completed.
- Represent built-in value-kind restrictions as finite allowed sets. A logical
  variable is not itself a value kind: it ranges over admitted values. The
  complement of the relation kind is the set of built-in nonrelation kinds;
  no independent negative-relation solver mechanism is required. Intersection
  refines conjunctions; an empty allowed set refutes the branch. Alternative
  contexts retain their correlations rather than unioning independent variables.
  Canonical source must preserve the exact allowed set; extending the language's
  value categories must not silently widen saved constraints.
- `functions` and `injections` constrain right- and left-unique relations,
  respectively, independently of outer value kinds. Converse exchanges these
  requirements. Undecided checks remain symbolic; they never authorize unproved
  success. See [functional relations](functional-relations.md).

- Source-level equality assertions are the first completed immediate priority,
  in a terminating supported fragment, so expected results can be expressed in
  Exfol integration programs. Broader symbolic equality remains incremental work;
  do not conflate an unsupported comparison with a proved inequality.
- Treat usable inductive data families as a prototype completion requirement: recursive lists/trees, construction and matching, and useful recursive
  operations via explicit schemes and selected evaluators. Their feasibility is
  important to the experiment's usefulness. This does not require implementing
  general induction proofs or relaxing mandatory analyzer termination.
- Inspectable relations are central to the static-checking experiment: functions
  are data rather than black boxes. When partial matching or composition narrows
  a caller's domain, programmers can inspect the resulting relation to notice
  unexpected missing branches, through their absence or an explanatory view of
  eliminated branches. The hypothesis is that this makes outward propagation of
  failures easier to diagnose; whether it works well in practice is an explicit
  question for the experiment, not an established usability guarantee.
  Diagnostic entries shown alongside a relation remain nonsemantic metadata,
  never associations participating in lookup, equality, or composition.
- Inspection of a value must expose an Exfol expression that can be used to
  define that value, rather than only an implementation-specific diagnostic
  description. First-order reusable source is implemented; extend coverage through
  higher-order work. Use explicit scoped parameter constraints to express restricted
  associations, including identity with exclusions. Proposal 1 is accepted:
  attached `where` clauses with implicit whole-association parameter scope;
  structural `=`, `!=`, and `outside` clauses and declaration-result binding are
  implemented.
  Preserve relation behavior, complete alternatives, variable sharing and joint
  constraints, and nominal tag identity when reconstructing the value. The
  inspection contract may assume the scope where extraction occurred; existing
  qualified symbol bindings can be reused without standalone identity literals.
  This may remain the default for next-version REPL/language-server tooling.
  Durable program serialization is required eventually, but whether inspection
  supplies it or a separate export/archive interface does is deferred. Required
  logical sharing and joint constraints must remain available. Supporting captures
  must not be silently omitted and resolved `new` effects must not replay.
  Standalone archives and cross-version serialization are eventual goals, not
  gates on prototype/module progress. Keep diagnostics separate from reusable
  expressions and avoid enumerating infinite domains. See
  [the scope-relative round-trip contract](inspection-round-trip.md).
  Require both meaning preservation `read_E(show_E(v)) ≅ v` within extraction scope E and stable canonical
  scoped representation `N(N(v)) = N(v)`, where `N = read ∘ show`. This includes
  higher-order results and complete supporting bindings; users must not manually
  reconstruct captures. Stable serialization does not imply complete semantic
  normalization. See [the decision and round-trip contract](inspection-round-trip.md).
- Relation updates have immutable value semantics. State transitions can return
  new relations; the language does not require observable in-place mutation.
  An implementation may reuse storage only when it proves the update cannot be
  observed through any other reference, including captures and retained versions.
  Exclusive ownership of the affected storage can justify this optimization;
  uniqueness of an outer relation alone does not establish uniqueness of shared
  nested storage. Programmer-visible ownership, borrowing, linearity, and other
  substructural mechanisms are currently outside Exfol's scope and are not
  roadmap features. A separate project after Exfol is complete is the default
  place to investigate them. This is a provisional scope decision, not a hard
  prohibition: revisit it if a compelling benefit justifies the added complexity.
- Keep built-in nonrelational values distinct from relations. `then` always means
  relational composition; it does not implicitly lift a value or pipe it into a
  relation. Lookup takes a value as its argument. Any future piping syntax must
  be explicitly distinct. Do not introduce implicit constant-function/point
  coercions or a distinguished `valueKey` protocol at this stage.
- Reserve `this` for possible self-reference syntax, not as a payload-access key.
  Its binding and evaluation semantics remain unspecified; reserving the keyword
  does not implement open recursion or permit recursive definition execution.
  Open recursion is not a committed feature. If introduced, represent self calls
  symbolically and put their execution behind a specialized evaluator, not an
  implicit core self-dispatch mechanism. Interleaving with induction must not
  bypass the core's termination and finite-representation boundary. Calls through
  self, parameters and captures need the same protection. Repeated-branch
  detection alone cannot justify unbounded execution;
  retain faithful symbolic work when checked or bounded expansion stops. See
  [the open-recursion concern](open-questions.md#open-recursion-and-the-mandatory-termination-boundary).
- Keep the repertoire of built-in value categories closed to programmer-defined
  extensions. This does not make the set of values finite: integers, strings,
  tuples, and relations still have arbitrarily many instances. Programmer-defined
  data families use existing values and relations, rather than introducing new
  primitive runtime categories. Fresh nominal tags distinguish constructors or
  fields without adding a value category. Relation values remain eligible for
  either association position, including when embedded in tuples or relations.
  See [data and codata encodings](data-and-codata.md): finite inductive data is
  representable; infinite codata requires an observation/unfolding interpretation,
  whose productivity and behavioral equality are not automatically established.
- Associations may relate any values in the language, including relation values
  in either or both positions. Individual associations can be represented as
  singleton relations and have the same closure property. This is a core
  requirement, not a privilege limited to ground tables or identity. Preserve it
  when choosing the expression language: if a proposed feature makes the required
  terminating analysis impossible, restrict that feature's eager expressive power
  rather than exclude existing value families from associations. Residual results
  may preserve undetermined computations; they are not proofs of required checks.
  Higher-order application and capture must respect lexical scope and the same
  termination boundary. Unrestricted dynamic self-application must not silently
  introduce unbounded execution into the mandatory evaluator.
- Make first-pass data declarations sugar over relations and fresh constructor
  symbols. A constructor captures its arguments in a relation that accepts a
  visitor and applies it to a tagged payload. Allocate the constructor tag once
  per declaration, not per constructed instance. An identity visitor recovers
  the tagged payload. This requires higher-order application and lexical captures,
  not new primitive value categories; syntax and execution support remain pending.
  Codata may similarly use fresh observation selectors and relations, but an
  explicit suspension/unfolding protocol is still needed for infinite behavior.
  Relation converse alone does not turn inductive construction into codata.
- `function { … }` and `injective { … }` construct ordered input and output
  exclusions against earlier surviving rows. Combined modifiers apply both at
  the same row boundary. Neither asserts uniqueness; multiplicity inside a row,
  including that produced by calls, is preserved. Unresolved earlier success
  remains a guard, not permission to fall through. Already constructed relations
  have no source order, so modifiers require literal syntax.
- Explicit `in functions` and `in injections` constraints check or refine the
  separate uniqueness properties. Their conjunction denotes a bijection between
  the intrinsic domain and range. Symbolic proofs remain conservative and
  strictly terminating. See [the implemented boundary](functional-relations.md).
- Bare `assert left == right` compares evaluated value representations literally,
  without invoking a semantic equality solver or interpreting symbolic requests.
  It compares complete result sets, ignoring duplicate representations and order.
  Existing eager construction and alpha-normalization still precede comparison;
  source spelling, source locations, and diagnostic provenance are not values.
  Different stored symbolic representations fail even if they could denote the
  same behavior. Distinct logical IDs are distinct representations, not a proof
  that their eventual values differ. Failed lookup is not a comparable empty
  value. Bare assertion mismatch is a representation error, not an unprovable
  semantic assertion. This behavior is implemented.
- Ordinary relation-key matching uses literal equality of constructed canonical
  representations, total for closed values. Relations contain unordered,
  duplicate-free associations. Alpha-renaming is local to each association,
  jointly across input/output/constraints; tuple positions and variable sharing
  remain significant. Nested scopes and captures must stay distinguishable.
  Caller logical variables still unify rather than becoming rigid ID constants.
  No semantic prover is invoked to compare keys. Reconstructed keys must preserve
  canonical representation as well as behavior. See
  [the detailed decision](relation-value-equality.md).
- Keep diagnostic partial equalities separate from representation equality. Each
  procedure states its interpretation and returns true, false, or unprovable,
  with diagnostic evidence/reasons where available. Provide distinct assertion
  policies: strict accepts only true; permissive accepts true or unprovable and
  rejects false. Accepting unprovable must not relabel it true or manufacture a
  proof. The library implements one conservative partial equality and both
  acceptance policies; multiple procedures and source-level policy syntax remain
  planned.
  Required solver procedures must terminate and must not pick substitutions to
  make an equality true. See [equality support](evaluation.md#equality-assertions).
- The future blessed symbolic normalizer and interpreted comparison must obey
  [the comparison stability protocol](normalization-contract.md). For unchanged
  operands, semantics, and joint context, equal and not-equal results remain
  decisive across compatible improvements; only unproven may be refined to a
  decisive result. Differing normal forms alone do not prove inequality.
  Permissive assertion acceptance preserves unresolved status and cannot supply
  proof. This does not change bare representation assertions or guarantee stable
  normalized bytes/content hashes. Programmer-defined rewrite rules are a
  discussion backlog item pending a motivating use case, not a planned feature.
- Provide `free` as an anonymous unrestricted logical-variable expression,
  distinct from nominal `new`. Each occurrence is independent, while aliases
  share its variable; later constraints may unify independent variables. Allocate
  once across an expression's alternative contexts, without entropy. In an
  association it is an anonymous local parameter, freshened per application.
  This syntax and pre-restricted declarations such as
  `x = free where x != 0` are implemented. Keep the joint context
  and existing nonemptiness/unknown checking policy.
- Represent free-variable occurrences by logical IDs and their joint context by
  recursive constraint formulas. Finite candidate restrictions and residual
  constraints can be nested for mixed cases; enumeration is a capability, not a
  separate variable state. Empty conjunction is unrestricted; empty disjunction
  is inconsistent. Do not infer satisfiability from failure to recognize a
  contradiction. A constraint normal form is deferred, not required by the first
  representation review.
- Constraint solving may retain diagnostic provenance for inconsistent variables
  or joint constraint stores: originating refinements, conflicting requirements,
  and a counterexample/witness where appropriate. A contradiction explanation or
  unsatisfiable core may be more suitable than a concrete counterexample. These
  records have no effect on the empty solution space, substitution, equality,
  satisfiability, branch elimination, or subsequent solving. An inconsistent
  variable with provenance is semantically identical to one without it.
  Implement this optionally in the same pass as eliminated-branch provenance.
  The [draft module-aware policy](diagnostics-policy.md) bounds inherited
  explanatory history while retaining diagnostics caused by caller-supplied
  module parameters; it does not discard semantic constraints or obligations.
- When parameter constraints eliminate an association during composition, the
  final relation must behave exactly as if that association were absent. An
  implementation may omit it or retain an explicit eliminated-branch record for
  diagnostics. Such records are not members of the relation and do not affect
  lookup, iteration over associations, equality, domains, cardinality, guards,
  overlay precedence, reversal, or subsequent composition. An optional explanatory
  view may expose the original branch, conflicting constraints, and a concrete
  witness/counterexample where available, without reintroducing its behavior.
- Parameters are logical variables with constraints, represented symbolically.
  Repeated occurrences share variable identity and constraints; preserve joint
  constraints rather than independent sets of possible values. Equality narrows
  possibilities, simultaneous requirements conjoin, and alternative matching
  associations contribute a disjunction. Applying a relation refines constraints
  from its constructed associations without executing recursive definitions.
- Unsatisfiable rule-local constraints remove that branch, not other surviving
  branches. An independently checked parameter/let binding with no satisfying
  value is a static error. Use `assert empty expr` to check absence without a
  binding; `empty` declares a returned empty relation. Parameter/let declaration
  syntax remains open.
  Equating a parameter to the empty relation is satisfiable and is distinct from
  an empty solution space.
- Inspection retains solved first-order caller restrictions alongside result
  values. Source bindings also retain proved-satisfiable contexts and shared
  logical identities. Later required uses refine earlier bindings and aliases;
  incompatible accumulated requirements cause a static failure. Keep correlated
  alternatives and all satisfying assignments rather than choosing a witness.
  Call-local parameters are fresh per expression; variables retained in named
  results remain shared. Inspection itself does not update the source environment.
  Assertions do not introduce constraints to make themselves true; value-only APIs
  reject restrictions they cannot retain. This first pass works within a file and
  its lexical namespaces; ordinary sealed imports now instantiate independent joint
  contexts. Generative imports are implemented with `import new Alias from "path"`. See
  [binding inference](binding-inference.md) and [result semantics](residual-results.md).
- Consider a future mechanism for explicitly forbidding branch contributions by
  passing a parameter that must later be ignored. This is exploratory, with no
  syntax or implemented semantics. Distinguish impossibility from irrelevance:
  no satisfying assignments eliminates a branch, while ignoring a parameter must
  not constrain it or leave a hidden dependency in success conditions.
- Output-only parameters remain constrained symbolic results, including after
  reversal. Callers are not universally obliged to instantiate them; individual
  evaluator interfaces may require concrete results or reject unresolved ones.
- Extend solver capabilities alongside data types while preserving analyzer
  termination. Investigate inductive structures experimentally; inability to
  support a desired constraint fragment is a useful result, not grounds for
  weakening the termination requirement or a failure of the experiment.
- Support primitive relation reversal, provisionally named `converse`:
  `(y, x)` belongs to `converse f` exactly when `(x, y)` belongs to f. Reversal
  swaps inputs and outputs; it does not undo effects or guarantee a functional
  inverse. Reversing a function may yield multiple outputs per input. Symbolic
  reversal must preserve output-only parameters as constrained relational data;
  the lookup/enumeration protocol for these results must be specified explicitly.
- Support `new` in module declarations to introduce nominal tag identity alongside
  structural values, for example `Maybe { some = new; ... }`. Each distinct
  declaration introduces a symbol unequal to all other fresh tag symbols,
  including those in other modules, for all practical purposes. Ordinary imports
  and aliases preserve identity. An explicit generative import creates fresh
  identities for the instantiated module's own declarations while preserving
  dependency-owned tags. Structural
  normalization/content deduplication must not merge distinct fresh declarations.
  The qualified name `Maybe.some` resolves the tag value directly; no `symbol-of`
  operation is required. Persistent identity across edited-source builds remains deferred; artifacts
  preserve identities on cache loads and record ownership for generative imports. This declaration-time
  facility is distinct from symbolic requests for runtime fresh allocation.
- In the first implementation, `then` and `else` immediately construct their
  resulting relations at compile time. Relations are extensional, inspectable
  association tables, including the supported symbolic association forms.
  Deferred evaluation, runtime generation, and space optimizations are future
  concerns, not part of the initial implementation. Potential expansion in compile
  time and binary size is acknowledged; analyzer termination remains mandatory.
- `empty name` declares a name for the empty relation. `empty name = expr`
  requires static proof that expr is empty, not merely permission for possible
  emptiness. An ordinary definition yielding empty is a static error, including
  `no = {}`. Unproved assertions must produce a terminating diagnostic.
- `assert empty expr` requires proved absence of successful outputs and declares
  no binding. It rejects returned values, including `{}`, `false`, and symbolic
  output-only variables. Unsupported/residual work cannot establish emptiness.
  `empty name = expr` remains the distinct assertion-and-declaration of a returned
  empty relation value. Both forms are implemented in the supported fragment.
- Provide `unless f` as a primitive domain-complement test and `if f` as its
  redundant positive counterpart. Both return the unchanged input on success:
  `if f` is defined exactly on `dom(f)`; `unless f` exactly outside it.
  `if f = unless (unless f)`. These inspect one-step definedness, not the eventual
  evaluation of symbolic outputs. Their supported symbolic domain representation
  must allow terminating analysis and lookup.
- The static analyzer must terminate on every input. This is a hard requirement,
  not a best-effort property. Definitions cannot execute recursion; recursive
  computation is represented only as symbolic data for a separately selected
  evaluator. Analysis must not repeatedly execute symbolic recursion requests.
- Termination and completeness are separate requirements. Outside an explicitly
  supported decidable fragment, analysis may terminate with an unsupported or
  unknown result. For mandatory proof obligations, an assertion that cannot be proved or disproved
  is an error, not a warning. This includes an unproved `empty` assertion and failure to
  establish an ordinary binding's required nonemptiness. Distinguish an unproved
  assertion from a disproved assertion in diagnostics; neither is accepted.
  This default acceptance policy is provisional. Explicit permissive assertions
  for diagnostic partial equalities are a separate policy; bare representation
  assertions do not have an unprovable comparison outcome. Never report an
  unproved property as established. Residual symbolic results may preserve the
  unresolved expression and constraints without satisfying a required assertion.
- Inspectable relations, left-biased `else`, relational `then`, and explicit
  acknowledgment of empty definitions form the core.
- Identity is expressible as one symbolic association with a local bound
  parameter. Bound-name changes preserve definition equality.
- Ordinary lookup and symbolic expression construction are syntactically distinct.
- Explicitly quoted or constructed expression data are values that can be constructed, matched, consumed, and
  transformed. Producing one is successful one-step evaluation regardless of
  whether a later evaluator terminates.
- Defer colon-prefixed literal symbols. Use strings for textual labels and
  module-bound `new` tags for nominal identity; keep both distinct from parameters
  and lexical binding references.
- Provide lexical scope, namespaces, and modules with explicit exports and imports.
  Qualified names select exported bindings; importing an exported reference does
  not require passing it as a runtime parameter.
- Seal exported joint constraint contexts. Each import and explicit re-export
  boundary freshens logical variables as a whole context, preserving internal
  sharing and correlations while isolating importers, including diamond dependency
  paths. Each explicit import instance is independent; references and aliases of
  that instance share its context. Refinements specialize all dependent exports
  and calls within the instance. Ordinary imports preserve nominal tags; explicit
  generative imports freshen local declaration tags consistently throughout the
  instance and preserve dependency tags. The syntax is `import new Alias from "path"`.
  The importer supplies any desired bridge between separated nominal families;
  conversion is not guaranteed. Strings provide structural labels, and shared
  protocol tags can come from explicit dependencies; colon-prefixed literal
  symbols remain deferred. Ordinary imports and selected sealed exports have an initial implementation;
  generative imports are also implemented. See
  [module boundaries](module-boundaries.md).
- Support separate and incremental compilation against sealed module interfaces.
  Backward propagation refines shared bindings within a module and imported
  instances within the importer; it must not require whole-program analysis or
  specialize the compiled exporter. Reuse unchanged artifacts and invalidate
  affected dependents on relevant interface changes. Preserve complete exported
  constraints, residual obligations, correlations, and nominal identities through
  caching. This is required future functionality, not implemented support.
- Keep fresh tags, textual strings, values, and lexical binding references distinct. Provide
  explicit binding-reference capture where needed rather than overloading
  `symbol-of` based on whether its argument is a literal or parameter. Capture is
  syntax aware of bindings, not a relation that recovers provenance from a value.
- Ordinary parameters forward supplied values or explicit references unchanged.
  An escaping expression referring to a local binding must retain its environment
  or be transformed by capture-avoiding substitution; lexical scope cannot depend
  on the caller's names.
- Use ordinary call syntax for lookup, with distinct quotation/building syntax.
  Implement expression builders as ordinary relations wherever possible; specify
  special binding/self-reference capabilities separately.
- Provide structured symbolic constructors and quotation/quasiquotation facilities
  with explicit insertion and defined binding behavior.
- Support fresh atom allocation as an explicit runtime/evaluator capability,
  preserving the extensional core through explicit state or an effect protocol.
- Keep alternative evaluators possible, including concrete, partial, and abstract
  evaluation. How much can be implemented in Exfol remains open.

## Concordance proposal

Concordant relations “agree on the things they say.” The proposed definition

```text
eq = { [?x, ?x] => yes }
concordant = { [?f, ?g] => eq([?f(?x), ?g(?x)]) }
```

uses an unsupplied logical input whose joint solution space is refined by its
uses. It does not implicitly demand universal equality. The solver may discover
unrestricted, constrained, inconsistent, or unresolved solutions; a successful
constrained answer is meaningful, not a failed universal proof. Inspection of the
inferred restrictions is part of the intended demo. Branch-local structural refinement is implemented in inspection; parameterized
rule bodies remain unimplemented. Explicit inspection-residual resumption is
available; see [the contract](resumption.md).

This construction compares successful calls on shared inputs. It does not detect
inputs present in just one relation's domain, so even unrestricted agreement
relative to the common domain is weaker than relational equality. With multiple
outputs, an equal pair from the Cartesian product is also weaker than equality
of complete output sets. Keep genuine relation-equality procedures separate.
Returning `yes` alone must not discard restrictions governing the result's
existence; how those joint restrictions are exposed remains solver work.

The pointwise precursor in `test/higher-order/pointwise-agreement.exfol` explicitly
supplies the input. It returns `yes` where two single-valued lookups agree and
fails for differing or absent outputs. It remains an active failing acceptance
example until parameterized rule-body evaluation is implemented.

`examples/equality-relation.exfol` demonstrates `eq` independently: successful
matching returns the closed relation value `yes`. Shared variable occurrences can
already prove agreement without instantiation; an equality requiring refinement
now returns a constrained result rather than assigning the original unknown.

## Critical assessment: are symbolic expressions enough?

Quotations and explicitly constructed expression data are first-class values: programs may match and transform their structure. Residuals are evaluator-level descriptions of unfinished work, not first-class Exfol values. Components and external tools may inspect, transfer, refine and resume residuals while preserving their meaning; ordinary Exfol programs must not match, compare, quote as data, or branch on residual structure or the fact of suspension. Dependent computations retain their unresolved obligations; independent work may proceed. Compatible improvements in evaluator capability may resolve more work but must not change previously justified semantic results. Constrained free variables are ordinary underspecified values, not residuals. Reconstructible source for a residual denotes the pending computation, not a quotation of it.

Explicit expression data are a suitable extension boundary for representing requests and alternative interpretations. Residual computations instead cross evaluator/component boundaries under the [solver and evaluator contract](spec/solver-and-evaluator-contract.md). They do not by themselves
provide the behavior requested by those expressions. The claim is accepted as an
architectural hypothesis, not a guarantee that every extension needs only syntax.

In particular, later work must supply:

- Binding, capture-avoiding substitution, and reference identity for higher-order
  expressions, quotation, and symbolic self-reference.
- An evaluator protocol for steps, completed values, residual expressions, and
  effects. Freshness and I/O need execution semantics, not only request tags.
- A defined multivalued lookup interface and explicit treatment of alternatives.
- A domain/pattern representation closed under the operations promised by the
  core. Overlaying symbolic rules may require exclusions; composition may require
  constraints that simple term unification cannot express.
- Analysis boundaries: exact boolean/finite checks do not imply exact emptiness,
  equivalence, or terminating lookup for arbitrary symbolic extensions. A residual is not a successful value and cannot substitute for a membership
  decision when deciding whether `else` should fall back.
- Explicit sequence and sequence-pattern semantics for variadic relations.
- Equality rules distinguishing alpha-equivalence, selected normalization laws,
  fresh-atom identity, and broader relational equivalence. Hashes do not establish
  arbitrary semantic equality.

Proceed with the small core and syntax examples. Keep runtime capabilities
explicit, add symbolic forms with specified semantics, and do not promise that
future effects or evaluators leave all analysis guarantees unchanged.

See the [roadmap](roadmap.md), [syntax reference](syntax-and-examples.md), and
[open questions](open-questions.md).

See [lexical captures](captures.md) for implemented enclosing-scope references,
shared logical captures, nonrecursive supporting bindings and their termination argument.

See [reusable stopped computations](residual-source.md): a refusal must expose
ordinary reconstructible source with saved operands, scope, constraints and
resolved effects. Single residuals and per-alternative output are implemented;
a single expression combining mixed completed/stopped alternatives remains open.

# Implementation roadmap

This roadmap starts with a small boolean demo and grows only after the relational
semantics are explicit. Syntax in these notes is illustrative. The phases below
track the design milestones; some finite-fragment work is already implemented,
as summarized below. Remaining generalizations are planned.

Implement the initial prototype in Haskell with Nix-provided GHC/Cabal and HLS,
GADTs where appropriate, qualified imports, documented algorithms, and executable
doctests. Provide a reproducible developer environment and build/test entry points;
include `vscodeWithExtensions` packaging and common-task launch scripts. See the
[implementation approach](implementation-approach.md) for teaching, testing, and
tooling expectations. The source-located parser and example fixtures are implemented;
the general residual-constraint solver remains planned. A finite/cofinite evaluator implements eager relation operations
and named exits, with injectable UUID allocation for `new`. First-order symbolic
matching, eager composition, reversal, positive guards, and output-only results
are implemented through a separate scope-safe rule kernel. Symbolic exclusions,
residual computations, and general constraint solving remain planned; see
[evaluation support](evaluation.md). See the parser contract in
[syntax and examples](syntax-and-examples.md).

Hard constraint for every phase: the static analyzer terminates on every input.
Definitions cannot execute recursion; symbolic recursive expressions are data.
Every analysis and normalization algorithm must have a termination argument, and
unsupported cases must produce a terminating diagnostic rather than unbounded
evaluation. Separately selected program evaluators may diverge.

## Immediate priorities

The numbered sections below organize the design milestones; the current execution
order is:

1. **Equality assertions — first pass complete.** `assert left == right` checks
   supported equalities in Exfol integration programs. The CLI can check files
   without an exit binding. Disproved and unproved assertions are distinct errors;
   broader symbolic equality remains incremental work. See milestone 3a.
2. **Residual constraints and resumable solving.** Preserve unresolved expressions,
   scope, and constraints; extend symbolic overlay and negation without guessing.
3. **Higher-order closure.** Support relation-valued association inputs/outputs,
   parameterized application, and lexical captures; satisfy the active acceptance
   tests without excluding admitted value families.
4. **Functional relations.** Implement the `function` requirement and first-match
   policy; investigate its dual separately.
5. **Data sugar.** Elaborate visitor constructors to relations and fresh tags,
   preserving inspectable behavior and diagnostic provenance.
6. **Inspection and diagnostics.** Explain eliminated branches and evaluate whether
   inspecting constructed relations makes outward-propagating failures practical.
7. **Usable inductive data families.** Demonstrate recursive constructor families
   such as lists and trees, constructor/destructor round trips, pattern matching,
   and useful structurally recursive operations through explicit recursion schemes
   and a selected evaluator. Finite manually assembled examples alone do not
   complete this priority. Preserve terminating mandatory analysis and explicit
   residual results when evaluation cannot proceed. General induction proofs,
   coinduction, and codata reasoning can remain later work.

Inductive data support is important to Exfol's usefulness and is an immediate
experimental objective, not merely a speculative extension. These priorities may
share implementation work. Equality assertions are available without waiting for
completion of the general symbolic solver; residual constraints are next.

## 1. Specify the finite relational core

- Add primitive reversal (`converse`, provisional name), swapping each
  association's input and output. Cover multivalued inverses, double reversal,
  reversal of composition, and the empty relation.
- Evaluate `then` and `else` immediately at compile time, constructing the resulting
  inspectable association tables. Do not introduce deferred composition or overlay
  evaluation in the first pass. Supported symbolic rules remain association data.
- Define literal values, pairs, associations, relations, and `empty`.
- Specify relation equality extensionally, with duplicate associations removed.
- Specify `else` as left-biased overlay by input domain, independently of the
  `function` keyword.
- Specify `then` as relational composition, including existential intermediate
  matches and deduplication of resulting associations.
- Record associativity, the two-sided identity of `empty` for `else`, and its
  two-sided annihilator behavior for `then`.
- Clarify how ordered source definitions and `function` first-match commitment
  determine the resulting extensional relation, including conflicting outputs.
  Implement this accepted requirement explicitly; reserving the keyword in the
  parser does not implement it. Cover selected rules with multiple outputs or
  output-only parameters, which first-rule selection alone cannot make functional.
- Explore a dual left-uniqueness modifier: every output has at most one input,
  equivalently the converse is functional. Choose its name and conflict policy
  separately. Cover relations satisfying either property, both, or neither;
  do not confuse uniqueness with totality or surjectivity.
- Define a lookup result that distinguishes failure from success returning the
  empty relation as a value.

Completion criterion: small finite examples have unambiguous lookup, overlay,
composition, and equality results.

## 2. Add symbolic associations and identity

Closure milestone: relations must accept and return any admitted value, including
other relations and singleton relations representing associations. The executable
acceptance cases in `test/higher-order/` cover relation keys/results, higher-order
application, lexical capture, composition builders, and output mapping. Missing
support remains ordinary failing tests. Reduce eager expression-language power if
needed to preserve closure and terminating mandatory analysis, rather than remove
relation values from either association position.

Binder-safety milestone for the general Core representation: the current raw `Association` permits incorrect binder
sets. Before implementing producers or transformations (substitution, composition,
overlay, reversal, and normalization), replace unchecked construction with a
scope-safe representation or a validated, encapsulated construction API. Prefer
deriving redundant occurrence information rather than caching it independently.
Traversal must include input, output, and constraints, respect nested binders, and
distinguish local parameters from captures; simply binding all encountered IDs
would change lexical meaning. Cover dangling references, accidental capture,
freshening, output-only parameters, and variables appearing only in constraints.
Unused local binders are not automatically dangling references; specify whether
they are allowed or normalized away. Correctness takes priority over traversal
cost until measurements demonstrate a problem.

The evaluator already uses a private canonical representation for its finite/identity
fragment; this milestone concerns extending the general symbolic Core safely.

The representation skeleton is in `src/Exfol/Core.hs`: GADT terms and recursive
constraint formulas, shared solution spaces, and separate diagnostic provenance.
It is representation only, not an implemented solver or normalized relation API.
See [development instructions](development.md) for the Nix environment and checks.

Accepted first-pass direction: represent identity using one association with a
locally bound abstract parameter, rather than enumerating a universe of values:

```text
identity = { ?x => ?x }
```

- Distinguish bound parameters from fresh tags and strings. Scope each rule's parameters
  to that association for the initial implementation.
- Represent bindings independently of names, using de Bruijn indices, abstract
  binding trees, or another canonical binding representation.
- Recognize alpha-equivalent definitions as equal: `{ ?x => ?x }` and `{ ?y => ?y }`
  have the same internal definition.
- Implement input matching and capture-avoiding substitution with parameters as
  constrained logical variables, including output-only variables. Preserve shared
  variable identity and correlations across input/output structures.
- Start the terminating solver with structural equality, finite alternatives,
  and supported exclusions needed by overlay and guards. Conjoin simultaneous
  requirements and disjoin alternative association matches. Give each algorithm
  a termination argument; relation application uses already constructed rules.
- Use recursive constraint formulas to represent mixed intensional and finite
  extensional restrictions without a separate mixed-state datatype. Preserve a
  variable's identity separately from the shared formula. `AllOf []` represents
  unrestricted assignments and `AnyOf []` no assignments. Constraint normal form
  is explicitly deferred; document that raw syntax is not semantic equality.
- Implement symbolic composition through matching/unification of intermediate
  expressions, with fresh rule-local variables and explicit failed matches.
- Extend the representation for reversal of symbolic rules: reversing
  `{ ?x => "fixed" }` gives `{ "fixed" => ?x }`, whose output is not determined
  by input matching. Specify constrained output parameters and their lookup and
  enumeration behavior; do not silently reject or misinterpret this consequence
  of reversing a supported relation. There is no blanket restriction requiring
  output variables to be determined by input matching.
- Establish `identity then f = f` and `f then identity = f` for the supported
  fragment through normalization.
- Enumerate identity's symbolic definition as one association. Keep enumeration
  of concrete instances separate; it is not required for this phase.
- Specify how finite exceptions shadow or are shadowed by symbolic input patterns
  under `else`. Preserve exclusions symbolically where necessary, or report an
  explicitly unsupported case rather than silently changing the relation.

Completion criterion: identity lookup returns its input; renaming its parameter
does not change equality; composing identity with finite boolean relations
preserves those relations; overlay examples obey input-domain precedence.

## 3. Build the boolean demo and exact static checks

- Express boolean identity, negation, and binary boolean operators using the
  supported association forms and pair inputs.
- Add parallel predicate examples using restricted identities: success/failure
  rather than literal boolean results, `else` as OR and `then` as AND on this
  fragment, and complement initially relative to an explicit finite universe.
  Test successful returns of literal false and symbolic requests separately from
  lookup failure. Global complement works for finite tables and finite modifications of identity;
  general symbolic complement awaits decidable exclusion rules.
- Implement `unless` as domain complement and provide redundant `if` as the
  positive domain guard, equivalent to double `unless`. Cover guard-preserving
  input behavior, ordinary fallback, and complementary guarded branches for
  committed conditionals. Establish a terminating symbolic exclusion algorithm
  for the supported fragment before promising general guards.
- Provide an inspectable representation of composition and its normalized result.
- Compute exact domains and ranges for finite boolean cases, propagating matching
  constraints both forward and backward through composition.
- Reject ordinary definitions yielding empty. Implement `empty name` as an empty
  declaration and `empty name = expr` as a statically checked assertion of
  emptiness. Provide prelude `yes` and `no` with the appropriate declarations.
- Apply the checked-binding rule to independently named parameter solution spaces
  and let bindings, with explicit `empty` for a verified empty solution space.
  Select their syntax separately. Unsatisfiable rule-local branches disappear;
  surviving branches keep the enclosing relation nonempty. Test equality to the
  empty relation as a valid value, separately from absence of any satisfying value.
- Demonstrate functionality, overlapping cases, shadowed alternatives, and empty
  composition checks with explanations grounded in actual associations.
- Propagate constraint-based branch elimination into the final constructed
  relation. Omission and retained diagnostic records must be semantically
  indistinguishable. Optionally retain provenance and conflict explanations for
  programmer feedback, including witnesses/counterexamples where available.
  Compare lookup, association iteration, equality, guards, overlay, and further
  composition against a relation constructed without the eliminated branch.
- Evaluate the usability hypothesis behind outward domain refinement: can a
  programmer identify an unexpectedly missing branch by inspecting the composed
  relation, with and without explanatory provenance? Include examples where a
  partial match causes failure only at a later caller. Inspection must expose
  actual surviving behavior; explanations must not restore eliminated branches.
- In that same optional provenance pass, retain explanations for inconsistent
  variables and joint constraints, including originating refinements and conflict
  evidence. Show a concrete witness/counterexample when appropriate, or a
  contradiction/unsatisfiable core otherwise. Compare solving with provenance
  enabled and disabled: solution spaces, substitutions, branch elimination,
  equality, and static acceptance must be unchanged.
- Distinguish an analysis result of unknown or unsupported from a proof of empty
  or nonempty. Apply the provisional policy that undetermined required checks are
  errors, not warnings, and explain where analysis stopped. Keep this policy open
  to revision without treating an unproved property as established.

Completion criterion: the demo explains both successful compositions and static
errors without requiring separately declared value-classifying types.

## 3a. Equality assertions (first pass complete)

Implemented: `assert left == right`, exact concrete/table equality, proof by
identical alpha-normalized symbolic rules, complete alternative-set comparison,
located disproved/unproved diagnostics, CLI check mode, and integration examples.
See [support and limits](evaluation.md#equality-assertions). The following requirements
remain the contract when extending the supported fragment:

- Preserve declaration syntax `assert left == right`, with optional semicolons
  and ordinary expression precedence on either side.
- Assertions check an existing equality rather than add a constraint or choose
  substitutions that make it true. Checks involving unresolved variables quantify
  over all assignments admitted by their shared context; preserve this behavior
  when residual constraints are added, rather than testing existential satisfiability.
- Define equality for supported values: literal equality, nominal identity for
  fresh tags, alpha-equivalence for bound parameters, and extensional equality for
  relations. Structural AST equality or matching hashes alone cannot establish
  arbitrary relational equality. Implement a terminating supported fragment first.
- Relate `empty name = expr` to checking equality with the empty relation, while
  preserving its declaration role. Keep failed lookup distinct from a successfully
  returned empty relation; specify how failed assertion operands are diagnosed.
- Report unequal terms with useful differences or a distinguishing association
  where available. Report unsupported/undetermined comparisons as unproved
  assertions, not successes. Provenance may enrich diagnostics without changing
  equality or acceptance. Every assertion check must terminate.
- Use assertions in example programs to state relational laws, expected results,
  and alpha-equivalence cases as their supporting operations are implemented.
  Include false assertions and unsupported comparisons as diagnostic tests.

Completion criterion: source programs can check supported equalities without
altering the terms or refining their solution spaces, and false or unproved
assertions receive terminating diagnostics. Assertion syntax, variable semantics,
and supported equality decisions are documented.

## 3b. Add unbiased union and relational comprehensions

- Add set union of associations, without `else`'s input-domain precedence.
  Overlapping inputs retain all distinct outputs, so union need not preserve
  functionality. Deduplicate associations according to the supported equality
  rules. Choose concrete syntax and precedence before extending the parser.
- Design relational comprehension syntax for matching associations from source
  relations, imposing constraints, and constructing output associations. SQL-like
  `from`/`where`/`select` is a starting proposal, not an implemented grammar.
- Specify lexical scope for introduced variables, outer captures, and repeated
  variable occurrences. Preserve correlated assignments across source matches;
  avoid independent per-variable candidate sets.
- Demonstrate `then`, intersection, projection/rearrangement, and parallel
  composition as comprehensions. For example, the following schematic query
  denotes `f then g`:

  ```text
  from x => y in f
  from y => z in g
  select x => z
  ```

- Evaluate comprehensions into inspectable relations at compile time, with set
  semantics and the existing checked-empty-definition rules. Start with finite
  sources and supported symbolic constraints; establish terminating algorithms
  before expanding the accepted fragment.
- Investigate correlated existence/absence tests separately. Association
  difference tests absence of an entire pair, unlike `unless`, which tests domain
  absence. Do not assume unrestricted correlated negation is already supported.
- Add source examples, parser tests, highlighting, and semantic tests alongside
  each implemented syntax form. Keep SQL-style NULL, bags, ordering, aggregation,
  and recursive queries outside this milestone.

Completion criterion: examples distinguish union from overlay and construct the
listed derived operations through comprehensions, preserving correlations and
duplicate elimination. Required analysis terminates; syntax and support limits
are documented explicitly.

## 4. Normalize and optionally content-address definitions

- Define a terminating normalization procedure for the supported fragment,
  including alpha-equivalence and agreed relational laws.
- Separate canonical-definition equality from broader semantic equivalence;
  do not promise a decision procedure for arbitrary relation equivalence.
- Preserve `else` ordering and its domain exclusions during normalization.
- Consider content hashes of canonical definitions for sharing and storage, with
  human-readable names stored separately. Hashing is optional infrastructure,
  not a prerequisite for symbolic identity or a proof of behavioral equivalence.

Completion criterion: supported equivalent forms normalize consistently, and
different parameter spellings cannot affect their canonical identity.

## 4a. Add lexical scope, namespaces, and modules

- Support fresh module tags via declarations such as `Maybe { some = new; ... }`.
  Preserve practical uniqueness across modules and against other fresh declarations, and
  retain identity through aliases/imports. Prevent structural deduplication of
  distinct fresh declarations. Specify persistence and allocation lifetime before
  implementing separate compilation or module instantiation.
- Define lexical name resolution, shadowing, qualified names, exports, and imports.
- Distinguish fresh tags, strings, relation values, and explicit binding references.
  Imported exported references retain their meaning without mandatory runtime
  parameter passing between modules.
- Design explicit lexical reference-capture syntax; avoid a value-level
  `symbol-of` that attempts to recover a binding from its value.
- Let builder parameters forward their supplied targets directly. For expressions
  that capture local bindings, specify environment capture or capture-avoiding
  substitution, preserving alpha-equivalence.
- Decide whether application targets identify bindings or canonical definitions;
  separate names for identical definitions need not imply identical bindings.
- Specify symbolic self-reference and module dependency handling without executing
  recursive definitions or compromising analyzer termination.

Completion criterion: examples cover renamed parameters, shadowed names, imported
targets, and escaping symbolic expressions; all retain lexical meaning and the
analyzer terminates. Syntax design can begin earlier, alongside the boolean core.

## 5. Explore nested relations and curry/uncurry

- Keep relations on pairs and relations returning relations distinguishable until
  their equality and observation rules are decided.
- Implement explicit experimental curry/uncurry conversions.
- Compare canonical flattening with lossless encodings that preserve the outer
  domain and, when needed, inner grouping identifiers.
- State and check round-trip laws, especially for `no` versus `{ "a" => no }`.
- Determine whether the chosen structure supports an adjunction; do not assume
  an invertible encoding alone establishes one.

Completion criterion: each conversion states what information it preserves and
whether it preserves intermediate lookup success.

## 6. Extend symbolic computation deliberately

- Keep `then` exclusively relational composition, with no implicit lifting of
  primitive values. Design any piping syntax separately. `this` is reserved for
  possible self-reference; define its lexical binding and symbolic execution
  semantics before adding any expression form.
- Use relations over the fixed built-in value categories for programmer-defined
  data families. Preserve finite inductive constructor encodings as well as
  candidate codata observation encodings; do not equate relation representation
  with coinductive semantics. See [data and codata](data-and-codata.md).
- Implement first-pass data sugar as visitor-accepting relations capturing tagged
  constructor payloads, with one fresh tag per constructor declaration. Test
  visitor dispatch, identity-visitor payload recovery, independent captures, and
  recursive fields kept as values. Define prospective codata sugar separately
  through observation selectors and explicit suspended successor requests; do
  not implement it as an unexplained converse of a constructor relation.
- Define explicit symbolic recursion schemes and the boundary between constructing
  an expression and asking the runtime to evaluate it.
- Support symbolic self-application requests, built as `selfExpr([p, ...])` in the syntax proposal,
  as ordinary matchable, consumable, transformable output values. Fix their syntax,
  self-reference binding, and argument-expression rules before implementation.
- Base recursive-relation definedness on the successful one-step output, not on
  termination of repeated evaluation. Demonstrate a relation returning a symbolic
  self-request forever while each step remains defined; keep evaluator divergence
  distinct from lookup failure and a returned empty relation.
- Explore parameterization across multiple associations only with explicit scope
  and justified distribution laws. Do not interpret binding implicitly as union
  over every possible value.
- Investigate restricted identities as descriptive domains, the proposed unit-type
  role of identity, polymorphic definitions, and effects.
- Extend constraint solving with new data types, including experiments with
  inductive constructor structures and constraints over arbitrary depths. Record
  supported fragments and limits as experimental results. Finite structural
  matching and general inductive-domain reasoning are separate milestones; neither
  licenses recursive execution during analysis or a nonterminating solver.
- For every extension, revisit decidable lookup, symbolic enumeration, equality,
  and the guarantees available to static analysis.
- Prototype evaluator relations in Exfol, starting with explicit one-step
  transformations and a runtime driver. Identify which primitives are actually
  required rather than assuming evaluators cannot be self-hosted.
- Explore alternative concrete, partial, and abstract evaluators over the same
  symbolic expressions, documenting their policies, residual outputs, and any
  soundness guarantees. See the [evaluator design questions](open-questions.md#evaluators-as-relations-and-alternative-execution-semantics).

Completion criterion: extensions document their semantic and analysis boundaries
without weakening the boolean core's established guarantees implicitly.

## Deferred concern: expansion and space

Preserve immutable relation semantics. Consider storage reuse when exclusive
ownership or another sound analysis proves that no alias can observe an update;
account for nested sharing, closures, and retained versions. This is an internal
optimization and does not introduce programmer-visible ownership mechanisms.

Immediate compile-time relation construction may cause large results, long
compilation, and large binaries. Revisit sharing, compression, lazy materialization,
or runtime generation only after the initial semantics and examples work. Any such
implementation must preserve the programmer's extensional table abstraction and
inspection/iteration operations. This is deferred work, not a change to the
first-pass requirement to execute `then` and `else` at compile time.

## Starting references

- [Unison's content-addressed definitions](https://www.unison-lang.org/docs/tour/_big-technical-idea/):
  positional variable references and names separate from definition identity.
- [Harper, abstract binding trees](https://www.cs.cmu.edu/~rwh/pfpl/abbrev.pdf):
  binding structure and alpha-equivalence.
- [Open design questions](open-questions.md): identity, parameters, nested relations,
  and relevant database literature.

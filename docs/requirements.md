# Requirements and extension boundaries

## Accepted direction

- Provide general compile-time equality assertions between terms, beyond the
  empty-relation assertion. Concrete syntax is open (a candidate is
  `assert left == right`). Assertions verify equality, not merely whether adding
  an equality constraint would be satisfiable. Required checks terminate; false
  or unproved assertions must not pass. Equality must respect nominal tags,
  binding/alpha-equivalence, and extensional relations within the supported
  decidable fragment. Quantification over unresolved parameters remains to be
  specified. This mechanism is planned, not implemented by the current parser.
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
  value is a static error unless explicitly marked `empty`. Use the same checked
  binding principle as relation declarations; parameter/let syntax remains open.
  Equating a parameter to the empty relation is satisfiable and is distinct from
  an empty solution space.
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
  including those in other modules, for all practical purposes. Imports and aliases
  preserve the existing identity rather than allocate another. Structural
  normalization/content deduplication must not merge distinct fresh declarations.
  The qualified name `Maybe.some` resolves the tag value directly; no `symbol-of`
  operation is required. Allocation lifetime, persistent identity across builds,
  and module instantiation mechanics remain to be specified. This declaration-time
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
  unknown result; the acceptance policy for such results remains to be specified.
  It must never report an unproved property as established.
- Inspectable relations, left-biased `else`, relational `then`, and explicit
  acknowledgment of empty definitions form the core.
- Identity is expressible as one symbolic association with a local bound
  parameter. Bound-name changes preserve definition equality.
- Ordinary lookup and symbolic expression construction are syntactically distinct.
- Symbolic expressions are values that can be constructed, matched, consumed, and
  transformed. Producing one is successful one-step evaluation regardless of
  whether a later evaluator terminates.
- Defer colon-prefixed literal symbols. Use strings for textual labels and
  module-bound `new` tags for nominal identity; keep both distinct from parameters
  and lexical binding references.
- Provide lexical scope, namespaces, and modules with explicit exports and imports.
  Qualified names select exported bindings; importing an exported reference does
  not require passing it as a runtime parameter.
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

## Critical assessment: are symbolic expressions enough?

Symbolic expressions are a suitable extension boundary for representing requests,
residual computations, and alternative interpretations. They do not by themselves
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
  equivalence, or terminating lookup for arbitrary symbolic extensions. Residual
  syntax is a successful value, but cannot silently substitute for a membership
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

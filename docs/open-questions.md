# Open design questions

These notes record questions and candidate solutions, not additional language
commitments except where explicitly identified as accepted. Examples follow the
[syntax reference](syntax-and-examples.md); mathematical laws and set-builder
notation are marked separately. The grammar is not yet final.
The agreed relational core is summarized in [the README](../README.md).
The [implementation roadmap](roadmap.md) records the planned phases.

Accepted first-pass decision: identity will be expressible as one symbolic
association `{ ?x => ?x }`, with an association-local bound parameter, matching and
substitution, and equality insensitive to bound parameter names (alpha-equivalence).
This does not require enumeration of all concrete values. Broader binding scope,
general semantic equality, and content-addressed storage remain separate questions.

## Identity, its universe, and descriptive types

The first-pass global identity has one symbolic association:

```text
identity = { ?x => ?x }

# Mathematical laws (I denotes identity):
I then f = f
f then I = f
```

For a fixed collection of relations with the agreed composition, a two-sided
identity is extensionally unique. If both I and J are identities, then
`I = I then J = J`. This does not require declared types.

Restricted identities can nevertheless be distinct values:

```text
booleanIdentity = { true => true; false => false }

# Mathematical notation for a restriction:
I_A = { x => x | x belongs to A }
```

Such restrictions could follow from the domain of an existing relation rather
than from a separately declared type. The global identity could therefore serve
the role often filled by a polymorphic identity, while restricted identities
describe narrower domains.

Open questions:

- What is the universe of values, particularly when relations and symbolic
  expressions are themselves values?
- Which canonical binding representation implements the accepted single symbolic
  association, and which further symbolic patterns are supported?
- `if f` constructs identity restricted to the domain of f in the supported
  evaluator fragment. Which richer symbolic domains can remain decidable?
- `[]` is the preferred unit value, with `{ [] => [] }` describing its singleton
  domain. Global identity remains the unit of relational composition, a separate
  property. How should descriptive domains be exposed to generic data builders?

## Parameter binding

The initial representation uses variable IDs and a shared recursive constraint
formula, with finite candidates as one constraint form. This represents mixed
intensional/extensional restrictions without another state constructor. A normal
form is deferred. See [Exfol.Core](../src/Exfol/Core.hs); it defines representations
only and does not yet solve constraints or implement alpha-equivalence.

Optional diagnostic provenance for inconsistent parameters should share a pass
with eliminated-association explanations. Conflict evidence, originating
refinements, and witnesses where appropriate remain outside the semantic solution
space. Recording them must not change what an empty variable means or how later
solving behaves.

Accepted refinement: parameters are constrained logical variables. Equality,
conjunction of requirements, and disjunction of alternative association matches
refine their solutions while retaining correlations between variable occurrences.
Output-only variables remain symbolic; caller instantiation is not mandatory in
general. Inconsistent constraints remove a rule-local branch. For independently
checked parameter/let bindings, an empty solution space is a static error.
`assert empty` checks absence without declaring a name; `empty` names an empty
relation value. Equality to that value is not an empty solution space.
Parameter/let declaration syntax remains open. First-order source bindings and
inspection already retain constrained results; broader capture and resumption
interfaces remain planned.

Solver features will grow with the value language, with termination required for
each extension. Inductive structures are an experiment: supporting finite
constructor matching does not settle arbitrary inductive-domain constraints.
Discovering a limitation is a useful outcome rather than a design failure.

De Bruijn indices are a possible representation for references to enclosing
parameter binders in symbolic expressions. They address binding and substitution,
not identity's uniqueness or the semantics of currying.

Suggested approach: define binding, scope, and substitution first, then choose
whether names, indices, or another representation best supports inspection and
parameter propagation. The first pass selects association-local binding and
name-independent equality; the specific internal binding representation has not
been selected. The larger expression-scoped binders discussed here remain open.

## Currying, uncurrying, and equality

Candidate conversions relate a relation on pairs to a function returning
relations:

```text
uncurried = { ["a", "b"] => "c" }
curried = { "a" => { "b" => "c" } }
```

The intended complete-application law is (a and b stand for supplied values):

```text
uncurried([a, b]) = curried(a)(b)
```

This correspondence does not by itself make the two values equal: their inputs,
outputs, and inspectable structure differ. The conventional product–exponential
adjunction relates forms through a natural correspondence, rather than literal
equality of their association sets. Whether Exfol supports such an adjunction
requires a choice of objects, morphisms, products, and equality.

### Information lost by ordinary flattening

```text
empty p
q = { "a" => {} }
```

Lookup at `"a"` fails in p, but succeeds with an empty relation as its value in q.
Ordinary uncurrying maps both to the empty relation because neither has a complete
two-argument path. Flattening may also merge distinct inner relations associated
with the same outer input.

Thus unrestricted curry and uncurry are not mutual inverses under these
interpretations. This matters because intermediate success controls flow in Exfol.

### Candidate 1: preserve the outer domain

Represent a function returning relations using an outer-domain relation plus
flattened edges:

```text
f = { "a" => {}; "b" => { "c" => "d" } }

# Outer domain encoded as a restricted identity:
Outer = { "a" => "a"; "b" => "b" }
# Edges encoded as a relation on pairs:
Edges = { ["b", "c"] => "d" }
```

Reconstruction creates one inner relation for each entry in Outer, including an
empty relation when no edges match. Require every edge's outer input to occur in
Outer. This preserves intermediate lookup success without a null placeholder.

For an outer relation with multiple distinct inner relations at one input,
additional identifiers or equivalent grouping information are needed. The outer
input alone is sufficient when the outer relation is a function.

Tradeoff: the lossless flattened representation contains more information than a
plain relation on argument pairs. It is a representation conversion, not ordinary
uncurrying alone.

### Candidate 2: canonicalize nested relations

Define ordinary uncurry by flattening all complete paths. Define curry by grouping
edges by outer input, creating one nonempty inner relation per group. For these
conversions, on relations of the appropriate shapes, the mathematical laws are:

```text
N(f) = curry(uncurry(f))
uncurry(curry(r)) = r
curry(uncurry(f)) = N(f)
N(N(f)) = N(f)
```

N unions inner relations sharing an outer input and removes entries with empty
inner relations. The conversions are inverses on canonical nested values, those
for which `N(f) = f`.

Tradeoff: N preserves complete paths but can change intermediate success. It is
not a semantics-preserving normalization of arbitrary Exfol values under the
current lookup behavior. Making it implicit would require restricting values or
changing the relevant equality and observations.

### Other candidates and provisional recommendation

- Reject empty inner relations in canonical curried forms, while allowing them
  elsewhere as ordinary values.
- Identify absent entries with entries returning empty, accepting a change to
  observable lookup semantics.
- Use a tagged presence marker in a flattened encoding; specify its distinction
  from an ordinary output value.

The suggested starting point is to keep curried and uncurried values
distinguishable, provide explicit conversions, and preserve the outer domain
whenever a conversion promises losslessness. Canonical flattening can be a
separate operation that preserves only complete paths. This is a proposal, not an
accepted decision.

## Discussion backlog: solving for relations and converse constraints

The [encoding demonstration](relation-synthesis.md) infers output holes in a
supplied association structure. Looking up a free relation-valued key in a
registry selects an existing relation. Neither currently discovers associations
of a completely unknown relation. Retain the following discussion for future
design; it does not add a new roadmap milestone or change existing priorities.
The roadmap already includes `function` and exploration of its left-unique dual.

### Membership requirements and unknown remainders

With `eq = {[?x, ?x] => true}`, a required `eq([f(3), 9])` succeeds if **any**
output of `f(3)` is `9`. For `f = {3 => 9; 3 => 10}`, the matching alternative
succeeds and the other alternative fails without deleting `3 => 10` from `f`.
Bare `assert f(3) == 9` instead compares complete output sets and fails here.

For an unknown relation, the proposed inference is therefore a membership
requirement: `3 => 9` must be present. Additional associations, including other
outputs at input `3`, remain permitted. Do not silently choose the singleton
relation as the complete solution. The current evaluator still stops on a lookup
whose target is a completely free variable; recording these membership obligations
is future solver work, not implemented behavior.

The accepted direction is a constrained symbolic remainder, schematically
`{3 => 9; ?x => ?y}` with restrictions justified by the observations. Its local
parameters are fresh per lookup; it is not one captured unknown pair. In the
unresolved solution-space interpretation, permitted pairs need not all be
present: the unspecified subset is what remains unresolved. This must not be
confused with the ordinary completed rule admitting every pair. See
[the decision, reasoning and implementation obligations](relation-synthesis.md#accepted-direction-constrained-symbolic-remainders).
For unrestricted multivalued relations, membership alone does not justify
`?x != 3`: additional outputs at `3` remain permitted. General remainder solving
is planned, not current evaluator behavior.

### Functionality and left-uniqueness constraints

`function` and the discussed dual `injective` gain a use as persistent constraints
on unknown relations. Use **left-unique** for the mathematical property and
`injective` as the provisional source spelling, not implemented syntax. An
injective relation may still associate one input with several outputs: this
constraint alone does not require functionality. The trigonometric term
‘cofunction’ concerns complementary angles and is unrelated to this converse
duality. For a required association `3 => 9`:

- Functionality requires at most one output per input, forbidding `3 => y` for
  `y != 9`.
- Left-uniqueness requires at most one input per output, forbidding `x => 9` for
  `x != 3`.
- Both together describe a bijection between the relation’s intrinsic domain
  and range. “Partial bijection” applies only relative to larger specified sets;
  Exfol does not attach those sets to a relation.

Keep a uniqueness constraint distinct from constructing a relation by first-match
selection. Selection can discard conflicting associations. A constraint on an
unknown relation must persist and reject incompatible assignments; it cannot
silently discard required associations. How the two uses are exposed syntactically
remains open.

Converse must transport these obligations in both directions:

```text
function(R)   iff injective(converse R)
injective(R) iff function(converse R)
(3 => 9) in R iff (9 => 3) in converse R
```

These are schematic laws, not new source syntax. The original unknown and its
converse are linked views, not independently fresh variables. Refining either
view must constrain the other. Both uniqueness properties are retained when both
hold. Preserve the same linkage for positive and negative association requirements.
Any implementation must retain scope, correlations and reconstructible residuals,
and justify termination of mandatory propagation; this discussion does not commit
to unrestricted higher-order unification or synthesis.

### Reflection over result multiplicity

Do not automatically change a call's result representation between a singleton
value and a collection according to how many alternatives it has. A call with
exactly one distinct output, a relation functional over its entire domain, and
an analyzer currently knowing one output with other branches unresolved are
separate properties. An explicit uniqueness assertion or reification of all call
alternatives might be useful for reflection, but needs a motivating use case and
must retain constraints and stopped branches. This is discussion backlog, not a
new scheduled feature.

## Discussion backlog: programmer-defined rewrite rules

Revisit only if a motivating use case appears. This is a discussion backlog item,
not an accepted feature or a commitment to add a rewrite-rule language.

Questions for that discussion include whether users need an optional expression
transformer, a checked equality lemma, or an extension of an interpretation's
axioms. These have different trust and compatibility consequences. Any rule used
by conservative comparison needs a soundness justification; mandatory application
also needs an enforced terminating strategy. Fuel can bound optional execution,
but cannot make an invalid rewrite correct, and exhaustion proves no inequality.
Do not add arbitrary rewrite execution to the blessed normalizer by default.

The accepted [normalization/comparison contract](normalization-contract.md) applies
to compatible implementation improvements under fixed semantics. Changing the
semantic equations is a separate decision, not a precision improvement.

## Open recursion and the mandatory termination boundary

Open recursion remains optional, not an implemented or required feature. If it
is added, the selected direction is symbolic self requests interpreted by a
specialized evaluator, not implicit execution of `this` in the core evaluator.
It may support object interfaces, method selection and state transitions, but
existing higher-order relations and explicit recursion schemes may suffice.
Reserving `this` does not decide its syntax or binding semantics.

Interleaving with induction requires a compositional termination argument. Two
evaluators whose individual invocations terminate can still delegate to one
another indefinitely, or grow an unbounded concrete relation. Re-entering the
core must not reset a work allowance or evade the decreasing measure justifying
mandatory analysis. Mandatory combined evaluation needs a shared finite bound
or a well-founded measure across delegation; otherwise retain the boundary as
symbolic work. A separately selected unrestricted evaluator may diverge, but
that does not license the core to materialize infinitary relations. Symbolic
representations of potentially infinite behavior remain finite data. Specialized
evaluation also obeys the caller's root-context rollback floor and monotone
refinement contract.

The concern is that invoking a supplied self relation could become a back door
for executing recursive computations in the mandatory analyzer. Calls through
parameters, captures, or higher-order self-application can have the same problem
without a direct reference spelled `this`. Any future design must enforce its
expansion boundary at application, rather than merely scan names for recursion.

Tracking previously selected association branches is a possible conservative
stopping heuristic, not a termination decision procedure. A terminating traversal
may select the same branch repeatedly on successively smaller arguments. An
unbounded computation may change arguments on every step without repeating its
complete state. For cycle detection, distinguish the same association from the
same complete computation on the active call path: target, arguments, relevant
captures, joint constraints, and evaluator state. Symbolic comparison additionally
needs scope-aware treatment of variable renaming. Reuse elsewhere in the
computation is not itself a cycle, especially across alternative branches.

A repeated-branch heuristic may stop early if it returns faithful residual work.
It must not infer divergence, failed lookup, emptiness, or inequality. Even a
recognized cycle requires a stated evaluator interpretation; absence of a cycle
never permits unbounded further expansion.

A candidate specialized implementation would:

- Construct a symbolic self/application request by default, rather than eagerly
  follow an unrestricted recursive call.
- Permit expansion only under a checked terminating scheme or a finite work
  allowance. The allowance must also bound growth-producing expansion, not merely
  the number of distinct branches visited. Where mandatory execution delegates
  between induction, self dispatch and the core, account for the complete chain,
  not just each invocation separately.
- On stopping, retain the target, arguments, lexical scope, joint constraints,
  resolved effects, and continuation needed to describe the remaining work. The
  exact symbolic constructor and continuation representation remain undecided.
- Visit bounded work once and return unchanged residuals without automatic retry.
  Cycle detection can stop earlier but is not the termination guarantee. Optional
  evaluators may choose other policies outside mandatory analysis.

Termination alone is not practical feasibility. A relation adding two Word32
values has 2^64 possible input pairs. Exhaustive finite enumeration and a visited
state set can therefore be impractical despite a finite bound. Word32 is an
illustrative future value domain, not an implemented primitive. A structural
bit-addition scheme could justify a bound based on processing 32 bit positions;
that requires checking the scheme rather than inspecting all input pairs.
Compact representation of the complete relation is a separate problem from
bounded evaluation of a particular call. This concern motivates the existing
expansion/space discussion without changing the current eager-construction policy.

If implemented, tests must distinguish repeated branches with progress, exact
active-path cycles, changing-state unbounded computations stopped by an allowance,
and higher-order/captured recursion paths. They must check residual scope,
continuations, effects, and stopping behavior on large finite domains without
materializing those domains. Stopped normalization remains subject to the
[comparison stability contract](normalization-contract.md): unresolved expansion
cannot become evidence of inequality. None of these candidate mechanisms is
implemented by recording this discussion.

## Evaluators as relations and alternative execution semantics

### Assertion policies and diagnostic partial equalities

Bare `assert` compares stored representations without interpreting symbolic
expressions. Different representations fail; comparison does not return
unprovable. This is distinct from partial semantic equality, whose outcomes are
true, false, and unprovable.

Diagnostic equality assertions will offer strict acceptance (true only) and
permissive acceptance (true or unprovable, never false). Accepting an unprovable
result must preserve its status rather than claim equality was established.
Source syntax and the selection of partial equality procedures remain open.
The library currently offers one conservative diagnostic comparison and both
acceptance policies, preserving the original result on acceptance or rejection.
The future blessed normalizer and downstream consumers must obey the accepted
[comparison stability protocol](normalization-contract.md).

Mandatory proof obligations, including `empty` and nonemptiness checks, retain
the provisional default of errors when unproved. These are not changed by bare
representation comparison or optional policies for diagnostic equalities. See
[the current evaluator boundary](evaluation.md).

### Evaluator relations

Symbolic expressions are values, independent of any decision to execute them.
Different evaluators could attach different semantics to the same expression,
including concrete execution, abstract evaluation, and partial evaluation.
Successful symbolic output remains defined even if a chosen evaluator never
terminates on it.

Open question: how much of an evaluator can be defined in Exfol itself? It is not
yet established that a complete evaluator can or cannot be expressed. A candidate
architecture uses Exfol relations for evaluation rules and a small runtime kernel
to interpret a selected relation as an evaluator.

Illustratively, an evaluator relation could associate an expression and an
explicit environment or machine state with an outcome (the schematic `outcome`
below stands for a value computed from those parameters):

```text
{ [?expression, ?environment] => outcome }
```

An outcome might be a completed value, a residual symbolic expression, or a
request for another evaluation step. These are candidate conventions, not an
accepted representation. A relation may also describe multiple possible outcomes;
the runtime's treatment of these alternatives must be specified.

Suggested approach:

- Start with a one-step evaluator relation defined through symbolic matching and
  transformation, preserving the ability to inspect its rules.
- Let the runtime drive repeated steps under an explicitly selected policy, such
  as a step budget. Keep this execution mechanism separate from the expression's
  own one-step definedness.
- Determine the minimal primitives experimentally. Candidates include applying a
  relation supplied as a value, inspecting/constructing symbolic expressions, and
  handling binding and substitution. Some may be expressible in the core rather
  than needing primitives.
- Explore a concrete evaluator, a partial evaluator that leaves residual
  expressions, and an abstract evaluator that computes descriptions of outcomes.
  Specify the meaning and any soundness guarantees of each separately.
- Keep evaluator lookup failure, a returned empty relation, residual computation,
  and divergence of the runtime's repeated-step process distinguishable.

Further questions include how evaluators refer to themselves, how an evaluator is
selected or composed, which evaluation rules can be analyzed statically, and how
effects or external operations cross the runtime boundary. No minimal kernel or
complete self-hosting claim has been settled.

## Relevant database literature

Nested relational databases study NEST/UNNEST, grouping constraints, empty nested
collections, and lossless restructuring. Ordinary database normal forms do not
automatically recover information discarded by flattening.

- Van Gucht and Fischer, [Multilevel Nested Relational Structures](https://www.sciencedirect.com/science/article/pii/0022000088900219)
  (1988): characterizations of normalization-lossless and related nested structures.
- Vincent and Levene, [Restructuring Partitioned Normal Form Relations without Information Loss](https://epubs.siam.org/doi/abs/10.1137/S0097539797326319)
  (2000): conditions for lossless restructuring between nested schemes. Partitioned
  normal form is relevant background, not by itself a solution to empty-entry loss.
- Cheney, Lindley, and Wadler, [Query Shredding: Efficient Relational Evaluation of Queries over Nested Multisets](https://researchportal.hw.ac.uk/en/publications/query-shredding-efficient-relational-evaluation-of-queries-over-n/)
  (2014): representing nested query results using multiple flat query results.
  Its multiset semantics differ from Exfol's proposed set semantics.
- Barr and Wells, [Category Theory for Computing Science](https://www.math.mcgill.ca/triples/Barr-Wells-ctcs.pdf):
  background on products, exponentials, and the conventional currying correspondence.

The proposed Exfol encodings and normalization laws above are design deductions,
not claims that these sources establish an adjunction for Exfol.

## Durable serialization and versioning backlog

Eventually, serialized data must outlive program versions, and Exfol should also
serialize inspectable programs/relations. This is deliberately deferred: the
prototype round-trip contract may assume its extraction scope and existing
nominal bindings. Do not make cross-version tag preservation or a full versioning
system prerequisites for module completion or the operator-inference milestone.

Keep separate definition identity, nominal freshness, external schema identity
and compatibility. Unison-style content addressing could identify canonical
scoped definitions/dependencies, while unique declarations still need nominal
seeds; a changed hash does not prove behavioral incompatibility. Java contributes
explicit persistent schemas and compatibility versions, plus graph sharing, but
ordinary Java serialization does not archive method implementations. Candidate
references: [Unison hashes](https://www.unison-lang.org/docs/language-reference/hashes/),
[unique types](https://www.unison-lang.org/docs/language-reference/unique-types/),
and [Java serialization](https://docs.oracle.com/en/java/javase/25/docs/specs/serialization/serial-arch.html).

Later design must address durable symbol references and readable qualified names,
complete dependency archives, versioned core semantics/encoding, preservation of
captures and joint constraints, and explicit migrations between old/new families.
Loading saved values must restore symbols without replaying `new`; instantiating
saved allocation code intentionally creates fresh symbols. Fresh logical binders
remain distinct from nominal identities. String protocol labels can be stable
serializer/deserializer keys while constructor tags remain fresh. No particular
scheme is selected or implementation scheduled here.

Scope-relative inspection may remain the default even in the next version,
particularly in a REPL or language server. Supporting durable program serialization
does not require deciding now that ordinary inspection performs it. Defer whether
inspection exports a durable artifact or a separate operation provides serialization
until the versioning/serialization design exists.


## Literal values as module interfaces

Deferred until module synthesis/materialization from variables: should visible
base values and symbolic expressions be erasable modules, or remain distinct
values used through blessed ordinary protocol modules? Explore both alternatives.
A module's key can be a distinct owned atom or a canonical structural representation;
per-expression opaque nominal interning is not required. Keep literal recognition
and erasure separate from core correctness if the experiments support that boundary.
See the [proposal and acceptance experiments](proposals/literal-modules.md).

Literal-module support may be selected per family: strings/numbers need not wait
for symbolic-expression support. Require local recognition of canonical intrinsic
keys (the primordial-table model), not mutable interning. Decidable unambiguous
parsing, terminating canonicalization and the promised equality are separate
obligations; see the proposal's per-family recognition section.

## Future explicit exports and local bindings

Consider explicit exports when revisiting module interfaces. The current policy
that all module bindings are exported remains unchanged; this is not an immediate
syntax or implementation commitment. Local nonrecursive `let` bindings can retain
supporting definitions without making them exports. The original prototype has
`let name = initializer in body`; Next currently has internal generated sharing
but no explicit surface `let` form.

Local bindings are compatible with reusable inspection: emit each required local
definition in scope and retain the dependencies of its initializer and body.
Captures from outside that local scope must be reconstructed too, whether by
inlining their values, emitting enclosing supporting bindings, or using references
permitted by the extraction-scope contract. Do not accidentally leave a reference
to a private lexical name that is unavailable when the expression is read.
Preserve sharing and correlated variables rather than independently copying each
occurrence. Existing nominal references may still rely on the extraction scope;
they must not be replaced by replaying `new`.

Future durable serialization may choose to inline local definitions and external
captures, or encode an explicit dependency environment. Neither is selected yet.
Inlining must preserve alternatives, constraints, shared identities and resolved
allocations; textual substitution or rerunning initializers is not automatically
sound. Serialization may therefore need supporting bindings even if eliminating
local names is otherwise desirable. This does not weaken the current
[inspection round-trip contract](inspection-round-trip.md) or settle cross-version
identity/versioning policy.

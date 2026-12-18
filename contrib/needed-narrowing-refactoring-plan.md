# Needed narrowing for Exfol: refactoring plan

Status: **proposal**. Nothing in this document describes current behavior
unless it is explicitly marked as current. The engine currently assumes
strict evaluation and is implemented that way; this plan describes moving
the *semantics* to demand-driven evaluation (needed narrowing) and demoting
eagerness to a *scheduling* policy (eager optimistic evaluation). It is
approved by Barend on Dec 18, 2026 for placement in `contrib/`, and
to be executed in phases, each with its own acceptance evidence and a
rollback point. Revised Dec 18, 2026 to address the review in
`contrib/responses/needed-narrowing-refactoring-plan-review.md`
(reviewed against commit `458d97d`): obligation ownership (§3.2),
observation requests instead of a demand ladder (§3.1), the
speculation contract (§6.3), allocation invocation identity (§3.8),
separately audited implementation slices (§5), and the literature
boundary (§1.3). The review's recommendation is adopted: Phase 0 and
capture-safe beta reduction under current semantics may proceed;
application semantics must not change until the obligation rules and
their worked derivations (§3.2, §4) are approved at gate G1.

Companion documents this plan depends on or revises:

- `contrib/beta-reduction-acceptance-criteria.md` — records, among other
  things, that unused arguments are currently evaluated and can cause a
  refutation. This plan proposes superseding that point; beta reduction
  remains the crucial near-term work and is a prerequisite here (Phase 1).
- `contrib/search-pruning-proposal.md` — benchmark targets referenced in
  §10 (crossings-only farmer first solution under 50 ms, action-level
  under 300 ms cold, ordinary probes in tens of milliseconds).
- `contrib/editor-concurrency-and-transactional-storage.md` — the editor
  is the main consumer of eager optimistic evaluation (§6.3).
- `contrib/responses/needed-narrowing-refactoring-plan-review.md` — the
  review this revision answers. Where this plan and the review
  disagree, the review's counterexamples govern until a derivation in
  §3.2/§4 settles the point.

Repository documents read for current-state claims (local clone, plain
text): `docs/evaluation.md`, `docs/evaluator-architecture.md`,
`docs/normalization-contract.md`, `docs/dependency-scoped-refinement.md`,
`docs/agents/work/next-stopped-lookups.md`, `docs/principles.md`.
Code was not inspected for this plan; every claim about implementation
surfaces in §5 is marked **unverified** until the Phase 0 audit confirms
it against source.

---

## 1. Motivation

### 1.1 What strictness currently buys, and what it costs

Under strict evaluation, applying a relation evaluates its argument
whether or not the body uses it, and — the point recorded in the beta
reduction criteria — an unused argument is evaluated and can cause a
refutation. Semantically, strict evaluation of an unused argument adds
exactly one piece of information to the context: **the argument is
satisfiable**; it has at least one value. Everything else about the
argument — which values, how many — is discarded.

That satisfiability fact is already representable in Exfol without
evaluating anything — but representing it correctly requires care the
first draft of this plan understated. An unused argument's constraints
are not automatically requirements on the surrounding computation:
some conditions merely govern the argument's possible values, and
only independently required conditions may eliminate surrounding
results when refuted. §3.2 therefore gives every obligation explicit
**ownership**: demand determines *when* an obligation is investigated;
ownership determines *what its refutation eliminates*. Merely sharing
a variable or a captured context does not establish dependency — that
was exactly the mistake in a rejected runtime fix, preserved as the
guard-locality counterexample in §3.2. With ownership made explicit,
strictness's remaining cost is clear: it forces the solver to prove
satisfiability *now*, on a schedule dictated by syntax rather than by
demand, even where no observation depends on the answer.

The costs are concrete:

1. **Wasted solver work.** An expensive unused argument — a search, a
   large materialization, a `collect` over a big domain — is evaluated
   in full to extract one bit. The farmer-puzzle session showed the
   evaluator's budget being consumed by work nobody demanded (a whole
   module refusing to solve because one binding was expensive); strict
   argument evaluation is the same failure at expression granularity.
2. **Branch multiplication.** An unused argument with six possible
   values makes a strict evaluator explore six copies of a computation
   that does not depend on which value it is. Multiplicity that is
   semantically irrelevant becomes search the solver must perform and
   then deduplicate. (Cloud set semantics eventually collapses the
   duplicates; the work is spent regardless.)
3. **Syntax-scheduled failure.** Whether a program refutes can depend on
   whether an irrelevant subexpression happens to be evaluated before
   budget exhaustion, rather than on whether the demanded result is
   actually constrained by it. Combined with a finite budget, strictness
   makes *which* refutations are discovered an artifact of traversal
   order — in tension with the principle that refinement discovery order
   is nonsemantic (`docs/principles.md`).
4. **It fights the constraint model.** Exfol already represents
   obligations as first-class constraint sets: a constrained variable is
   a value, stopped work is reified, contexts intersect. Strictness is
   the one place where the engine insists on *discharging* an obligation
   immediately instead of *carrying* it. Everywhere else, carrying is
   the design.

### 1.2 What strictness protects, and how the plan keeps it

Strictness is not pure cost. Three things it currently provides must be
preserved by other means:

- **Early error detection.** A provably refuted unused argument is
  probably a programmer error. Under needed narrowing this becomes a
  diagnostic (editor squiggle, `check` report), not a semantic
  refutation — the same treatment as a provably empty binding. §3.10.
- **Predictable resource behavior.** Strict evaluation has an obvious
  cost model: everything written runs. Needed narrowing's cost model is
  demand-shaped, which is better but less obvious; §6.3's eager
  optimistic scheduler and §10's benchmarks exist to keep it honest.
- **Effect and allocation ordering.** Current behavior allocates fresh
  symbols in source order, once per executed `new` occurrence
  (`docs/evaluation.md`, "Fresh allocation"). Demand-driven evaluation
  changes *when* — and whether — a `new` executes. §3.8 specifies the
  replacement contract; this is one of the riskiest parts of the change.

### 1.3 Why needed narrowing specifically

Needed narrowing (Antoy, Echahed, Hanus) is the functional-logic
evaluation strategy that evaluates only subexpressions whose value is
*needed* to determine the result's outermost structure, instantiating
free variables by narrowing (unification against pattern structure)
rather than residuating on them. It is the strategy Curry's semantics
points at, and Exfol's free variables come from Curry. Two properties
make it the right name for what Exfol wants:

- **Demand is structural.** A subexpression is evaluated when matching,
  precipitation, a constraint, negation, or collection actually needs
  its shape or its alternatives — not because it appears in an argument
  position. §3.1 defines Exfol's demand sources.
- **Narrowing refines instead of blocking.** When demand reaches a free
  variable, the variable is refined by the match (as Exfol matching
  already does for ground patterns against free inputs) rather than the
  computation suspending until someone else binds it. Residuation —
  delay until bound — is what Exfol already does for negation; needed
  narrowing is the complementary discipline for positive demand.

Exfol is not Curry: relations are material values, alternatives are
sets, contexts are first-class, and stopped work is a legitimate final
state. So this plan specifies *Exfol's* demand semantics (§3) rather
than importing needed narrowing wholesale, and uses the term for the
family resemblance: outermost-needed, demand-driven, refine-don't-block.

**Literature boundary.** The needed-narrowing literature (Antoy,
Echahed, and Hanus, *A Needed Narrowing Strategy*) proves completeness
and optimality under specific rewrite-system assumptions — particular
forms of definitional trees, pattern discipline, and sharing. Exfol
does not satisfy those assumptions as stated: relations are material
and higher-order, alternatives are sets, guards and constraints are
first-class, and stopped work is a legitimate outcome. Adopting
demand-driven evaluation therefore inherits **none** of those
guarantees. Any completeness or optimality claim for Exfol's demand
semantics must be proved against Exfol's own semantics, or not made.
The literature is a source of strategy and vocabulary, not of
theorems this plan may cite.

### 1.4 The eager optimistic layer

Removing strictness from the semantics does not mean the editor should
sit idle until the user demands a binding. **Eager optimistic
evaluation** is a scheduling policy layered over the demand-driven
semantics: the evaluator may speculatively evaluate undemanded work —
unused arguments, unprobed bindings, sibling module members — at low
priority in the budget rounds, to surface diagnostics early, warm
caches, and keep the editor's picture of the program current.

The contract that makes optimism sound is monotonicity plus represented
obligations with explicit ownership. A speculative result is never
assumed into a returned value; the returned value carries its
constraint context, which includes the undischarged obligation. If
speculation later refutes the obligation, that refutation is an
ordinary constraint discovery and propagates through the ownership
machinery, eliminating exactly the contributions that obligation
owns support for. Nothing is retracted, because nothing was ever
asserted unconditionally. Speculation preserves **meaning**, not
identical finite-budget reports: it may resolve a suspension into a
proved result or refutation, so speculation-on and speculation-off
runs need not return identical statuses (§6.3). §6.3 specifies the
scheduler; §3.2 specifies the obligation representation that makes
it sound.

---

## 2. Scope and non-goals

In scope:

- Expression-level demand semantics: application, association
  construction and matching, precipitation, constraints (`:`),
  negation, `collect`, tuples/products, clouds, modules and import.
- The obligation representation for undemanded-but-constrained work, and
  its interaction with contexts, sealing, and reconstruction.
- The scheduler: observation-first priority, eager optimistic
  speculation,
  budget interaction (per-binding suspension, iterative deepening).
- Diagnostics for provably refuted undemanded work.
- Migration of the current strict surfaces (§5) in phases (§7), with
  compatibility and rollback at each phase.

Out of scope (explicitly):

- Changing what values mean: clouds, associations, atoms, fresh symbols,
  module sealing/refresh, and set semantics are untouched.
- The general solver's completeness. Needed narrowing changes *when*
  work is demanded, not what the solver can prove. Finite-domain
  materialization gaps, schematic-vs-schematic matching refusals, and
  similar known limitations remain whatever they are; this plan must
  not be used to smuggle in claims about them.
- IO execution semantics. Effects remain request data until a driver
  executes them; §3.9 covers only how demand interacts with symbolic
  effect descriptions.
- Surface syntax. No new syntax is proposed. Obligations reify as
  expressions with ownership recoverable from reconstructed structure
  (§3.2); new syntax would be justified only if ownership cannot be
  encoded faithfully and readably, which is a gate-G1 finding, not a
  preemptive proposal. If a strictness annotation is ever wanted (an
  explicit "evaluate this now" form), that is likewise a separate
  proposal; §11 lists it as an open question.

---

## 3. Semantic specification (proposed)

This section is the contract the refactoring must implement. Each
subsection states the proposed rule and, where it differs from current
behavior, says so.

### 3.1 Demand as observation requests

Evaluation is driven by **demand**: a request, originating from an
observation point, to observe some aspect of an expression's value.
Observation points are: probing a binding in the editor, the CLI exit
binding, an assertion, a `check` run, reconstruction for display or
export, and — recursively — the sub-observations that satisfying an
observation generates.

Demand is **not a linear ladder**. Knowing an expression's outermost
constructor, proving it has a value, proving a cloud's membership
complete, and comparing two values for equality are different
observations; none is simply "more" than the others. Equality can
sometimes finish without fully materializing either operand (two
tables differing in a known row are unequal before their other rows
are evaluated; identical constrained variables are equal before their
domains are). Conversely, display must remain useful when full
materialization is impossible: a probe that can only render a
residual expression with constrained free variables has still
observed something real. The first draft's grade ladder
(`exists → shape → alternatives → full`) is therefore replaced by
explicit **observation requests**, each with its own meaning and its
own dependency relationships to sub-observations:

| Observation | Meaning | Generated by |
| --- | --- | --- |
| `none` | No evaluation. The expression is carried as an obligation (§3.2). | Unused argument/binding with no other observation |
| `exists` | Determine satisfiability: at least one value, or refutation. Does not select a witness into the context. | Constraint right-hand side (`:`), negation operand, required-binding check, `empty` checks |
| `constructor` | Determine outermost structure enough to match a pattern or dispatch on rows. | Matching against a pattern with structure; application of a relation whose rows must be selected |
| `alternatives` | Present the set of values in finite form: enumerate it when finite, otherwise return the finite representation — an expression with constrained free variables. Never suspend merely because the domain is infinite (§3.3). | Precipitation `...e`, `collect`, cloud construction from precipitated elements, complete-product fields |
| `membership-complete` | Prove a cloud/relation has no members beyond those presented — the completeness claim exact matching makes. Distinct from `alternatives`: a finite representation may present alternatives without yet proving completeness against a pattern. | Exact-cloud matching, exact relation-pattern matching |
| `equality` | Decide equality/inequality of two values, materializing only as much of either operand as the decision requires. May finish early in either direction; may remain undecided (constrained/pending) without that being failure. | Equality assertions, deduplication, canonical-form comparison |
| `render` | Produce a faithful finite presentation: source reconstruction, display, serialization. Render observes the *representation*, including pending obligations and constrained variables; it does not require the represented computation to finish. | Reconstruction, probe display, export sealing, diagnostics |
| `full` | Materialize the value completely, including nested structure. The strongest observation, and rarely the one actually needed; nothing should request it by default. | Boundaries that genuinely require concrete values (e.g. a driver interpreting an effect request, strict value-only queries under strict mode) |

Rules:

- **Observations generate sub-observations, per construction.** The
  Phase 1 deliverable is a propagation table mapping each
  construction × observation request → sub-observations, with the
  dependency relationships between them stated explicitly (which
  sub-observations are jointly required, which are alternatives,
  which are independent). Example: `constructor` on an application
  observes `constructor` of the callable and only as much of the
  argument as row selection requires; `alternatives` on a tuple
  observes `alternatives` of each field whose variation affects the
  tuple set; `equality` on two associations may observe keys first
  and values only where keys coincide.
- **No observation implies another unless the table says so.**
  `render` does not imply `full`; `equality` does not imply
  `alternatives` of either operand; `exists` does not imply
  `constructor`. Code must request the observation it actually needs;
  "evaluate it fully, then look" is strictness returning through the
  back door.
- **Observed state is retained and resumed.** Once a subexpression
  has satisfied an observation, later observations resume from the
  retained state (constraint set, partial materialization,
  suspension), never restart. This is the expression-level analogue
  of no-state-survives-return: intermediate state is reified in the
  obligation, not held in the evaluator.
- Undemanded work is not failed work, not empty work, and not stopped
  work in the refusal sense. It is an **obligation** (§3.2). The three
  states — proved absence, unresolved-but-demanded (suspension), and
  undemanded obligation — must remain distinguishable in outcomes,
  probe JSON, and diagnostics, extending the existing distinction
  between proved absence, stopped work, and successful `{}`.

### 3.2 Obligations and ownership

When an expression is constructed but not observed (or observed only
weakly), it is carried as an **obligation**: a reified record
containing

- the expression (or its residual form) and its lexical scope/captures;
- the joint constraint context it participates in, including aliases —
  obligations participate in joint contexts exactly as observed work
  does; an obligation is not a copy that can drift;
- **ownership and alternative support** (below): which contributions
  this obligation supports, under which alternatives, and through
  which substitutions, closures, clouds, and reconstructions that
  support flows;
- the observations satisfied so far, and its state: `pending`,
  `satisfied` (existence proved), `refuted` (proved no values), or
  `suspended` (observed, budget exhausted or unsupported — the
  existing stopped-work state);
- provenance for diagnostics (source occurrence), kept outside the
  semantic data, per existing policy.

#### Demand is not ownership

Two questions must never be conflated:

- **Demand** (§3.1) determines *when* an obligation is investigated:
  which observation, if any, is requested of it, and when.
- **Ownership** determines *what its refutation eliminates*: which
  contributions exist only because this obligation's condition holds.

The first draft of this plan said an unused argument's constraints
"intersect the context" and refutation "eliminates the dependent
contribution," without defining dependency. That is too broad, and
implementing it literally — promoting argument-local guards into
shared requirements — would reproduce a known regression. Merely
sharing a variable or a captured context is **not** dependency. The
distinction that must be represented explicitly:

- A **value-governing condition** restricts which values an
  expression may take. It travels with the expression's alternatives:
  if the condition fails for an alternative, that alternative is
  absent, but nothing outside the expression's own contribution is
  eliminated. Guards attached to an argument, a closure's captured
  constraints, and a row's condition are typically value-governing
  for the values they guard.
- An **independently required condition** is one the surrounding
  computation itself demands: a constraint right-hand side (`e : c`
  requires `c` to have a value), a required binding, a whole-module
  constraint, an assertion being checked. Refutation of a required
  condition eliminates the contributions that required it.

An obligation therefore records, for each contribution it touches,
whether it **supports** that contribution (the contribution exists
only under this obligation's condition, in the alternatives where
the condition holds) or is merely **carried by** it (present in its
context, governing its possible values, eliminating nothing beyond
its own alternatives). Support must be tracked through every
transformation that moves expressions around:

- **Substitution** (beta reduction): substituting an argument
  expression for a parameter transfers the argument's obligations
  with their ownership intact. If the parameter is unused, the
  argument's value-governing conditions support nothing in the body;
  they remain obligations carried by the result's context, refuting
  nothing observable. If the parameter is used under a constraint
  that requires it, that use creates required support.
- **Closures**: a closure captures obligations with their ownership.
  Applying the closure does not promote captured value-governing
  conditions into requirements of the application. The
  guard-locality counterexample below is exactly this case.
- **Clouds and rows**: an obligation attached to one row supports
  that row's contribution only; sibling rows are independent unless
  a joint condition genuinely spans them.
- **Reconstruction**: rendering and re-reading an expression must
  preserve ownership distinctions. A reconstructed guard must come
  back as the same kind of condition it was — value-governing stays
  value-governing — or round-tripping changes meaning.
- **Import/refresh**: copying a context copies obligations with
  ownership; one importer's refutation eliminates only that
  importer's supported contributions.

Alternative support is part of ownership: an obligation may support
a contribution in some alternatives and not others, and joint
alternatives keep joint support ("depends on x ∧ y" vs. "supported
by x ∨ y" must be representable distinctly, generalizing the
existing declaration-requirement records). Refutation eliminates
exactly the contributions — in exactly the alternatives — for which
the refuted condition was required support. Everything else
survives, including contributions that merely share variables or
context with the refuted obligation.

#### The guard-locality counterexample (acceptance boundary)

```exfol
((?v => ?ignored => v) (99 : not (f 5))) 0
```

The first application binds `v` to a conditional value: `99`, provided
`not (f 5)` — i.e. provided `f 5` has no value. The intermediate
closure `?ignored => v` carries that guard in its capture. The
second application supplies `0` for `ignored` and returns `v`.

Both sides of the boundary must hold:

1. **Defining/constructing the expression preserves the independent
   possibility `f = (5 => 7)`.** The guard `not (f 5)` governs the
   possible values of `v`; it is not an independently required
   condition on the surrounding computation. Its mere presence on
   the callee of the second application must not eliminate the
   alternative in which `f 5 = 7` — in that alternative, this
   expression simply has no output, while `f` itself remains a
   perfectly good relation elsewhere.
2. **Demanding the conditional result under the possibility
   `f = (5 => 7)` has no outputs.** When the result is observed
   *in* that alternative, the guard fails, `v` has no value there,
   and the result contribution is absent. Ownership does not make
   the guard disappear; it scopes what the guard's failure
   eliminates.

An implementation that promotes the guard to a shared requirement
fails side 1 (this was the rejected runtime fix). An implementation
that drops the guard with the unused argument fails side 2. Both
sides are acceptance probes (§9), and the worked derivations below
must cover this expression before application semantics change
(gate G1).

#### Semantic rules for obligations

- **Carried, not discharged; intersected only where required.**
  Constructing an expression whose value is unused creates an
  obligation with ownership as above. Shared variables are still
  genuinely shared: if the unused argument's constraints refine a
  variable that observed work also uses, that refinement is part of
  the joint context — but refinement of a shared variable is not the
  same as the argument's *existence* becoming required. The
  `collect` rule (non-fresh variables mean contexts intersect) is
  about variable sharing, and does not by itself promote
  value-governing conditions into requirements. (Current behavior:
  the argument is evaluated; if it refutes, the whole application
  refutes. Proposed: refutation eliminates exactly the contributions
  the obligation was required support for; an unused argument
  ordinarily supports nothing, so `(?unused => 5) (...{})` is `5`
  with a refuted obligation reported as a diagnostic.)
- **Non-strict application vs. deferred strictness.** Non-strict
  application means an unused argument can fail without affecting
  the result. Deferred strictness would mean the result is secretly
  conditional on the argument's satisfiability, discovered later.
  This plan proposes the former, with ownership as the precise
  boundary: the result is conditional on an unused argument **only
  where a required-support edge exists**, and such an edge is
  created only by a construction whose semantics requires the
  argument (constraint, required binding, whole-module constraint,
  demanded observation of the argument itself) — never by argument
  position, variable sharing, capture, or reconstruction alone.
- **Refutation is ownership-scoped.** A refuted obligation eliminates
  exactly its required-support contributions, per alternative,
  whenever discovered — during original evaluation, later refinement
  by an importer, or speculative evaluation. Independent rows,
  bindings, and alternatives survive, per
  `docs/dependency-scoped-refinement.md`. An obligation that supports
  nothing observable refutes nothing observable; it becomes a
  diagnostic (§3.10).
- **Obligations are values' companions, not hidden state.** Anywhere a
  value crosses a boundary (return, export, reconstruction, probe
  result), its pending obligations cross with it in reified form,
  ownership included, or the crossing requests the observation the
  boundary requires (§3.7). No obligation may exist only inside the
  evaluator after return. This is no-state-survives-return applied to
  undemanded work.
- **Reification is as expressions; new syntax is a last resort**
  (Barend, Dec 18, 2026). Obligations must be reified to cross a
  boundary, but reification has three levels: the evaluator's
  obligation record (internal), the serialization/probe format
  (structured data, as stopped work already crosses), and source
  reconstruction (rendering as Exfol source that re-reads with the
  same meaning). Only the third could force new syntax. Most of an
  obligation is already expressible: the undemanded expression is an
  expression, its constraints are constraint expressions, a
  value-governing guard renders attached to the value it governs, and
  `collect`/symbolic expressions already represent deferred work
  in-language. The hard part is ownership and support edges — what a
  refutation eliminates — which a bare expression does not state.
  The plan therefore requires, as a design invariant, that
  **ownership be recoverable from reconstructed structure**: support
  edges correspond to syntactic containment (guard on the value it
  governs, required condition inside the constraint that requires
  it), so reconstruction preserves ownership by construction and no
  new syntax is needed. Encoding support with existing values (fresh
  symbols as obligation identities, associations to dependents) is
  the fallback. New syntax — an annotation or obligation form — is
  justified only if neither encoding is faithful and readable, and
  would signal that obligations are a semantic category the language
  cannot already talk about. If Phase 1 finds a support pattern that
  cannot be structured for reconstruction, that is a finding to bring
  back to gate G1, not a syntax proposal to make preemptively. The
  round-trip probes (§9) test this invariant.
- **Satisfaction is not selection.** Proving an obligation satisfiable
  (by observation or speculation) does not choose a witness into the
  context. The solution space remains the constraint set, per the
  existing rule that a satisfiability witness is proof machinery, never
  a returned value.

### 3.3 Multiplicity

- Undemanded multiplicity is free: an unused argument with many values
  contributes its constraints once, not once per value. Branch
  multiplication (§1.1) is eliminated by construction.
- Demanded multiplicity is unchanged: precipitation, `collect`, and
  matching enumerate alternatives as sets with deduplication, exactly
  as now, when the alternative set is finite.
- **Infinitude is never a reason to suspend** (Barend, Dec 18, 2026).
  A core principle of Exfol is finite representations of infinite
  domains: an infinite domain is represented by an expression with
  constrained free variables, and that representation is a finished
  result, not unfinished work. An `alternatives` observation on a
  subexpression whose alternative set is infinite or unprovably finite
  is satisfied by returning that finite representation; it must not
  suspend merely because enumeration would not terminate. Suspension
  remains legitimate for other reasons — budget exhaustion,
  unsupported matching, recursion the core evaluator cannot discharge —
  but infinitude itself is not one of them. Demand may require
  refinement, canonicalization, or proof of emptiness/nonemptiness of
  the representation, and failing those for budget or capability
  reasons may suspend; demand may never be interpreted as "enumerate
  the domain."
- **Infinite is not infinitary** (Barend, Dec 18, 2026). An infinite
  domain has infinitely many values and a finite description — all
  clouds, all strings, all naturals — and the constrained expression
  is its representation. An infinitary domain carries infinite
  information itself: no finite expression with constrained free
  variables presents it (an arbitrary subset of the naturals with no
  defining constraint, an arbitrary real, a choice over infinitely
  many independent alternatives). Suspension can be justified for an
  infinitary domain, because there is no finite representation to
  return — not as a failure to enumerate, but as a truthful report
  that the value cannot be finitely presented. Infinitary domains are
  probably not expressible without recursion, and perhaps not at all:
  source expressions are finite, and refinement only intersects
  constraints, never injecting infinite information, so a domain
  reachable from finite source by finite refinement always has a
  finite representation. A source of infinite information — recursion
  accumulating infinitely many independent choices into one value, or
  IO importing an unbounded structure — would be required, and even
  then the result is usually a finite generator (codata), not
  infinitary data. The semantics names this corner; the implementation
  may never meet it.
- Joint multiplicity is preserved: when two demanded subexpressions
  share variables, alternatives are joint alternatives of the shared
  context, never independent products. Needed narrowing must not
  introduce the crossed-witness bug that dependency-scoped refinement
  already guards against. Demand propagation that evaluates fields
  "independently" for efficiency is only permitted where independence
  is proved from the dependency graph (§6.1), not assumed from syntax.
- Duplicate alternatives arising from different demand paths collapse
  by the existing set semantics; the scheduler may evaluate a shared
  subexpression once and reuse (§6.3), which is an optimization, not a
  semantic choice.

### 3.4 Failure and refutation

- **Failure** (no values in this branch) remains branch elimination:
  precipitating `{}`, a match with no rows, a refuted constraint —
  the contribution disappears; siblings survive.
- **Refutation of an obligation** is failure discovered late. It
  eliminates dependent contributions whenever discovered — during the
  original evaluation, during later refinement by an importer, or
  during speculative evaluation. Because results carry their contexts,
  late refutation is ordinary refinement, not retraction.
- **Budget exhaustion is neither.** Exhausting budget on demanded work
  suspends that work (per-binding, never whole-module or whole-cloud,
  per the settled budget rule). Exhausting budget on speculative work
  simply stops speculating; the obligation remains `pending`. Neither
  is evidence of absence, and neither may be reported as refutation.
- **Unsupported work** (matching the evaluator cannot do, unimplemented
  fragments) remains stopped work with its existing diagnostic codes
  when demanded, and a pending obligation with a note when undemanded.
  Needed narrowing will *reduce* how often unsupported subexpressions
  are encountered — an unsupported unused argument no longer blocks a
  result — and that reduction must be reported honestly as reduced
  demand, not as new solver capability.

### 3.5 Negation and constraints

- The constraint form `e : c` observes `exists` of `c` — that is its
  meaning: `e` fails whenever `c` does. This is also the canonical
  creator of required support (§3.2): `c`'s existence is
  independently required by the surrounding computation, unlike a
  guard merely governing an argument's values. Needed narrowing does
  not weaken this; it makes the observation explicit and minimal.
  `c` is not evaluated beyond existence unless something else
  observes more.
- `not e` observes `exists` of `e` and complements the outcome, with
  the existing delay semantics: if existence is undecidable yet, the
  result is a constrained variable / pending obligation, refined or
  refuted by later information. Constructive-negation-by-deferral is
  unchanged; needed narrowing only ensures `e` is not evaluated past
  the existence question.
- Double negation, guarded inclusion, and `where` clauses follow the
  same rule: each generates exactly the observation its semantics
  requires,
  recorded in the Phase 1 propagation table. The known trap —
  existential-vs-universal quantification through precipitation under
  `not` (the `subCloudOf` lesson) — is a semantics trap, not a demand
  trap, and is unaffected; acceptance probes (§9) include it to prove
  demand changes did not alter it.

### 3.6 Precipitation and collect

- Precipitation `...e` is an `alternatives` observation on `e`: each value
  of `e` becomes a possibility in the enclosing construction, and
  `...{}` fails the enclosing branch. Unchanged.
- Cloud construction `{ e1; e2; ... }` where elements are not
  precipitated demands nothing of its elements: a cloud can contain
  obligations as elements' companions, each with its own ownership.
  Observing the cloud requests of elements only what that observation
  needs — `render` renders obligations as residual expressions,
  precipitation observes `alternatives`, and exact-cloud matching
  observes `membership-complete` (exactness is a completeness claim),
  which still does not by itself require `full` materialization of
  every element value.
- `collect e from { ctx }` observes `alternatives` of `e` under `ctx`,
  and may stop and remain symbolic, as settled. Under needed
  narrowing, an undemanded `collect` is an obligation like anything
  else; a demanded `collect` whose context is still being refined by
  outer constraints collects relative to the intersected context, as
  already settled. Collecting an unsatisfiable context yields `{}`
  successfully — demand does not turn that into failure. A `collect`
  over an infinite domain (e.g. `collect ?x from { ...x }`, all
  clouds) returns its finite symbolic representation — the expression
  with constrained free variables — and does not suspend for
  infinitude (§3.3); it may still stop for budget or capability
  reasons unrelated to the domain's size.
- The completeness asymmetry is preserved: `{ expr }` reifies deferred
  constraints and does not enumerate; `collect` enumerates relative to
  its context. Needed narrowing must not blur this: the `alternatives` observation is
  generated by precipitation and collect, never by mere containment.

### 3.7 Matching, modules, and import

- **Matching** generates demand on the matched value to the depth the
  pattern inspects. A ground pattern against a free variable refines
  the variable (narrowing proper). A pattern against an undemanded
  expression observes `constructor`, then recursively as subpatterns
  require. Exact patterns additionally observe
  `membership-complete`; they do not automatically observe `full`.
  Schematic-pattern-vs-schematic-input remains whatever it currently
  is (failure or refusal); needed narrowing does not promise to fix
  it, and `converse converse` application remains an acceptance test
  for matching, not for demand.
- **Association construction** demands nothing of its sides beyond
  constraint intersection: `{ k => v }` where `v` is expensive is a
  value immediately, with `v`'s obligation attached. Applying the
  association and matching `k` observes `k`'s constructor; the result
  carries `v` under whatever observation the caller places on the
  result. This is the
  single largest behavioral change for relation construction, which is
  currently eager ("evaluate `then` and `else` eagerly at compile
  time", `docs/evaluation.md`, AGENTS.md). Composition (`then`,
  `else`, `converse`) of material relations is construction, hence
  undemanded until applied or inspected — but see the risk note in
  §11: eager composition currently *canonicalizes*, and canonical
  forms are load-bearing for equality and matching. The plan therefore
  separates *construction* (lazy) from *canonicalization* (demanded by
  equality/matching/display), and Phase 3 must prove canonicalization
  on demand yields identical canonical forms.
- **Modules**: a module value's bindings are obligations until demanded
  through lookup, export, or inspection. Whole-module constraint and
  per-binding refutation follow the settled rule: only a constraint on
  the whole module refutes the module; a refuted binding eliminates
  that binding's contributions, not its siblings'. (Current behavior
  refutes the whole module when one binding refutes; that is already
  recorded as a bug independent of this plan, and needed narrowing
  makes the fix structural rather than special-cased.)
- **Sealing/export** observes `render` on exported bindings — a
  faithful finite presentation, obligations included — *or* exports
  their obligations in reified, reconstructible form — the existing
  rule that sealed exports carry the symbolic context needed to
  reconstruct their meaning, including stopped work. Pending
  obligations are stopped work's sibling and must satisfy the same
  round-trip contract (§9). A literal cloud/module written in source
  never suspends as a whole; likewise it never becomes an obligation
  as a whole — its *elements/bindings* carry obligations individually.
- **Import** refreshes the whole context together, obligations
  included, preserving sharing and correlations; importers' later
  demand drives evaluation in the importer's refreshed context, and
  one importer's demand or refutation never affects another's.
  Identity-preserving import shares symbol identity and copies
  constraint/obligation state; `import new` additionally freshens
  symbols. Neither import evaluates anything by itself.

### 3.8 Fresh symbols and invocation identity

This is the sharpest semantic edge. Currently (per
`docs/evaluation.md`): declarations, tuple elements, and relation rows
evaluate in source order; each executed `new` allocates once, shared
across alternative contexts; reconstruction never replays allocation.

**Allocation identity is invocation identity, not source identity.**
The rule "the same occurrence demanded twice yields the same symbol"
is false as stated and must be qualified:

- Reusing **one established computation** — the same obligation,
  demanded or rendered repeatedly, shared through substitution,
  capture, or reconstruction — preserves its symbol. Identity belongs
  to the established computation.
- Two **actual calls** are two invocations and must remain fresh
  relative to each other, even though they execute the same source
  occurrence:

  ```exfol
  make = ?ignored => new;
  ```

  `make 1` and `make 2` allocate distinct symbols. Existing tests in
  `test/NextNominalIO.hs` already enforce this distinction; needed
  narrowing must preserve it, and Phase 0 must characterize it before
  any allocation change.

Source identity alone is therefore insufficient as an allocation
key. The key is (source occurrence × invocation): each entry into a
body — each application that constructs the body's obligations —
mints a fresh invocation scope, and allocations within one invocation
are shared across its alternatives and repeated observations, while
allocations across invocations are distinct. This also defines the
two cases the first draft left vague:

- **Delayed bodies**: a body not yet entered has allocated nothing.
  "Construction" of a closure is not construction of its body's
  contents; allocation points inside a body are reached per
  invocation, when that invocation constructs them — whether or not
  the resulting value is then observed.
- **Speculative work**: speculation may investigate an established
  obligation, but must not create invocations the semantics has not
  created, and must not allocate at points construction within an
  invocation had not reached. Speculating about a possible future
  call to `make` allocates nothing; if the call later actually
  happens, it allocates then, fresh relative to every other call.

Under needed narrowing, an undemanded `new` within an established
invocation has been constructed but not observed. Options:

- **(a) Allocate on construction within the invocation, observed or
  not.** Symbol identity is established when the invocation
  constructs the expression; only further evaluation is
  observation-driven. Cost: unobserved branches allocate symbols
  nobody uses — harmless for identity, but allocation is an effect
  with a supply (test fixtures exhaust).
- **(b) Allocate on first observation.** The obligation carries a
  pending allocation keyed by invocation; first observation mints
  the symbol and records it in the obligation so all dependents of
  that invocation share it. Cost: allocation order becomes
  observation order, which is scheduler-dependent; deterministic-test
  fixtures (`Fresh.fromList`) and order-sensitive diagnostics change
  meaning.
- **(c) Symbolic pending identity.** The obligation carries a
  placeholder identity, distinct per (occurrence × invocation),
  refined to a minted symbol only at boundaries requiring concrete
  identity (export, IO, display of the UUID). Equality of
  placeholders is by invocation-scoped obligation identity.

Recommendation: **(a) within established invocations, (c) only if
(a) proves too eager in practice.** Rationale: identity is cheap,
invocation scoping preserves the `make` distinction exactly, and (a)
preserves the current allocation contract for every computation the
semantics actually establishes — the only change is that bodies never
entered, and branches never constructed within an invocation, don't
allocate, which is already true. Phase 2 includes probes pinning
this down (§9), including the two-calls-to-`make` case. This
decision is a gate (G2, §8): if Barend prefers (b) or (c), Phases 2–3
change shape — but invocation identity itself is not optional under
any option.

### 3.9 Symbolic expressions and IO

- Quotation `'(...)` constructs symbolic data; demand on a quotation is
  demand on data, not on the quoted computation. Splices `$(...)` and
  `~(...)` observe their contents as the splice requires (value vs.
  subtree). Needed narrowing does not evaluate quoted work.
- Symbolic effect descriptions (IO requests as values) are constructed
  undemanded like any value. A driver executing effects demands the
  request structure it interprets; undemanded effect descriptions are
  never executed, and speculation never executes effects. The existing
  rule — evaluation does not realize external effects; traversal order
  is not an IO contract — is strengthened: demand order is not an IO
  contract either, and the driver, not the evaluator, owns sequencing.
- Delegated solvers (algebra, recursion, the future LLM solver) receive
  obligations/suspensions as their input contract, unchanged in shape:
  a pending obligation handed to a specialist is the same reified
  record, with its context. Specialists return refinements, never
  retractions, per represent-and-delegate.

### 3.10 Diagnostics

- A **provably refuted obligation** that nothing observed depends on is
  a diagnostic: editor squiggle on the source occurrence, listed by
  `check`, with why-not provenance where available. It is not a
  program failure. (Current behavior: unused invalid definitions fail
  the program, and assertions run inside unused modules —
  `docs/evaluation.md`. Proposed: both become diagnostics by default,
  with a strict-check mode preserving today's behavior for those who
  want it; see §7 Phase 4 and gate G3.)
- A **provably empty binding** keeps its existing diagnostic treatment;
  obligations generalize it.
- Diagnostics must distinguish: refuted obligation (proved), suspended
  demanded work (budget/unsupported), pending obligation (not yet
  evaluated — no claim), and satisfied obligation. The editor must
  never render "pending" as "fine" or "suspended" as "failed."
- Diagnostic provenance stays outside semantic data, as now.

---

## 4. Worked examples (proposed behavior)

Notation follows current Exfol surface syntax; `?x` introduces a free
variable once, bare `x` thereafter.

1. **Unused expensive argument.**
   `(?x => 5) (solution)` where `solution` is the farmer search.
   Current: the search runs; budget exhaustion or refutation poisons
   the result. Proposed: result is `5`; `solution` is a pending
   obligation supporting nothing in the result (the parameter is
   unused, so no required-support edge exists). Probing the result
   returns `5` immediately. Speculation may run the search in the
   background; even if it refutes, nothing observable changes —
   the obligation becomes a diagnostic. This is non-strict
   application, not deferred strictness (§3.2).

2. **Unused argument constraining a shared variable.**
   `let { ?y; } in ((?x => y) (g y))` where `g` constrains its
   argument. Proposed: `y` is genuinely shared, so `g y`'s refinement
   of `y` is part of the joint context and the result is `y` so
   constrained — a constrained variable, a value, not a suspension.
   But sharing `y` does not make `g y`'s *existence* required support
   for the result: if `g y` turns out to have no values for reasons
   independent of `y`'s refinement, the result contribution is
   eliminated only in the alternatives where `y`'s value depended on
   `g y` having one. Where the derivation needs the result to stand
   or fall with `g y`, the program must say so with a required
   condition — e.g. `y : g y` — which creates the support edge
   explicitly. This is the precise dependency rule the review asked
   for: variable sharing refines; only required conditions
   eliminate.

3. **Branch multiplication removed.**
   `(?x => "done") ...{1; 2; 3; 4; 5; 6}`-shaped constructions where
   the argument's alternatives are irrelevant: one result, one
   obligation, no sixfold exploration. If the argument is later
   demanded, its alternatives enumerate then, jointly with whatever
   context has accumulated.

4. **Relation construction without evaluation.**
   `table = { "a" => expensive1; "b" => expensive2 }`, then
   `table "a"`. Proposed: constructing `table` evaluates neither
   branch; the lookup observes the `"a"` row's value as the caller
   requests; `expensive2` remains an obligation supporting only the
   `"b"` row. Matching `table` against an exact cloud pattern
   observes `membership-complete`; asserting equality with another
   table observes `equality`, which may decide on the `"a"` rows
   alone if they differ, and materializes further only as the
   decision requires.

5. **Module with one bad binding.**
   A module exporting `good = 7` and `bad = <refuted>`. Proposed:
   importing and using `good` works; `bad` is absent/refuted as a
   binding; the module is not refuted. `check` reports `bad` as a
   diagnostic. This matches dependency-scoped refinement and fixes
   the known whole-module-refutation bug as a consequence.

6. **Negation stays minimal.**
   `result = "yes" : not (expensiveSearch)`. Proposed: existence of
   `expensiveSearch` is demanded (that is what `not` means), but its
   alternatives are never enumerated. If existence is undecidable
   within budget, `result` is a constrained/pending value, not a
   failure and not a success.

7. **Guard locality (the review's counterexample).**
   `((?v => ?ignored => v) (99 : not (f 5))) 0`. Derivation:
   (i) First application: `v` is bound to the conditional value
   `99 : not (f 5)`. The guard `not (f 5)` is value-governing for
   `v`: in alternatives where `f 5` has a value, `v` has none; in
   alternatives where it doesn't, `v = 99`. No required-support edge
   from the guard to the surrounding computation is created, because
   nothing required `v` to exist — it was supplied as an argument.
   (ii) The closure `?ignored => v` captures `v` with its guard and
   ownership intact; capture does not promote the guard.
   (iii) Second application: `ignored` is unused; the result is `v`,
   carried with its guard. Defining this expression therefore
   preserves the independent possibility `f = (5 => 7)`: that
   alternative is not eliminated from `f`'s domain, and other uses
   of `f` are unaffected. (iv) Observing the result *under* the
   possibility `f = (5 => 7)`: the guard `not (f 5)` fails there,
   `v` has no value in that alternative, and the result has no
   outputs under that possibility. Both sides hold simultaneously
   because ownership scopes elimination to the contribution the
   guard governs, in the alternatives where it fails.

8. **Reconstruction preserves ownership.**
   Render example 7's result (or a module exporting it) to source
   and re-read it. The rendered form must carry the guard as a
   value-governing condition on `v`, not as a requirement on the
   module: re-reading must again preserve `f = (5 => 7)` as an
   independent possibility, and observing the re-read result under
   that possibility must again yield no outputs. Likewise
   `(?unused => 5) (...{})` rendered and re-read is still `5` with
   a refuted diagnostic obligation, not a failing program. A
   reconstruction that flattens all guards into context requirements
   fails this example even if it round-trips syntactically.

---

## 5. Current strict assumptions to audit

The Phase 0 audit (§7) must confirm or refute each item against source.
Items are derived from the documents listed in the header; **all are
unverified against code** except where a document states the behavior
as implemented, in which case the document is the evidence and code
confirmation is still required before refactoring that surface.

**Audit slices are separate.** "Strictness" in the current engine is
not one assumption, and the audit must not treat it as one. Each item
below is to be classified, and confirmed or refuted, along two axes:

- **Implementation**: original prototype vs. Next evaluator. Some
  assumptions below concern the prototype rather than Next; a surface
  strict in one may already be demand-shaped in the other. The audit
  table records each item per implementation, and no phase may
  assume a fix in one implementation transfers to the other.
- **Kind of strictness**: (i) *argument strictness* — evaluating
  arguments/bindings nobody observed; (ii) *eager normalization* —
  canonicalizing/materializing construction eagerly; (iii) *strict
  value-only API restrictions* — entry points that reject constrained
  or stopped results instead of carrying context; (iv) *existence
  obligations in residuals* — stopped-work representations that
  require ignored arguments to establish existence. These are
  distinct issues with distinct fixes and distinct phases; conflating
  them is how a change aimed at one breaks another (the
  guard-ownership regression was an ownership error, not a demand
  error).

### 5.1 Documented strict surfaces

1. **Eager evaluation functions are the public API.** [kind: iii; audit per implementation]
   `evaluateProgram` / `evaluateProgramWith` are "pure eager
   evaluation"; `Exfol.Evaluator` "runs the selected eager operation"
   (`docs/evaluation.md`, `docs/evaluator-architecture.md`).
   Audit: every public entry point's demand contract; which callers
   (CLI, editor, playground, tests) rely on eagerness.
2. **Every declaration is checked and evaluated before the exit
   binding prints; unused invalid definitions fail the program**
   (`docs/evaluation.md`). This is module-level strictness and the
   direct cause of whole-module budget poisoning. [kind: i] Audit: binding
   orchestration (`Bindings` module per the architecture map),
   required-binding existence checks, final validation checkpoints.
3. **Assertions run even inside unused modules; assertion operands
   evaluate once, left before right; an operand with no results is an
   error** (`docs/evaluation.md`). [kind: i] Audit: assertion scheduling,
   `assert empty`'s "strict evaluation produces no outputs" contract.
4. **Eager composition** [kind: ii]: `then`, `else`, `converse`, `if`, `unless`
   construct guarded associations eagerly; "evaluate `then` and
   `else` eagerly at compile time in this first pass" (AGENTS.md).
   Audit: `Table`, `Guard`, `Operation` modules; where canonical
   forms are produced and who assumes they already exist.
5. **Source-order evaluation and allocation**: declarations, tuple
   elements, and relation rows evaluate in source order; each executed
   `new` allocates once per structural occurrence, shared across
   alternatives (`docs/evaluation.md`). [allocation; §3.8] Audit:
   `Runtime` effect cache, invocation identity in
   `test/NextNominalIO.hs` (two calls to `make = ?ignored => new`
   must stay fresh relative to each other),
   `Expression` traversal order, allocation-on-construction vs.
   allocation-on-evaluation assumptions (§3.8).
6. **Strict value-only queries reject constrained and stopped
   results** rather than discard context (`docs/evaluation.md`).
   Audit: `lookupName`, `evaluateExpression` wrappers, CLI exit
   printing — each needs an observation-request contract (§3.1)
   instead of a strict/permissive binary. [kind: iii]
7. **Ignored arguments must establish existence** [kind: iv; Next] in stopped-lookup
   continuations: "An ignored argument must still establish argument
   existence"; function- and argument-position pending computations
   retain "existence obligations" (`docs/agents/work/next-stopped-lookups.md`).
   This is strictness explicitly encoded in the Next evaluator's
   residual representation. Audit: continuation representation,
   reconstruction of existence obligations, probe status reporting.
8. **Required-binding existence**: declaration requirements with
   direct logical dependencies and joint alternatives; demanding a
   value follows requirements per alternative
   (`docs/dependency-scoped-refinement.md`). This machinery is
   demand-shaped already and is the foundation to build on — audit
   where it still forces existence earlier than demand requires
   (e.g., final validation of saved operands, checkpoint
   specialization).
9. **Finite products of alternatives**: tuple construction and calls
   distribute over alternatives eagerly, "preserving complete tuple
   outputs" (`docs/evaluation.md`); termination argument rests on
   finite syntax/table traversal and finite alternative products
   (`docs/evaluator-architecture.md`). [kind: ii] Audit: every place
   a product
   is formed, and whether demand can defer it without breaking the
   termination argument (§6.4).
10. **Guarded construction and nonemptiness witnesses**: required
    guarded definitions need a nonemptiness proof; finite witness
    search can stop unknown (`docs/evaluation.md`, `Guard` module).
    Audit: which nonemptiness checks are semantic (demanded by `empty`
    / required bindings) vs. incidental strictness.

### 5.2 Likely additional surfaces (unverified, to be confirmed in Phase 0)

- **Next evaluator core** (`Exfol.Next.Evaluation` and the Work /
  Environment / Value cluster named in `docs/evaluator-architecture.md`
  "Next evaluator boundaries"): the mutually recursive representation
  likely encodes evaluated-vs-stopped as a binary, with no
  undemanded-obligation state. Adding a third state touches every
  consumer of that type.
- **Budget accounting**: a shared reduction budget whose exhaustion
  currently refuses whole modules; per-binding suspension is settled
  policy but, per the farmer session, not yet the implementation.
  Audit how budget is charged (per reduction step? per binding?) and
  where exhaustion currently propagates.
- **Probe protocol**: versioned JSON statuses (success / stopped /
  refuted / unsupported) have no "pending obligation" status; editor
  rendering of obligations is new UI surface.
- **Reconstruction**: `renderSourceOutcome` emits stopped work as
  ordinary computation source; pending obligations need the same
  treatment with round-trip guarantees, including obligations nested
  inside clouds, rows, and captures.
- **Captures/closures**: captured environments are specialized before
  reconstruction (`docs/dependency-scoped-refinement.md`); obligations
  inside captures must specialize identically.
- **Module artifacts/sealing**: sealed export tuples restore with
  effects disabled, then allocate owned-tag replacements
  (`docs/evaluator-architecture.md`, `Modules`). Obligations in
  sealed exports must restore without evaluation and without replay.
- **Browser/playground build**: same Haskell modules compiled to
  WebAssembly; heap limits there (96 MB engine cap observed earlier)
  make demand-driven evaluation a memory win but require the
  scheduler to be cooperative with host cancellation.
- **Tests**: fixtures that assert strict failures (unused invalid
  definitions, assertion-in-unused-module, whole-module refusal)
  encode current behavior and will need deliberate, reviewed updates —
  not blanket regeneration. `higher-order-tests` deliberate failures
  must remain deliberate failures, not be "fixed" by reduced demand
  accidentally making them pass for the wrong reason.

### 5.3 What is *not* a strictness assumption

To keep the audit honest, these current behaviors are demand-compatible
already and should not be rewritten under cover of this plan:
dependency-scoped refinement itself; joint-context preservation;
stopped-work reification and resumption; constraint intersection for
non-fresh `collect` variables; per-binding budget suspension as
*policy*; diagnostics outside semantic data; reconstruction round-trip
contracts.

---

## 6. Target architecture

### 6.1 Observation/dependency graph and obligations

- **Obligation record** as specified in §3.2, a first-class node in
  the evaluator's representation, sibling to values and suspensions.
  It carries: residual expression + scope/captures, joint context
  reference, observations satisfied so far, state
  (`pending`/`satisfied`/`refuted`/`suspended`), **ownership edges**
  (required-support vs. merely-carried, per alternative, through
  substitution/closures/clouds/reconstruction), invocation identity
  for allocation (§3.8), and diagnostic provenance (non-semantic).
- **Dependency graph**: edges from contributions (bindings, rows,
  alternatives, results) to the obligations and variables they depend
  on, generalizing the existing declaration-requirement records
  (`docs/dependency-scoped-refinement.md`) from declaration granularity
  to expression granularity. Edges are typed: **required support**
  (refutation eliminates the contribution, in the alternatives where
  the edge holds) vs. **carried/value-governing** (refutation
  eliminates only the governed expression's own alternatives).
  Variable-sharing and capture create carried edges, never required
  ones; only constructions whose semantics require a condition
  (§3.2) create required edges. Refutation propagates along required
  edges only; observation requests propagate against dependency
  edges. Joint alternatives keep joint edges; the graph must
  represent "depends on (x ∧ y)" vs. "supported by (x ∨ y)"
  distinctly, as the current requirement records already do for
  declarations. This graph is also the representation that could
  solve the guard-ownership problem generally — but it does not
  solve it automatically: the edge-typing rules per construction
  are semantic decisions, reviewed at G1, not emergent behavior.
- **Observation propagation table**: a written, reviewed table
  (Phase 1) mapping each construction × observation request →
  sub-observations, with dependency relationships and ownership
  edge-typing per construction. This table
  is the semantic core of the refactoring; code implements the table,
  and probes test the table. Constructions: application, association,
  cloud literal, precipitation, tuple (partial `()` and complete
  `[]`), constraint `:`, `not`, `collect`, `let`, module literal,
  import, quotation/splice, `new`, `free`, composition operators,
  guarded forms.
- **Context integration**: obligations live in joint contexts, not
  beside them — but living in a context is not being required by it.
  Variable refinement intersects as constraint sets always have;
  existence requirements exist only where a required-support edge
  says so. Copy-on-import copies obligations with ownership;
  specialization on refinement applies to obligations exactly as to
  saved clouds/rows today, preserving edge types.

### 6.2 Evaluator structure

- The evaluator becomes an **observation interpreter**: given an
  obligation (or expression + context) and an observation request,
  it performs the minimum work the propagation table requires,
  returns a value / constrained value / suspension / refutation,
  and updates the obligation's state and retained partial results.
  Further observations resume from retained state; no observation is
  treated as "higher" than another except where the table states a
  dependency.
- **Beta reduction is the enabling mechanism**: substituting an
  undemanded argument into a body without evaluating it — preserving
  joint constraints, multiplicity, and sharing — is exactly what the
  beta-reduction acceptance criteria are being written to pin down.
  Needed narrowing without sound beta reduction would re-evaluate or
  duplicate obligations. Hence Phase 1 ordering (§7).
- **Canonicalization on demand**: table/rule canonical forms are
  produced when equality, matching, hashing-for-dedup, display, or
  sealing demands them, and cached on the obligation/value so repeated
  demand is free. The invariant to prove in Phase 3: canonical form
  is a function of meaning, not of when canonicalization happened.
- **No hidden state**: after any return, all undemanded work is
  represented as obligations reachable from returned values/contexts.
  The evaluator holds no private queue of "things to evaluate later"
  that semantics depends on; the scheduler's speculation queue (§6.3)
  is explicitly non-semantic and may be dropped at any return.

### 6.3 Scheduler: eager optimistic evaluation

- **Priority order**: (1) demanded work, in demand order; (2)
  obligations holding required support for demanded work (their
  refutation would eliminate observable contributions); (3)
  obligations in the module being edited/probed; (4) everything else.
  (Priority tier 2 is about *discovery speed* for results already
  supported; sharing variables does not make an obligation required
  support — §3.2.) Within a tier, iterative
  deepening rounds with aging, per the settled budget-scheduler
  design: focus commonly reused bindings, suspend/resume, no
  starvation.
- **Budget interaction**: demanded work draws on the invocation
  budget; exhaustion suspends the individual binding/obligation,
  never the module or cloud. Speculation draws on a separate,
  smaller, explicitly speculative budget (editor idle time, a
  fraction of invocation budget in batch mode) and its exhaustion is
  silent. Raising budget resumes suspensions; it does not restart.
- **Speculation rules**: speculation may investigate obligations
  under any observation, populate caches, and discover refutations
  (which then propagate along required-support edges only).
  Speculation must not: create invocations or allocate fresh symbols
  at points construction within an established invocation hadn't
  reached (§3.8), execute effects, mutate shared contexts in ways
  that choose witnesses, promote value-governing conditions into
  requirements, or charge its cost to demanded work's budget.
  Speculative results are refinements of obligation state —
  monotone, discardable, and never load-bearing for correctness of a
  returned value.
- **Editor integration**: the editor is the primary speculation
  consumer — squiggles for refuted obligations, hover/probe results
  warmed in advance, module health at a glance. Per the editor
  concurrency proposal, speculation writes go through the same
  transactional store with idempotent refinement writes; the language
  server consumes obligation states and diagnostics and does not
  interpret program-defined IO.
- **Meaning preservation, not identical reports**: speculation may
  turn a suspension into a proved result or refutation, so
  speculation-on and speculation-off runs under a finite budget
  cannot always return identical statuses, and this plan does not
  promise they will. The contract is that both preserve the same
  **meaning**: additional work may resolve uncertainty, but may never
  contradict an earlier decisive answer, silently discard
  restrictions, eliminate contributions the obligation did not own
  support for, or change allocation identity. A speculation-off
  suspension and a speculation-on proof of the same obligation are
  compatible outcomes; a speculation-on refutation of a contribution
  that speculation-off proved present is a bug. This is a testable
  invariant (§9) and the main guard against optimism leaking into
  semantics.

### 6.4 Termination

Current termination rests on finite syntax/table traversal, finite
alternative products, and occurs-checked unification, with recursion
returned as symbolic data. Needed narrowing changes the argument, not
the obligation:

- Demand propagation descends finite syntax; each demand step either
  reaches a value, refines a variable (finite structural descent via
  the unifier), suspends, or generates strictly smaller sub-demands —
  the Phase 1 table must include, per construction and observation,
  the measure that decreases. (No completeness/optimality guarantee
  is imported from the needed-narrowing literature — §1.3.)
- Deferred products: forming alternatives lazily must not create an
  unbounded demand loop (demand alternatives of A → demand
  alternatives of B → demand alternatives of A). Cycles through
  obligations are possible once construction is lazy (a cloud
  containing an obligation that references the cloud); the evaluator
  needs cycle detection that suspends with faithful symbolic work,
  per the normalization contract's open-recursion clause — never a
  divergence claim.
- Speculation terminates by budget, always; it is not part of the
  mandatory-analysis termination argument.
- Every phase that adds a demand rule or obligation transformation
  carries its termination note, per repository policy.

---

## 7. Phased migration

Each phase: scope, invariants that must hold at its end, compatibility
story, and rollback. Phases are ordered so that every intermediate
state is a working, shippable evaluator; no phase requires the next to
be correct. Estimated sizes are relative (S/M/L), not schedules.

### Phase 0 — Audit and characterization (M)

Per the review's recommendation, Phase 0 (and capture-safe beta
reduction under current semantics, Phase 1's implementation half) may
proceed now; nothing in this phase changes application semantics.

- Confirm/refute every §5 item against source, **separately per
  implementation (prototype vs. Next) and per kind of strictness**
  (argument strictness, eager normalization, strict value-only API
  restrictions, existence obligations in residuals — §5). Produce
  the audit table with file/module references. Identify the
  representation seam
  (Work/Environment/Value cluster) where an obligation state can be
  added without import cycles, per `docs/evaluator-architecture.md`'s
  extraction guidance.
- Characterization tests: pin current strict behavior where it is
  observable (unused-argument refutation, unused invalid definition
  failure, assertion in unused module, source-order allocation,
  whole-module refusal, the guard-locality boundary of §3.2, and
  allocation invocation identity — two calls to
  `make = ?ignored => new` staying fresh relative to each other,
  per `test/NextNominalIO.hs`) so later phases change behavior
  *deliberately* and visibly, one surface at a time.
- Invariants: no behavior change. Rollback: delete tests.
- Gate G0 (§8): audit reviewed; surfaces list agreed complete enough.

### Phase 1 — Observation/ownership specification and beta reduction (L, prerequisite)

- Write the observation propagation table (§6.1) as a reviewed
  document, including ownership edge-typing per construction;
  reconcile it with `contrib/beta-reduction-acceptance-criteria.md`,
  explicitly superseding the "unused arguments are evaluated and can
  refute" criterion with the obligation/ownership semantics of
  §3.2, while keeping the joint-constraint, multiplicity, and
  constraint-distribution criteria intact. The worked derivations
  for the guard-locality counterexample, unused failing arguments,
  shared variables, and reconstruction (§3.2, §4.2, §4.7, §4.8)
  are part of this deliverable and must be approved before Phase 2
  changes application semantics (gate G1).
- Land capture-safe beta reduction to the acceptance criteria under
  current semantics, since needed narrowing is unsound without it
  (§6.2) and substitution is where ownership transfer is defined.
  Beta reduction alone, under still-strict semantics, is a strict
  improvement and the rollback-safe foundation.
- Invariants: semantics unchanged (still strict); beta criteria
  probes pass. Rollback: beta reduction is independently valuable;
  no rollback expected.

### Phase 2 — Obligations for unused arguments and bindings (L)

- Introduce the obligation record and typed dependency edges
  (required support vs. carried, §3.2/§6.1) at expression
  granularity. Application no longer evaluates unused arguments;
  they become obligations whose ownership follows the G1-approved
  rules — in particular, no guard is promoted to a shared
  requirement by argument position, capture, or variable sharing.
  Module bindings not
  demanded through the exit/probe are obligations, not evaluated
  declarations — ending whole-module budget poisoning and
  whole-module refutation as structural consequences.
- Fresh-symbol contract per §3.8 decision (gate G2), with invocation
  identity preserved under every option.
- Compatibility: a `--strict` evaluation mode (name TBD) preserving
  current behavior for comparison and for users who want
  fail-on-unused-invalid; default flips only at Phase 4.
- Invariants: demanded results identical to strict mode on the
  existing test suite except for the characterized surfaces changed
  in this phase; both sides of the guard-locality boundary hold
  (§9); speculation does not exist yet, so meaning preservation is
  trivial; reconstruction round-trips obligations with ownership.
- Rollback: strict mode is the rollback; obligation machinery can be
  disabled by demanding everything at construction.

### Phase 3 — Lazy construction and canonicalization on demand (L)

- Association/cloud/module construction and composition operators
  (`then`/`else`/`converse`/guards) become undemanded construction;
  canonicalization moves to demand points (equality, matching,
  dedup, display, sealing) with caching.
- Prove canonical-form independence from demand timing (§6.2);
  extend round-trip tests to obligations nested in rows/captures.
- Invariants: equality and matching results unchanged on the suite;
  bare-assertion representation comparison still compares canonical
  representations (now produced on demand); normalization-contract
  stability table holds — decisive comparison results never regress
  to unproven.
- Rollback: observe `full` at construction (a scheduler policy, not
  a code revert) restores eager construction.

### Phase 4 — Diagnostics, assertions, and default flip (M)

- Refuted obligations and unused invalid definitions become
  diagnostics (§3.10); assertions in unused modules become
  diagnostics by default, errors under strict-check mode.
- Probe protocol gains obligation states; editor renders pending /
  suspended / refuted / satisfied distinctly; `check` reports
  obligation health.
- Default evaluation mode flips to needed narrowing; strict mode
  remains available. Documentation (`docs/evaluation.md` support
  boundary, AGENTS.md eager-composition rule) updated in the same
  change — no stale strictness claims.
- Gate G3 (§8) before the flip: Barend approves the diagnostic-vs-
  error policy on real programs (tour, farmer, knights and knaves,
  examples suite).

### Phase 5 — Eager optimistic scheduler (M)

- Speculative evaluation per §6.3: priority tiers, separate budget,
  iterative deepening with reuse focus and aging, editor integration
  through the transactional store.
- Meaning-preservation invariant (§6.3) tested by running the suite
  with speculation on/off: statuses may differ where speculation
  resolved a suspension, but no decisive answer may be contradicted,
  no restriction discarded, no contribution eliminated without
  required support, no allocation identity changed.
- Invariants: speculation never creates invocations or allocates,
  never executes effects, never chooses witnesses, never promotes
  guards; dropping the speculation queue at any return is always
  safe.
- Rollback: disable speculation; semantics unaffected by construction.

### Phase 6 — Hardening and cleanup (M)

- Remove strict-mode-only code paths that are no longer reachable
  except through the explicit strict flag; decide strict mode's
  long-term fate (keep as check mode vs. remove) at gate G4.
- Performance pass against §10 benchmarks; memory profile in the
  browser build; documentation sweep distinguishing implemented
  demand behavior from remaining gaps.
- Update the tour/backlog: needed narrowing is itself a tour-worthy
  behavior (unused expensive argument, module with one bad binding),
  demonstrated only once it actually evaluates that way.

### Compatibility summary

- **Source compatibility**: all existing programs remain valid;
  programs that *relied* on strict refutation of unused code change
  observable behavior (they now succeed with diagnostics). This is a
  semantic-version boundary, announced as such, per the normalization
  contract's rule that semantics changes are not compatible
  improvements.
- **Representation compatibility**: sealed artifacts and probe JSON
  gain obligation states; version both. Old artifacts without
  obligations restore as fully demanded values.
- **Test compatibility**: characterized strict-behavior tests are
  updated phase by phase with reviewed diffs; no blanket fixture
  regeneration.

---

## 8. Decision gates

- **G0 — Audit completeness** (after Phase 0): is the §5 surface list
  complete, and is the representation seam identified? If the audit
  finds strictness encoded somewhere load-bearing and unexpected
  (e.g., in the solver's context representation), re-plan before
  Phase 2.
- **G1 — Observation table and obligation ownership** (Phase 1):
  Barend approves the propagation table, the ownership edge-typing
  rules, the worked derivations (guard-locality counterexample,
  unused failing arguments, shared variables, reconstruction), and
  the supersession of the unused-argument criterion in the
  beta-reduction document. This is the semantic commitment point;
  application semantics do not change before it, and everything
  after it is implementation.
- **G2 — Fresh symbols** (before Phase 2): allocation contract
  (§3.8 options a/b/c). Recommendation is (a); (b)/(c) reshape
  Phases 2–3 and test-fixture semantics.
- **G3 — Diagnostics policy and default flip** (Phase 4): unused
  invalid code and unused-module assertions as diagnostics vs.
  errors; strict-check mode's exact contract.
- **G4 — Strict mode fate** (Phase 6): keep indefinitely as a check
  mode, or remove after a deprecation period.
- **Standing gate**: if any phase cannot preserve meaning
  preservation under speculation, the guard-locality boundary, or
  the reconstruction round-trip (ownership included), stop and
  re-plan that phase; these invariants are not negotiable for
  schedule.

---

## 9. Acceptance tests and probes

Probes are stated as expression → expected outcome under the proposed
semantics. Exact surface syntax to be confirmed against the current
parser when implemented; several use constructs whose current support
is partial, and those probes double as acceptance gaps until the
underlying fragment lands — they must not be marked pending or
expected-error, per repository policy.

### Demand and obligations

1. `(?x => 5) <refuted-expression>` → `5`, with a refuted obligation
   reported as diagnostic; no program failure. (Strict mode: failure.)
2. `(?x => 5) <expensive-search>` with a small budget → `5` promptly;
   obligation `pending`; budget exhaustion does not suspend the
   result.
3. Unused argument constraining a shared variable (§4.2): result
   carries the refinement of the shared variable; refutation of the
   argument eliminates the result only in alternatives where the
   result depended on the argument having a value; with an explicit
   required condition (`y : g y`), refutation eliminates the result;
   independent sibling contributions survive in all cases.
3a. **Guard locality, both sides** (§3.2, §4.7):
   `((?v => ?ignored => v) (99 : not (f 5))) 0` — defining the
   expression preserves the independent possibility `f = (5 => 7)`
   (other uses of `f` unaffected); observing the result under that
   possibility yields no outputs. Both assertions in the same test.
3b. Reconstruction of 3a's result/module, re-read: both sides of 3a
   still hold; `(?unused => 5) (...{})` round-trips as `5` with a
   refuted diagnostic obligation, not a failure.
4. Multiplicity: unused argument with six alternatives → one result,
   reduction-step count independent of the alternative count.
5. Joint alternatives: two demanded fields sharing a variable produce
   joint alternatives only; no crossed witnesses (dependency-scoped
   refinement regression suite must pass unchanged).

### Construction and matching

6. `{ "a" => <expensive>; "b" => <refuted> } "a"` → expensive value
   demanded only on lookup; `"b"` row's refutation does not affect
   the `"a"` result; exact-cloud match against the table demands both
   rows and fails/refutes accordingly.
7. Canonicalization timing: equality assertion between two tables
   constructed lazily equals the strict-mode result; decisive
   comparison results preserved across phases (normalization
   contract).
8. `converse converse` applied to `converse and` → whatever matching
   support provides (currently unsupported matching); needed
   narrowing must not change this outcome in either direction.
8a. Observation independence: equality of two tables differing in a
    known row decides unequal without evaluating other rows;
    rendering a binding whose full materialization suspends still
    produces a faithful residual presentation (`render` does not
    imply `full`).

### Negation, constraint, collect, precipitation

9. `"yes" : not <expensive>` → existence demanded, alternatives not
   enumerated (step-count assertion); undecidable existence yields
   constrained/pending, not failure.
10. `subCloudOf` universal-quantification probes from the island
    example: `{}`, `{"goat"}`, `{"wolf"; "goat"}` survivor sets
    unchanged.
11. `collect ?x from { ...x }` undemanded → pending obligation;
    demanded under a finite outer constraint → finite cloud;
    demanded with no finite outer constraint → finite symbolic
    representation (expression with constrained free variables),
    **not** a suspension for infinitude; unsatisfiable context → `{}`
    successfully.
12. `...{}` in an unused argument → obligation refuted, result
    unaffected; `...{}` in a demanded position → branch failure, as
    now.

### Modules and import

13. Module with one refuted binding and one good binding: import,
    use the good binding, module not refuted, diagnostic for the bad
    binding; whole-module constraint refuting the module still
    refutes it.
14. Two imports of the same module: demand/refutation in one does not
    affect the other; obligations refresh with the context, sharing
    preserved within each import.
15. Sealed export containing pending obligations: round-trip
    reconstruction preserves meaning; second round trip canonical;
    no allocation replay; import of the artifact evaluates nothing
    until demanded.

### Fresh symbols and effects

16. `new` in an unused argument: allocation behavior per G2 decision,
    pinned by probe; one established computation observed/rendered
    repeatedly → same symbol; **two calls to
    `make = ?ignored => new` → distinct symbols** (invocation
    identity, `test/NextNominalIO.hs` regression); distinct
    occurrences → distinct symbols; speculation creates no
    invocations and allocates nothing.
17. Symbolic IO request constructed but undemanded → never executed;
    demanded by a driver → executed once; speculation executes
    nothing.

### Scheduler and meaning preservation

18. Suite run with speculation on vs. off: meaning preserved —
    statuses may differ only where speculation resolved a suspension
    into a proof/refutation; no decisive answer contradicted, no
    restriction discarded, no unsupported elimination, no allocation
    identity changed. A test that diffs raw statuses and demands
    identity is itself wrong and must not be written.
19. Budget: trivial binding solves while expensive sibling binding
    suspends; raising budget resumes the suspension without
    restarting; literal source cloud/module never suspends as a
    whole.
20. Starvation: a low-priority obligation under continuous demanded
    load is eventually speculated (aging) or explicitly reported as
    never reached — not silently dropped from diagnostics.

---

## 10. Benchmarks

Targets inherited from `contrib/search-pruning-proposal.md`, restated
as acceptance criteria for this refactoring (cold solve including
parsing, developer desktop; reduction steps recorded alongside
wall-clock):

- Ordinary probes: tens of milliseconds.
- Farmer crossings-only first solution: under 50 ms.
- Farmer action-level first solution: under 300 ms; tighten if beaten
  by an order of magnitude.
- All-solutions and optimality: separate benchmarks, not gated here.

Benchmarks specific to needed narrowing:

- **Unused-argument cost**: `(?x => 5) <farmer-search>` and module
  with one expensive binding probed at a trivial binding — both
  should cost ~the trivial part only, in wall-clock and reduction
  steps, at any budget.
- **Multiplicity cost**: unused argument alternative count 1 vs. 6
  vs. 60 — flat cost curve.
- **Demand overhead**: existing suite wall-clock and step counts,
  strict vs. needed narrowing with speculation off — needed narrowing
  must not be slower on fully demanded programs by more than a small
  constant factor (to be set at G1 once Phase 1 numbers exist);
  obligation bookkeeping is the suspected overhead.
- **Speculation benefit**: time-to-first-diagnostic in the editor on
  a module with a refuted unused binding, speculation on vs. off.
- **Memory**: browser build heap on the examples suite; lazy
  construction should reduce peak heap, and any increase is a
  regression to explain.

---

## 11. Risks and open questions

Risks:

- **Ownership misclassification.** The whole design rests on typing
  each condition correctly: value-governing vs. independently
  required. Misclassify a guard as required and the guard-locality
  regression returns; misclassify a requirement as value-governing
  and results survive that should have been eliminated. Mitigation:
  edge-typing rules reviewed per construction at G1, worked
  derivations (§4.7/§4.8), both-sides probes (§9.3a/3b) as standing
  regressions, and no application-semantics change before G1.
- **Canonicalization is load-bearing.** Eager composition currently
  produces the canonical forms that equality, matching, and dedup
  assume. Lazy construction defers canonicalization; if canonical
  form turns out to depend on construction history in any corner,
  Phase 3 surfaces it as equality/matching regressions. Mitigation:
  Phase 0 audit of every canonical-form consumer; Phase 3 invariant
  tests before default flip.
- **Obligation blowup.** Every undemanded subexpression becomes a
  retained record with context references. Programs that construct
  large relations with many rows could retain more memory than strict
  evaluation, which evaluated and discarded. Mitigation: obligations
  share contexts (no copying), satisfied obligations collapse to
  their constraints, and §10 memory benchmarks gate Phase 3.
- **Demand cycles.** Lazy construction permits obligation cycles
  strict evaluation couldn't express. Mitigation: cycle detection
  suspending with faithful symbolic work (§6.4); probes for
  self-referential clouds/modules.
- **Diagnostics noise.** Making unused-code refutation a diagnostic
  could flood the editor on programs with intentionally dead
  exploratory code. Mitigation: G3 policy decision with real
  programs; per-module diagnostic suppression as a possible follow-up,
  not a semantic change.
- **Speculation unsoundness by leak.** Meaning preservation is easy
  to state and easy to violate accidentally (allocation, invocation
  creation, witness choice, guard promotion, budget charging).
  Mitigation: speculation off by default until Phase 5 tests exist;
  invariant tested continuously, with status differences from
  resolved suspensions expected and allowed (§6.3).
- **Two evaluators.** The original prototype and the Next evaluator
  encode strictness differently, in different kinds (§5); this plan
  targets the Next evaluator as the future, with the prototype's
  behavior as characterization reference. The audit reports each
  surface per implementation and per kind; if parity requirements
  force both to change, Phase 2–3 costs roughly double — confirm at
  G0. No phase may assume a prototype fix transfers to Next or vice
  versa.

Open questions:

- Is an explicit strictness/demand annotation wanted in the language
  (e.g., "evaluate this argument now" as a documented idiom), or is
  `:`-constraint against the expression sufficient idiom? Deferred;
  no syntax in this plan.
- Observation for display: probing a binding in the editor requests
  `render`, with expandable obligations — but how much refinement
  should render trigger before presenting a residual? Editor UX
  decision, affects Phase 4 probe protocol. `render` must stay
  useful when `full` is impossible (§3.1).
- Interaction with `Rec` machines: a recursive request's continuation
  is an obligation-like record; should `Rec.bind` continuations and
  obligations unify into one representation? Attractive, but a
  separate design step; this plan keeps them distinct and compatible.
- Interaction with the LLM-as-solver vision: a pending obligation is
  precisely a handoff artifact with a contract. Whether obligation
  records should carry enough provenance for that handoff now, or
  later, is deferred.
- Strict mode naming and contract (`--strict`, `check --strict`, a
  module-level annotation?) — G3/G4.

---

## 12. Summary of the change in one paragraph

Exfol's semantics stops requiring evaluation that nobody observed:
unused arguments and bindings are carried as reified obligations
with explicit ownership — demand decides when an obligation is
investigated, ownership decides what its refutation eliminates, and
merely sharing a variable or a capture never promotes a
value-governing guard into a requirement. Observations are explicit
requests (existence, constructor, alternatives, membership
completeness, equality, render, full), not a ladder; construction of
relations and modules is lazy with canonicalization on demand;
allocation identity is invocation identity. Eagerness survives as
eager optimistic scheduling — speculation that surfaces diagnostics
and warms caches under a separate budget, preserving meaning (not
identical finite-budget reports) because obligations are represented
rather than assumed away. The migration is phased so each step
ships: separately-sliced audit, observation/ownership specification
plus capture-safe beta reduction under current semantics, obligations,
lazy construction, diagnostics and default flip, scheduler, cleanup —
with strict mode as the rollback throughout and decision gates at
the semantic commitment points, G1 above all.

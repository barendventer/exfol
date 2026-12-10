# Candidate execution drivers and nonproductive divergence

The ordinary-symbolic-result policy and incremental verified recursion solving
are accepted planned implementation work, not implemented facilities or
requirements of the language-family specification. The alternative driver
policies explore choices deliberately left open by the standard.
The names strict and non-strict are working labels for candidate implementations;
no language-wide behavior is established by this document.

See the [targeted literature review](observable-divergence-literature.md) for
formal and implemented precedents, their limits, and the remaining semantic
obligations for this proposal.
The [recursion-solver roadmap](../roadmap.md#verified-recursion-solving-and-symbolic-hangs-planned)
records implementation objectives and acceptance requirements.

The core now requires finite concrete branching. Productive infinite generators
mentioned below are therefore possible separate runtime extensions, not values or
enumeration facilities admitted by the core. Finite symbolic continuations and
symbolic infinite relations remain compatible with the core requirement.

## Common conservative engine

Drivers consume the values and residual expressions of the conservative engine.
They may resume work, interpret requests or generate executable code under an
explicit policy. Mandatory conservative analysis still terminates. Its outputs
must preserve the information a driver needs; a reduction valid only under one
interpretation must not be imposed unconditionally on all drivers.

The initial experiment retains proved nonproductive divergence symbolically.
The skip/error policies below are alternatives for later experiments, not the
selected initial behavior. The labels strict and non-strict identify those
candidate policies; dropping a divergent branch does not follow solely from
the general definition of strictness.
The broader semantic profiles must still specify their bottom-propagation laws.

## Result production and completion

| Behavior | Meaning |
| --- | --- |
| Finishes without producing results | Empty enumeration |
| Produces finitely many results and finishes | Complete finite enumeration |
| Continues producing results indefinitely | Productive infinite enumeration |
| Executes forever without producing a result | Nonproductive divergence |
| Produces results, then never produces another or finishes | Known results with a nonproductive remainder |
| Returns symbolic work without deciding its outcome | Unresolved computation |

An infinite generator is not nonproductive merely because it never completes.
A nonproductive remainder does not invalidate results already produced. Neither
absence of a result so far nor slow production proves nonproductive divergence.

## Blessed nonproductive-divergence expression

The proposed prelude protocol supplies ordinary symbolic values representing
specific certified kinds of nonproductive divergence under a specified
interpretation. Call one such value `Hang` in this document;
this is specification notation, not adopted source spelling or a reserved word.
Its payload or retained scope must identify the computation and interpretation
when needed to preserve meaning. It is not a marker for arbitrary recursive syntax,
an exhausted allowance, cancellation or inability to prove termination.

Each selected detector has a documented recognition contract: it emits its
symbolic result for the specified cases, and only those cases. There is no
promise to detect every nonproductive computation. A self request that may
return remains ordinary request data.
The marker describes a computation, not proof that its originating constraint
problem has no satisfying assignment.

Like other symbolic expressions, the marker is inspectable and reconstructible.
Constructing or matching it as data does not itself execute its interpretation.
The proposed policies below apply when a driver interprets it as active computation; they
do not demand scanning quoted or inactive data for forbidden symbols.

## Initial policy: ordinary symbolic divergence values

For the initial experiment, recognizing nonproductive divergence does not
eliminate its contribution or turn it into ordinary failure. The engine returns
an inspectable symbolic value recording that classification. Successfully
returning this representation does not mean the represented computation returned
an answer. Scope, arguments, captures, joint constraints, interpretation and
resolved allocations must remain available for faithful reconstruction.

There are no special core rules to propagate a recognized hang through every
operation that consumes it. The returned symbolic value participates in ordinary
matching, literal equality, clouds and constraints. A relation without a matching
association for that value can fail normally, and a negative constraint may
observe that failure. A relation with a matching association may inspect,
transform or explicitly propagate it. This deliberately makes the selected
recognition rules observable program semantics, not merely diagnostics.

Unrecognized nonproductive computations remain unresolved under a terminating
engine, or may run forever under an unrestricted evaluator. Lack of a returned
hang is not proof of termination or failure. Quoted descriptions of requests
remain data; recognition applies only at the documented interpretation boundary.

A certificate describes a particular computation or nonproductive remainder
under its context, not every branch of the containing relation. Independent
alternatives survive. Constraints may exclude the affected contribution without
requiring its computation, whether it occurs in key or output position. This
does not authorize treating an unresolved key as a mismatch.

Tooling may diagnose a proved hang, for example with an editor error underline.
An intentionality annotation may suppress that diagnostic without changing the
value, equality, constraints or branch semantics. Its spelling and checking
severity are not specified yet. These facilities are planned, not implemented.

### Recognition contracts and compatibility

Each detector's observable contract must specify:

- Its interpretation, divergence kind, recognition rule and assumptions on the
  retained context. Mandatory detectors require a terminating recognition
  algorithm; they cannot promise complete detection of arbitrary divergence.
- What is certified: an individual path, an entire computation, or a remainder
  after some results. Repeated call names alone do not certify nonproductivity;
  available alternatives, productive steps and relevant state must be accounted
  for according to the stated rule.
- The proof method and semantic provenance included in its result, and a stable
  result construction rule. If detectors overlap, specify which result is
  returned or which set of certificates is returned. Incidental proof-search
  order cannot silently select an observable result.
- The treatment of unsupported cases and the recognition guarantees. A timeout,
  cancellation or exhausted host resource is not a divergence certificate.

Because ordinary matching can distinguish these values, extending the recognized
class or changing its semantic certificate is not automatically a compatible
analysis improvement. Introduce an explicitly selected detector/profile revision
or otherwise establish observational compatibility. Internal improvements that
preserve the documented results remain possible. Extra optional discoveries may
be reported diagnostically without silently changing semantic outputs.

The recognition contract does not waive monotone refinement: specialized
evaluators preserve their caller's root constraints, identities and correlations.
Certificates must be valid under their retained assumptions. Materializing
associations entailed by a specified operation, such as transitive closure, is
distinct from broadening an existing logical variable's solution space.

### Symbolic identity and equality

Hang values may differ by documented proof method, divergence kind and semantic
provenance, as well as the represented computation and context. A single global
`Hang` atom is insufficient. Distinct hang identities must not become equal
merely because both computations are proved nonproductive. Aliases and faithful
reconstructions of the same value must preserve its identity;
printing and reading it must not silently allocate a different hang. The
computation and retained context must remain inspectable, rather than being
replaced by an unexplained opaque token. Semantic provenance is explicitly part
of the value's contract, distinguished from optional diagnostic stack traces,
rendering details and source-span metadata. Improving those incidental diagnostics
does not change identity.

The exact identity representation remains open, including how independently
constructed but structurally identical suspensions are distinguished and how
that identity survives scope-relative reconstruction. This is not implemented
by adding a fresh allocation on every normalization or inspection pass.

Ordinary `eq` compares returned hang values as symbolic data, without a special
rule making equality itself hang. A value equals itself under literal comparison.
Distinct symbolic representations can compare unequal without proving that their
represented computations would return unequal answers. Obtaining an operand
can still remain unresolved or diverge before any symbolic value is returned;
that is separate from comparing already returned values.

The existing total literal-comparison contract is unchanged. Any later facility
for explicitly interpreting or catching divergence descriptions must state its
own recognition contract; it cannot promise an answer for every divergent input.

### Immediate verification and cached authority

The recursion solver submits each newly generated certificate to the verifier
immediately. Successful verification populates a trusted cache so later checks
and transformations do not repeat already checked work. A cache entry identifies
the full claim, computation, relevant logical assumptions, interpretation and
version, and certificate. Reuse across refinement or freshening requires matching
assumptions or a justified context/identity transport; it must not drop restrictions
or confuse independent imported instances.

Certificates remain ordinary inspectable, constructible and transformable data.
A programmer may fabricate a claimed proof, but matching issuer symbols or
finding that the solver produced it is not verification. Trusted optimizations
and discharged obligations require a successful check or an applicable verified
cache entry. Failed verification cannot authorize those uses; unresolved checking
retains the obligation symbolically. Supplying a symbolic verification request
is not itself proof that verification succeeded.

Verified facts can justify transformations only within their stated assumptions.
They do not waive the separate requirement to preserve observable symbolic hang
results under the selected recognition contract.

### Closure materialization and finite symbolic boundaries

The specialist may reason by unfolding a recursive machine or constructing a
closure under self-application. The closure can be infinitary, so computing it
in full is not a mandatory algorithm. Incrementally unfold and simplify within
the selected policy; materialize an ordinary relation when finite completion is
established. Otherwise retain known associations together with their scoped,
correlated symbolic remainder, or produce a verified contracted hang for the
specific nonproductive contribution that has been established.

Finite cycle witnesses can expose dependencies analogous to direct cycles,
without changing ordinary looping recursion into a source-level recursive binding.
The specialist returns finite symbolic self-reference data to the core. There is
no need to relax the occurs check. Changing-state recurrences can require other
proof classes; detection need not become complete. Preserving independent answers,
productive steps and constraints is required throughout.

## Deferred alternative: non-strict driver's policy

When the driver encounters an active `Hang` branch certified by the conservative
engine, it treats that branch as contributing no results and proceeds to other
alternatives. It preserves prior results and their constraints. If the marker
represents only the remainder of a stream, only that remainder is discarded.
Productive infinite enumeration is not discarded by this rule.

This is an explicit execution interpretation, not an unrestricted solver rewrite.
It does not reopen sealed constraints or establish unsatisfiability of the original
symbolic problem. Negative observations such as `unless` use the resulting
execution interpretation only where that interpretation is explicitly selected.
A branching computation is not proved empty while other branches remain unresolved.

## Deferred alternative: strict driver's policy

When the driver encounters the same active marker, it raises a distinguished
execution error or panic rather than skipping it or reporting logical failure.
The error should retain useful provenance. It is not a new successful result or
proof of an empty solution space. Prior results, if already delivered, are not
retroactively invalidated; the observation reports the error rather than successful
completion of the remaining computation.

## Actual runtime divergence

These rules primarily concern divergence already recognized and represented by
the conservative engine. If an unrestricted driver executes a computation that
actually loops without producing a result, the execution can remain stuck and
never return. No general runtime detection of that loop is required or promised.
The strict driver's panic is not a universal divergence detector, and the
non-strict driver's skip rule does not guarantee progress past unrecognized loops.

Scheduling can permit other branches to progress through interleaving, parallelism
or explicit bounds. Those are additional execution-policy guarantees, not automatic
consequences of either marker policy. Cancellation or a bounded driver returns
an interruption or residual status, not an invented `Hang` certificate.

## Observation interfaces

A driver interface should expose produced alternatives incrementally, with their
joint restrictions, and separately report exhaustion, pending work, interruption
or error. A terminating core may return a finite symbolic continuation for further
work rather than enumerate an infinite stream. A request for another result may
itself fail to return under an explicitly unrestricted policy.

Consumers must not infer completion from a finite prefix or treat a driver's
skipping policy as a static proof about all possible executions. Different driver
interpretations are explicitly named semantics, not silent implementation variation.
The symbolic-result policy is planned recursion-specialist work. The alternative
drivers remain implementation candidates. None of these are implemented
prototype facilities or requirements on every language-family member.

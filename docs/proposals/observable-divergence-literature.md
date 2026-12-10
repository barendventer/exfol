# Observable, contracted divergence detection: literature review

Status: targeted primary-source review, 2026-12-08. This evaluates the
[execution-driver proposal](execution-drivers.md); it does not implement a
detector, change the language-family specification, or settle the remaining
semantics. Sources include research papers and official language documentation.
Dates below are publication dates where established, not search-engine crawl
dates. This is not an exhaustive novelty or patent search.

## Assessment

Observable detection of a specified class of recursive failures has substantial
precedent, including implemented languages and a formal adequacy result. It is
not evidence by itself of an impossible or abandoned design. The significant
cost is that detection becomes part of meaning: program transformations must
preserve the specified observations, not just ordinary returned answers.

The exact combination proposed for Exfol goes further than the closest systems:
ordinary comparable symbolic results, method/kind/provenance distinctions,
relational matching and failure-as-negation, retained logical contexts, and
reusable inspection. This review did not establish an existing system with that
entire combination. That is a search limitation, not a claim of novelty.

## Closest precedents and their outcomes

### 1. Nakata: distinguishing direct cycles from other divergence

Keiko Nakata's *Denotational semantics for lazy initialization of letrec: black
holes as exceptions rather than divergence* (FICS 2010) distinguishes direct
binding cycles from looping function recursion. The former yield a black-hole
exception; the latter remain divergent. It gives a denotational model and an
adequacy proof for a simply typed calculus. Exception handling motivates the
work, but the displayed calculus has no general catch construct, relational
nondeterminism, or solver contexts. Its theorem therefore does not establish
Exfol's full proposal. [Paper, author copy hosted at Oxford](https://www.cs.ox.ac.uk/ralf.hinze/WG2.8/27/slides/keiko2.pdf)

**Assessment:** this is the closest positive formal precedent. A selected
recursive pathology can have a distinct semantic outcome without making all
divergence decidable. Extending that result to ordinary matchable certificates
remains our work.

### 2. Racket and OCaml: precise, usable operational contracts

Racket specifies that forcing an ordinary promise again before its original
force returns raises an exception. Promise results and exceptions are cached.
Its separate `delay/name` promise explicitly does not raise that exception on
self-forcing. This is an implemented, documented distinction between selected
evaluation protocols, not an optional universal loop detector.
[Racket promise reference](https://docs.racket-lang.org/reference/Delayed_Evaluation.html)

OCaml documents `Lazy.Undefined` for recursive self-forcing, and specifies reuse
of the value or exception from an earlier force. Its concurrency restrictions
mean this must not be read as a general certificate that every occurrence of
`Undefined` proves a sequential infinite loop.
[OCaml 5.2 Lazy reference](https://ocaml.org/manual/5.2/api/Lazy.html)

**Assessment:** these support an explicit reentrant-demand event as a practical
contract. They do not return arbitrary mathematical nontermination proofs as
ordinary object-language values. Their contracts attach to designated objects
and operations, rather than unspecified optimized program graphs.

### 3. Haskell's imprecise-exception work: a directly relevant warning

Peyton Jones, Reid, Henderson, Hoare and Marlow, *A Semantics for Imprecise
Exceptions* (PLDI 1999), explicitly considers detectable bottoms in section 5.2.
A black hole may produce `NonTermination`, but detection is not required.
Section 5.3 explains the tradeoff between precise exceptions and optimization
freedom; its model cannot give every loop only a `NonTermination` outcome while
retaining its other goals. It points to operational semantics for a more precise
account. This is a constraint on that semantic design, not an impossibility
theorem about every language exposing restricted detection.
[Paper, sections 5.2–5.3](https://www.microsoft.com/en-us/research/wp-content/uploads/1999/05/except.pdf)

**Assessment:** Exfol's exact recognizer contract deliberately chooses less
implementation freedom than an optional detector. Merely documenting a detector
does not prove that existing normalization laws remain sound.

### 4. Value recursion has formal treatments with explicit errors

Moggi and Sabry's *An abstract monadic semantics for value recursion* (2004)
develops operational value recursion with effects. It also demonstrates that a
previously proposed axiom fails for the continuation monad. This supplies
background for treating recursive initialization through specified operational
rules, rather than assuming unrestricted fixed-point identities survive.
[Publication and abstract](https://www.numdam.org/articles/10.1051/ita:2004018/)

### 5. Logic-program loop checking: soundness has a specific meaning

Bol, Apt and Klop's *An Analysis of Loop Checking Mechanisms for Logic Programs*
(1989 report) distinguishes soundness, completeness and program classes. It
proves that no weakly sound and complete **simple** loop check exists even for
function-free programs, and gives sound checks complete for restricted classes.
That qualified theorem concerns their pruning framework; it is not a claim that
tabling cannot terminate on finite Datalog.
[CWI report, especially definitions and theorem 3.10](https://ir.cwi.nl/pub/5811/5811D.pdf)

SWI-Prolog's tabling documentation describes suspending repeated variant calls
and resuming them with tabled answers, avoiding left-recursive looping while
recovering results. [Official tabling documentation](https://www.swi-prolog.org/pldoc/man?section=tabling)

**Assessment:** repeated calls can signal an inference dependency, not a proof
that no answer exists. Exfol must distinguish a chosen search path from the
whole relation and preserve other alternatives. A pruning check's correctness
also does not automatically justify producing a semantic divergence certificate.

### 6. Nontermination certificates are a successful verification technique

Emmes, Enger and Giesl, *Proving Non-Looping Non-Termination Automatically*
(IJCAR 2012), give finite witnesses beyond repeated-term loops. Their evaluated
AProVE extension proved 75.9% of 58 selected non-looping examples within a
one-minute per-example limit. This is benchmark evidence, not a completeness
claim. [Paper, introduction and experiments](https://verify.rwth-aachen.de/giesl/papers/IJCAR12.pdf)

The AProVE system paper describes machine-readable termination/nontermination
certificates and independent certification. It reports that online certification
found three previously missed soundness bugs. For its Java analysis,
nontermination is existential: an infinite execution exists. Such a witness is
not proof that all executions lack an answer.
[AProVE system paper, sections 2 and 5](https://verify.rwth-aachen.de/giesl/papers/JAR-AProVE.pdf)

**Assessment:** proof-method-specific certificates and small checkers are
credible engineering choices. These analyzers report proofs about programs;
they do not demonstrate that injecting the certificate into the analyzed
program preserves its behavior.

### 7. The bottom algebra cannot be imported wholesale

Lassen, Levy and Panangaden, *Divergence-Least Semantics of amb Is Hoare*,
establish a conflict between their standard `amb` laws, divergence-sensitive
observations and a divergence-least fixed-point account. Their `amb` returns a
first answer under fair evaluation; it is not Exfol's retained set of results
and residual contributions. The theorem is therefore a warning about assuming
all these algebraic properties together, not a direct refutation of Exfol.
[Paper](https://pblevy.github.io/papers/ambdivleast.pdf)

## Consequences for Exfol: design analysis

The following are our deductions and proposed review questions, not results
claimed by the cited papers.

### Distinguish a detected event from a theorem about the resulting execution

A handler can recover from a recursive-demand error. Schematically, a delayed
computation could attempt to force itself, catch the reentry event, and return
7. The surrounding computation then terminates. This is a derivation from the
documented promise behavior, not an executed example in this review.

Consequently, a certificate must name its subject and interpretation. It might
describe a cycle in an unmediated computation, or a reentrant demand encountered
by a particular evaluator. It must not claim that the enclosing, recovering
program necessarily diverges. If detection changes execution, the detector's
rules belong in the semantics being analyzed.

### Preserve the recognition contract through optimization

For a named detector D, it is insufficient to prove that a transformation
preserves all ordinary answers while disregarding D's observable results.
Inlining, sharing, unfolding, memoization and canonicalization need examination:
could they introduce/remove a recognized cycle, change proof selection, or
change semantic provenance? This is a question for each rule, not a blanket ban
on these transformations.

A promising boundary is a named evaluator over a specified reified expression
language. D's reference rules then operate on that language's representations.
Host optimizations must preserve the named evaluator's observations, even if
the host uses a different implementation graph. Exfol's existing distinction
between interpreter relations and evaluator policies is helpful here.

### Exact detection behavior is stronger than certificate soundness

A proof checker establishes that an emitted certificate is valid. It does not
establish that the detector always emits the promised certificate, emits no
extra kinds, or selects the same certificate when proofs overlap. Ordinary
matching makes those operational guarantees observable. Each needs tests and
a semantic justification independent of proof validation.

Core detection must also terminate. Initially choose a small recognition rule
with a finite algorithm; do not promise recognition of a mathematically defined
class without showing that its detection fits the mandatory policy. Physical
timeouts remain interruptions, not divergence kinds.

### Retain logical and relational distinctions

A proof depending on a logical context must remain valid under that context;
import refresh must preserve its sharing. An existential divergent execution
does not eliminate terminating alternatives, and a productive recursive step is
not nonproductivity. Recognition of an output does not license treating an
unknown key as a mismatch. Semantic method/kind/provenance must be separated
from optional why-not diagnostics, whose collection must not change outcomes.

## Suggested next experiment

Keep the accepted proposal, but formalize one detector before implementing a
family of them. Specify its finite input state, demand event, scope assumptions,
certificate construction and behavior under ordinary matching. State whether
the certificate concerns the base interpreter or the detector-enriched one.

The acceptance matrix should cover direct and mutual demand cycles; productive
recursion; unreachable hung outputs; unresolved keys; surviving independent
alternatives; a consumer that handles the returned symbol; overlapping proof
methods; refinement order and import refresh; canonical round trips; and every
optimization proposed for that detector's reference language. Tests alone do
not replace a soundness argument.

The evidence supports a bounded experiment. It does not yet justify universal
recognition, unrestricted fixed-point laws, or the claim that proof-relevant
hang values preserve all of Exfol's intended algebraic identities.

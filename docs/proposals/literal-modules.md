# Literal values and symbolic expressions as erasable modules

Status: exploratory, deferred to solving and materializing modules from logical
variables. Explore both directions before choosing. This is not a change to the
current distinct primitive-value categories or a normative specification addition.

## Motivation

A visible value could have a Smalltalk-style module interface while its underlying
key remains distinct from that interface. Conceptually, a numeric literal could
expose `5.representation` or `5.key`, plus operations and alternative representations.
The notation here is illustrative, not a claim about the implemented parser.
A module can own a fresh atom through `new`; returning that atom as its key breaks
the proposed self-representation cycle. The module is not its own key, and the atom
requires no further module representation.

For symbolic expressions, a module might expose its AST and interpretation
relations under ordinary entries. Interpretations remain relation data; choosing
an evaluation strategy or realizing effects remains a separate driver decision.
No open recursion or implicit execution follows from exposing these entries.

## Two directions to explore

1. Keep base values and symbolic expressions in their current categories. Expose
   blessed ordinary modules whose operations construct inspectable requests and
   whose protocols can be recognized by runtime drivers or code generators.
   This is sufficient for the intended runtime integration; literal values need
   not themselves become modules.
2. Represent the visible literals or expressions as ordinary module values with
   finite or symbolic definitions. Their runtime module representation may be
   erased when a backend proves a compatible concrete implementation. Compare
   their solver behavior, equality, reconstruction and usability against the
   first direction before adopting this representation.

An unmaterialized symbolic module is not an absent module. Physical allocation,
semantic construction and complete table materialization are distinct concerns.
Any alternative must preserve meaningful inspection even when no runtime module
object is allocated.

## Canonical structural keys need no global interning table

An expression key need not be an opaque, freshly allocated nominal atom. Its
canonical representation can itself be the key, structurally equal for equal
representations and distinct from atoms allocated by `new`. A virtual table of
canonical expressions can then be a pure implementation technique, not a mutable
registry whose encounter order determines identity. This does not make each key a
fresh allocation: copying a structural key preserves its equality.

Canonical means the agreed literal structural representation, not whichever
semantic reductions a newer specialist happens to prove. Define the key's shape
and distinction from other representations before committing to an encoding.
Whether the full module interface or only a separately accessed representation
is being compared must remain explicit. Under current structural equality,
adding an entry changes the module value even if its representation entry remains
the same. This proposal does not override that equality rule.

Generative import may be an on-demand materialization point. Materialization alone
does not make a structural key fresh: current generative policy freshens owned
nominal symbols. If a fresh instance needs a different key, its construction must
provide an owned nominal anchor explicitly, while its canonical representation
may remain unchanged. Whether this special literal instantiation is desirable
remains to be tested, not assumed as an implemented import rule.

## Per-family literal recognition and primordial keys

Adoption need not be uniform. Strings or numbers could expose literal modules even
if arbitrary symbolic expressions retain another representation. Evaluate each
literal family independently; support for one does not commit the language to all.

Desired property: a component can recognize locally that a key belongs to a
particular literal, as though referencing a primordial symbol table, without
allocation, mutable registration or dependency on encounter order. Such a key is
canonical/intrinsic, not fresh in the allocation sense of `new`. A distinguished
family identity plus a canonical payload is a candidate structural encoding;
its exact representation remains open. It must remain disjoint from fresh atoms
and preserve the same literal's identity across ordinary reuse.

An unambiguous, decidable literal grammar is useful but not sufficient on its own.
Separate recognizing/parsing a finite literal, computing its canonical payload,
and deciding the equality promised for those payloads. Specify alternate numeric
spellings and string equality/normalization rather than inheriting accidental
parser behavior. Recognition and canonicalization must terminate and be local to
the representation and its specified dependencies.

Finite quoted syntax can plausibly meet this condition too, but a Lisp-like shape
does not establish it by itself. Binder scope, captures, quotation/splicing and
nominal references affect identity. Equality of canonical literal ASTs remains
separate from equivalence after evaluation or arbitrary user-defined rewrites.
Do not require deciding the latter to recognize a literal key. A syntax fragment
may support primordial keys while other symbolic forms do not.

## Solver and backend boundaries

Solving for a module must not require it to be an already allocated, completely
materialized table. Retain sound scoped symbolic possibilities and remainders;
do not reject them just because literal recognition or erasure has not succeeded.
Investigate how these representations affect matching, module transformations,
constraint propagation, import freshness and module synthesis.

Recognition that a solved module is a literal suitable for erasure can be a
separate lowering/optimization pass. A missed optimization should leave a correct
generic implementation, with worse performance or space use. Incorrect positive
recognition must never change behavior. This is a proposed correctness boundary,
not evidence that every symbolic module already has an executable generic path.
Where the conservative evaluator cannot finish, preserve reusable unresolved work
for a suitable later driver rather than pretending execution is available.

## Decision checkpoint and experiments

Revisit this choice when implementing module inference/materialization from logical
variables, not as a prerequisite for the current parity sprint. Explore both
representations using the same small programs and compare:

- exact literal equality, including interface changes and canonical expression keys;
- solving for module fields and operations with unresolved variables;
- ordinary and generative imports, shared keys and explicitly fresh instances;
- module application, precipitation, converse and transformation behavior;
- scope-relative meaning preservation and stable second reconstruction;
- conservative analyzer termination and residual representation;
- erased versus generic execution, including deliberately missed recognition.

The hypothesis is that erasure recognition can remain downstream and affect only
optimization. Confirm or refute it through these experiments. Do not compromise
the core relational evaluator to make this optional representation work.

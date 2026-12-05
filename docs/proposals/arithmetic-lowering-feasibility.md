# Arithmetic lowering: algebraic kernels and symbolic expressions

Status: nonnormative feasibility investigation, 2026-12-01. This is an
implementation proposal, not a change to the family specification or a roadmap
commitment. No arithmetic backend or optimizer was implemented for this report.
Examples below are mathematical or schematic; quotation syntax is not selected.

## Assessment

Compiling designated relational arithmetic to machine arithmetic is feasible.
Automatically recognizing arbitrary equivalent relational programs is a much
harder problem. Group theory helps characterize reversible subfamilies, but
Boolean circuit synthesis, word-level algebra, instruction selection and checked
rewriting are the more directly applicable tools. Explicit symbolic arithmetic
expressions are the easiest entry point because they retain operator intent.
A useful design can support both a public relational meaning and an inspectable
arithmetic expression layer without making the general solver rediscover addition.

The bit-level parts of this assessment investigate the optional
[sparse binary representation](sparse-binary-numbers.md), rather than prescribe
the public representation of the [symbolic numeric layer](../spec/numeric-symbolic-layer.md). Bit presence is represented
by successful identity lookup, zero by proved absence. Unresolved lookup is not
zero. Finite words can use packed storage internally while preserving this view.

## Which algebra are we compiling?

There are several different structures; they should not be called one group of
bit permutations. The following distinctions are mathematical observations about
fixed-width words, not claims that the prototype implements these structures.

- Wire permutations only rearrange positions. They preserve the number of set
  bits, so cannot express increment: `0000` becomes `0001`. Permuting positions
  alone is not a complete arithmetic kernel.
- Arbitrary permutations of all `2^w` word states are reversible functions.
  Increment modulo `2^w` and addition of a fixed constant are such permutations.
- Binary addition `(a,b) -> a+b mod 2^w` loses information and is not a permutation
  of its input space. The lifted operation `(a,b) -> (a,a+b mod 2^w)` is reversible.
- Fixed-width words under XOR form the vector space over the two-element field.
  This is different from the cyclic group under addition modulo `2^w`: carry
  makes ordinary addition nonlinear with respect to XOR coordinates.
- Multiplication modulo `2^w` forms part of a ring, not a group on all words.
  Multiplication by an odd constant is reversible; multiplication by an even
  constant is not. For example, multiplying by two maps both zero and `2^(w-1)`
  to zero modulo `2^w`.

A reversible gate kernel therefore needs retained inputs or auxiliary bits to
represent ordinary many-to-one arithmetic. Toffoli's foundational work provides
invertible primitives and an explicit connection to conventional computation;
it is relevant to converse-oriented programming, but does not make arbitrary
relation inversion cheap. [Toffoli, Reversible Computing (1980)](https://cqi.inf.usi.ch/qic/80_Toffoli.pdf)

There is no evident need for an "orthogonal" basis in the linear-algebra sense.
A *functionally complete* kernel is what a general circuit representation needs.
AND plus inversion, with constants and wiring/fan-out, suffices for Boolean
functions. A practical word-level IR should retain addition, multiplication,
shifts, extraction and comparisons too; reducing everything to gates prematurely
can hide exactly the machine operation we want to recognize. A generating set
or complete gate basis supplies expressibility, not a compact canonical form, an
efficient decomposition, or an algorithm recognizing arithmetic intent.

## Applicable techniques

| Technique | What it contributes | Limit for this project |
| --- | --- | --- |
| Known-definition specialization | Replace recognized arithmetic definitions under proved representation/domain conditions | Recognizes a supported library family, not all equivalent programs |
| Boolean circuits / AIGs | Compact finite-width computation, local optimization and equivalence checking | Good gates do not automatically reconstruct a native multiply instruction |
| Word-level rewriting | Preserve arithmetic operations and simplify with width-aware laws | Needs explicit overflow, failure and domain side conditions |
| Equality saturation | Explore multiple equivalent expressions and extract by a target cost model | Must be bounded; arbitrary saturation need not finish |
| SAT/SMT translation validation | Check a candidate lowering against a finite-width reference | Solver timeout is unknown; multiplication and large circuits can be expensive |
| Superoptimization | Search for instruction sequences implementing a specification | Useful optional optimization, expensive as a general compilation requirement |

ABC demonstrates scalable synthesis and formal verification using And-Inverter
Graphs, including the relationship between synthesis and equivalence checking.
This supports investigating a small circuit backend, not a claim that ABC can
already consume Exfol or infer its arithmetic abstraction.
[Brayton and Mishchenko, ABC (2010)](https://people.eecs.berkeley.edu/~alanmi/publications/2010/cav10_abc.pdf)

The `egg` work provides extensible equality saturation and domain analyses. For
Exfol, use a finite node/iteration/time budget and retain the original expression
if optimization stops; termination cannot depend on reaching saturation.
[Willsey et al., egg (POPL 2021)](https://arxiv.org/abs/2004.03082)

Denali is an early example of theorem-prover-directed machine-code synthesis.
Its goal-directed search is a closer match to instruction discovery than a
universal group decomposition. [Joshi, Nelson and Randall, Denali (2002)](https://people.csail.mit.edu/randall/papers/abstracts/denali.html)

## Bit-domain restriction and separate range validation

`Word32` restricts the permitted bit-position arguments to 0 through 31. The
precondition is on the bit lookup's parameter; it is not a whole-number assertion
that the supplied relation had no higher set bits. Applying it to an exact
natural sum, `Word32(plus(a,b))`, exposes the low 32 bits. It does not reject the
sum merely because higher positions are set. For concrete natural numbers this
has the numeric effect of reduction modulo `2^32`.

These three operations remain distinct:

1. Exact natural addition, possibly returning a larger number.
2. Bit-domain restriction, such as `Word32`, exposing only the selected positions.
3. A separate range-validation contract, rejecting an exact result with higher
   set bits. No name for this operation is selected by the report.

Addition followed by `Word32` can lower to modular machine addition when its
other representation and constraint conditions are established. A separately
requested checked addition needs overflow detection and branch failure. Exact
addition needs a sufficiently wide result or arbitrary-precision fallback.
The compiler must not infer a checked-overflow obligation from `Word32` itself.
SMT-LIB specifies fixed-width operations and integer conversions explicitly,
providing a useful formal vocabulary for a validator rather than an obligation
to adopt SMT-LIB as source syntax.
[SMT-LIB FixedSizeBitVectors](https://smt-lib.org/theories-FixedSizeBitVectors.shtml)

LLVM's `add`/`mul` and overflow-related forms offer implementation targets, but
its no-wrap flags are not a substitute for Exfol failure semantics: violating a
no-wrap promise can produce poison. A backend must prove the promise or generate
an explicit check. [LLVM Language Reference](https://llvm.org/docs/LangRef.html#add-instruction)

## Explicit arithmetic expressions

The user's alternative, schematically `mathToWord32(quote(5 + 6 * 3))`, is the
lowest-risk initial route. The expression is ordinary inspectable data; an
interpreter relation supplies arithmetic meaning, while an evaluator/backend
chooses reduction or native compilation. No particular quote spelling is proposed.
The reference interpreter should remain expressible in Exfol; native host
arithmetic is a replaceable accelerator, not the sole definition of numeric
meaning. That preserves the route to self-hosting and an independent reference
against which a backend can be checked.

The interpretation must specify where width applies:

- Evaluate exactly, then restrict the final bit domain as `Word32` does.
- Perform each operation modulo `2^32` where the arithmetic laws justify it.
- Explicitly request separate range validation at the end or at each intermediate
  operation, introducing checked-overflow behavior.

These differ. At width eight, `(200 + 100) - 100` has exact final result 200,
but checked intermediate addition fails. Modular evaluation also produces 200.
For polynomial expressions, reduction modulo `2^w` commutes with addition,
subtraction and multiplication, so low-bit evaluation can often be pushed inward.
That does not retain the evidence needed for a separately requested exact range check: `200+100`
and 44 have identical low eight bits but only the latter is in range. Division,
ordering and other observations do not inherit the same polynomial rewrite laws.
If subtraction is partial natural subtraction, its domain must also be preserved.

This makes symbolic arithmetic easier to compile, not automatically easier to
solve backward. An unknown argument must retain a constraint rather than receive
an arbitrary machine value. A concrete forward implementation and a relational
inverse-solving rule are separate assets.

Algebraic equivalence must also stay separate from literal equality. An optimizer
may establish that two expressions have equal results under a selected arithmetic
interpretation; it must not replace the observable quoted source value so that
previously unequal expression data become literally equal. Preserve the source
expression or a faithful reconstruction alongside its compiled implementation.
Where relational outputs are materialized, preserve their meaning, complete
alternatives, scopes, correlations and inspection round trip.

## Feasibility tiers

1. **High confidence:** compile explicitly tagged modular arithmetic expressions;
   pack known finite-word relations; specialize known full-adder/fold definitions.
   Requires a small semantic model and reference tests, not a new theorem prover.
2. **Feasible with bounded engineering:** recognize supported circuit patterns,
   optimize straight-line finite-width code, and validate individual replacements.
   Require termination budgets and unoptimized fallbacks.
3. **Research project:** recover arithmetic intent from substantially different
   symbolic relation definitions, synthesize machine sequences automatically, or
   prove generic-width identities for recursive sparse encodings.
4. **No general complete procedure promised:** decide equivalence or execution of
   arbitrary higher-order recursive interpreted programs. Unresolved work remains
   legitimate; optimization must never weaken mandatory analyzer termination.

For fixed finite widths, exhaustive truth-table comparison is decidable but the
input space is exponential. Two Word32 inputs already give `2^64` pairs. Circuit
representations avoid materializing that table; they do not remove worst-case
search costs. A proved fixed-width correspondence also does not by itself prove a
single theorem for every width.

Translation validation is an appropriate trust pattern: search may be heuristic,
but accept a transformation only with sufficient checked evidence. Alive2 is a
concrete example for LLVM, with explicitly bounded guarantees; integrating it
would not automatically verify Exfol's source-to-IR translation.
[Lopes et al., Alive2 (PLDI 2021)](https://web.ist.utl.pt/nuno.lopes/pubs/alive2-pldi21.pdf)

Small independent exhaustive checks performed during this investigation at
widths one through four confirmed the expected output cardinalities for ordinary
and reversible lifted addition, and that the bijective constant multipliers were
exactly the odd constants. These checks are sanity checks, not proofs for all
widths or tests of an Exfol implementation.

## Recommended small experiment

Use widths one through eight, retaining three implementations: direct relational
reference, tagged arithmetic expression interpretation, and packed/native lowering.
Start with full-adder, addition, and constant shifts; add multiplication afterward.

Exhaustively compare every operand pair for each small width, reporting specific
counterexamples. Test exact, checked and modular results separately; include
empty/zero values, maximal values, overflow, malformed encodings, and symbolic
operands. Compare failures as well as successful values. Check reconstruction and
literal inspection stability rather than just numeric output.

First recognize exact resolved definitions or explicit arithmetic tags. Then try
one bounded circuit-recovery experiment: deliberately rewrite the full-adder
using an alternative Boolean basis and measure whether a recognizer/validator can
recover the same native addition. Record compilation time, proof time, residual
size, code size and execution time. Failure of this recovery should select the
correct slower implementation, not reject a valid program.

Keep inverse-solving experiments separate: known result plus one unknown input,
ambiguous modular multiplication, and relation-valued symbolic remainders. Never
replace the entire solution space by a satisfying witness or a minimal relation.
This would establish whether relational definitions and symbolic arithmetic are
useful complementary layers before committing to automatic general recognition.

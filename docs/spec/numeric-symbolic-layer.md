# Symbolic numeric values and representation views

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Scope

The numeric layer exposes inspectable symbolic values and arithmetic expressions,
with explicit interpretations and relations connecting them to other numeric
representations. The family does not mandate sparse binary, Peano constructors,
register-machine state, packed words or a particular arithmetic algorithm as the
public definition of every numeric value.

This changes the earlier encoding direction: sparse binary is retained as a
[representation proposal](../proposals/sparse-binary-numbers.md), not a requirement.
The prototype's existing primitive integers remain its implementation contract;
this specification does not claim migration is implemented.

## Values, expressions and interpretation

A symbolic numeral denotes a number under a specified numeric interpretation.
An arithmetic expression is inspectable data describing operations and operands.
Quotation uses the [common expression protocol](symbolic-expressions.md); concrete
arithmetic protocol keys and node interfaces remain prelude specification work. Operator characters
such as `+` and `*` are not added to the source grammar by this document.
Neither category requires a new primitive numeric value kind; the symbolic layer
must remain compatible with relational and nominal construction.

An interpretation declares its mathematical domain and operation meanings,
including partial operations and width policies. Natural addition, integer
addition, modular arithmetic and checked finite arithmetic must not be silently
interchanged. Constructing an expression does not automatically execute it.
Interpreter relations describe its meaning; evaluators decide which reductions
to perform under their declared policies.

Literal equality of expression data is distinct from equality of interpreted
numeric results. A numeric interpretation may establish that expressions have
the same result without making their quoted source representations identical.
Canonical symbolic numerals and quoted arithmetic expressions must not be
conflated. A numeric representation alone cannot recover which of several
meaning-equivalent source expressions produced it.

## Representation-specific arithmetic interpretations

Arithmetic operations are monomorphic in their declared representation, following
the OCaml-style separation of operation families rather than an implicitly
overloaded arithmetic operator. This does not introduce a conventional static
type system: an interpreter selects an explicit numeric domain, representation
and its operation relations. The solver checks the resulting relational
requirements under the ordinary constraint rules.

A symbolic arithmetic interpreter is supplied with that interpretation and calls
its corresponding operators. It can interpret an addition node using fixed-width
integer addition, arbitrary-precision natural addition or a selected floating-point
operation. Arithmetic source syntax need not itself choose these operators through
implicit coercion or overload resolution. Exact library names remain unspecified.

The result is ordinary inspectable representation data. For example, a natural
interpretation may return a Peano encoding, while a finite-word or floating-point
interpretation may return a sparse bit relation. No hidden universal symbolic
numeral is required underneath every concrete result. The symbolic layer describes
the expression and its interpretation; it does not conceal the selected output
representation. Conversion back to symbolic form is an explicit correspondence,
not an automatic erasure of that representation.

Literal equality can distinguish different encodings or different expression
syntax. Cross-representation numeric equality requires a declared interpretation
or conversion and may remain unresolved. Inspection of a concrete result must
reconstruct that representation rather than substitute a different encoding merely
because it denotes the same mathematical number. Large representations may use
compact reusable expressions under the general inspection contract.

For floating point, the interpretation must identify format, rounding, exceptional
values and operations. Real-number algebraic laws do not automatically apply;
reassociation or fused operations must not silently change the selected rounding
semantics. The same expression may legitimately yield different represented
results under different interpretations.

## Correspondence relations

A representation view is an ordinary relation connecting symbolic numeric values
to values in a declared representation family. A system may provide several views,
for example Peano and binary, alongside representations closer to machine execution.
The representation and its interpretation must be stated, not inferred from
arbitrary user-constructed data without validation.

For a view `Encode` and its converse `Decode`, the required correspondence on
supported valid values is schematically:

```text
Decode(Encode(n)) preserves the numeric meaning of n
Encode(Decode(r)) preserves the represented numeric meaning of r
```

These are semantic laws, not source syntax or a demand to enumerate every converse
answer. A view may specify a canonical encoding and decoding; then these laws
specialize to inverse laws up to that representation's canonicalization. If a view
admits several encodings of one number, retain that multiplicity or explicitly
select a canonical representative. Do not claim literal inverse laws for a
many-to-one interpretation.

A finite, determined representation may be traversed to construct a canonical
symbolic numeral. A partially determined representation instead retains its joint
constraints or a symbolic decoding request. Invalid representations must not be
accepted as certified numeric values. Unsupported proofs remain unresolved under
the solver contract. Matching a few observations is not proof of a whole numeric
correspondence.

Converse supplies a mathematical inverse relation, not automatically an efficient
reverse algorithm. Native forward execution does not imply complete inverse
solving. Representation conversions must preserve variable sharing, nominal
identities and the meaning of unresolved restrictions.

## Domain restriction versus faithful conversion

A width-limited bit view may restrict lookup parameters to selected positions.
The proposed `Word32` bit-domain operation exposes positions 0 through 31; it does
not assert that the original value had no higher set bits. For concrete naturals,
its numeric effect is reduction modulo `2^32`. It is not faithful inversion of an
unbounded value: decoding its result cannot recover discarded high bits.

A separate range-validation contract can require that a value already fits within
a width. Such a contract may fail when a domain restriction succeeds. Representation
APIs must state whether they preserve numeric meaning, apply a specified projection,
or impose a validation requirement. This document keeps the `Word32` naming intent
but does not require every implementation to use a bit-map numeric foundation.

## Arithmetic implementations and acceleration

Arithmetic relations may be implemented through representation views, bit-level
adders, symbolic register-machine instruction sequences, algebraic rewriting or
other explicit interpreter relations. These are implementation alternatives, not
required normal forms. They must implement the declared operation and preserve
failure, alternatives and constraints where those are observable.

For a fixed width such as 32 bits, an addition relation can explicitly connect
constant adjacent positions and carry values in a finite unrolled circuit. The
operation itself needs no induction or general index-successor relation. A generator
for arbitrary widths may separately use induction. Finite circuits still need
bounded reasoning and may be expensive to solve backward.

A host compiler may recognize known definitions or expression forms and lower
them to native arithmetic. The lowered computation must preserve the specified
interpretation, including overflow and partial-operation domains. A native
implementation is a replaceable accelerator, not the sole unexplained meaning
of the operation. Source expressions and public views remain reconstructible;
compilation must not erase distinctions observable through literal inspection.

The core's mandatory reasoning still terminates. An unsupported arithmetic query
may remain symbolic. No representation choice promises general arithmetic theorem
proving, complete normalization or complete relation synthesis. Implementations
must give their supported rules soundness and termination arguments.

## Direction for future arithmetic implementation

This is directional guidance for later arithmetic work, not an implemented
capability or an additional parity requirement. Prioritize the selected Next migration and capability acceptance before expanding symbolic algebra; Original parity is no longer a target.

Distinguish reversing a concrete association from solving an arithmetic equation.
If `sixTimesSeven` is expression data describing multiplication of six and seven,
the association `sixTimesSeven => 42` has the direct converse
`42 => sixTimesSeven`. Reversing that association does not require reconstructing
an expression from its interpreted result. A forward lookup returning only `42`
can nevertheless lose the identity of its input; a many-to-one interpretation
has a family of preimages rather than a unique inverse.

With unknown operands, retain the inverse problem as a joint constrained symbolic
space rather than enumerate all solutions or select a witness. For example,
solving an interpretation of `mult(?x, ?y)` against `42` may preserve that equation
until further refinements or an arithmetic specialist can reduce it. Here `mult`
constructs expression data; it is not itself the numeric interpretation.

The same approach applies to conversions. Schematically, a reverse floating-point
conversion may retain `?source : eq(toFloat(source), targetFloat)`, with the
conversion's source domain, target format, rounding and exceptional-value policy
specified. This is explanatory notation, not a new library API. Retain all
permitted preimages and their correlations; do not assume exact conversion or
silently choose a representative.

Prefer implementing faithful, reconstructible residual arithmetic and conversion
constraints alongside supported forward reductions before requiring complete
reverse algorithms. Such residuals preserve unresolved obligations: constructing
one proves neither that a solution exists nor that none exists. Specialists may
narrow the space monotonically, while the mandatory core reasoning terminates.
Concrete symbolic results, successful constrained solution spaces and pending
interpretation requests must retain their existing semantic distinctions.

## Quoted arithmetic requests

Follow the [explicit staging contract](symbolic-expressions.md): raw names and numeric literals remain syntax. A request such as `'($(Math.add) $(3) $(5))` embeds the operation value and operands explicitly. Aliases of a shared nominal operation tag match equally; independently allocated tags do not. Quotation does not execute application or resolve raw names. Arithmetic interpretation and inverse solving belong to the selected specialist, not quotation matching.

## Remaining numeric specification work

Select constructor protocols, literal elaborations, the initial arithmetic domains
and operation relations, and explicit view APIs. Compare concrete execution and
symbolic refinement before committing to public canonical forms. Representation
experiments belong in implementation proposals; the standard currently fixes
meaning-preservation and observation obligations rather than those exact encodings.

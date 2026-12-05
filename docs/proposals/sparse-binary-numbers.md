# Sparse binary numeric representation proposal

This is a candidate numeric view or implementation representation, not the
required public encoding of the language family. The
[symbolic numeric layer](../spec/numeric-symbolic-layer.md) defines the shared
contract without selecting binary, Peano or a machine representation.

## Candidate relational encoding

In this candidate, a natural number is represented by a finite restricted identity relation on its
set-bit positions. Each position is itself represented as a natural number using
the same encoding. A zero bit is absence of an association, not a returned false
value. Empty choice `{}` therefore represents zero.

Write `B(n)` for the encoding, using mathematical natural numbers only to define
its interpretation:

```text
B(0) = {}
B(n) = { B(k) => B(k) | bit k of n is 1 }
```

The braces with a vertical bar above are mathematical set-builder notation, not
an additional source grammar. An explicit binary-view interpreter could map symbolic numeric values to these
relations. Numeric literals are not required to elaborate directly to this encoding.
Storage may be specialized while preserving the chosen view's public interface.

Examples using explanatory numeric names are:

```text
0 = {}
1 = { 0 => 0 }
2 = { 1 => 1 }
3 = { 0 => 0; 1 => 1 }
4 = { 2 => 2 }
5 = { 0 => 0; 2 => 2 }
```

These equations explain literal meaning, not source binders with numeric names.
The fully expanded encoding of 2 is finite:

```text
{ { {} => {} } => { {} => {} } }
```

Every set-bit index `k` of a positive natural `n` satisfies `k < n`. The definition
therefore descends strictly in the mathematical natural and terminates. In
particular, 2 refers to position 1, which refers to position 0, which is empty.
No primitive symbol for 2, numeric array length or self-selector is required.
Shared substructure may be retained without changing this finite meaning.

## Observation and constraints

Applying the number relation to an encoded position succeeds with that same
position exactly when the bit is set. Proved absence means a zero bit. An
unresolved lookup is an unknown bit and must not be treated as zero.

Natural-number recognition can be specified structurally: finite restricted
identity relations whose keys recursively satisfy this definition. This would define
a prelude view family, not a new primitive value kind. A relation not established to
satisfy that structure is not automatically a natural merely because it can be
queried at some bit positions.

`Word32` restricts bit-position parameters to indices 0 through 31, so lookups
outside that domain fail. Missing positions within it mean zero; explicit
zero-valued bit associations are not needed. Applying `Word32` to a number relation
restricts its exposed bit domain rather than asserting that the original relation
had no higher set bits. For concrete naturals this retains the low 32 bits.
A contract that instead proves the original number fits that width and rejects
higher set bits would be a separate operation; its name is not selected here.

Arithmetic relations, the public naming of numeric selectors and literal
elaboration machinery remain prelude specification work. Inspectability, scoped
reconstruction and canonical literal equality apply to the relational encoding;
implementations must not require expansion of a large machine-word lookup table.
Signed integer encodings and complement interfaces remain separate proposal
questions; this candidate does not select their standard forms.

## Validation and representation review

Sparse binary is one candidate to compare, not a public encoding commitment. Successor and predecessor
are early validation cases: their induction schemes must account for number-valued
bit positions as well as carry or borrow propagation. Exercise both concrete
execution and symbolic refinement, preserving unresolved work without claiming
unsupported proofs. Signed arithmetic must not blindly enumerate an infinite
set of one bits; its complement representation needs a terminating interpretation
where reduction is justified.

If those definitions become disproportionately difficult, or produce symbolic
constraints that the intended solver cannot handle usefully, revisit the chosen view or execution representation. The public symbolic layer
already permits numeric expressions, with
natural numbers and operations described as inspectable expression data and
interpreted by selected arithmetic relations/evaluation policies. They can also
coexist with binary as an intermediate form. A symbolic representation does not
automatically solve arithmetic: its equality, reduction laws, reconstruction and
termination obligations still need specification.

Compare alternatives by clarity of definitions, useful forward and backward
reasoning, manageable residuals, inspectability and reconstruction, not only packed
runtime speed. No automatic switch or new normalization equations are implied.
Changing the public representation must be explicit because literal comparison
and inspection can observe it; it is not merely a runtime storage optimization.

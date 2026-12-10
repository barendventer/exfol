# Unicode characters and strings initial draft

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Scope and status

This is an initial string section for the language family, based on the agreed
Unicode-scalar character model. It specifies textual meaning and proposed basic
observations without selecting a relational sequence encoding, numeric character
representation, UTF storage format or complete prelude API. Those choices may
follow the numeric and product libraries; they need not delay arithmetic examples.
The prototype's primitive text representation is not replaced by this draft.

## Characters and textual meaning

A character denotes one Unicode scalar value: a code point from U+0000 through
U+10FFFF excluding the surrogate range U+D800 through U+DFFF. Assigned-character
status is not a prerequisite for being a scalar. A byte, UTF code unit, grapheme
cluster and scalar are different concepts; no fixed byte width per character is
assumed. [Unicode Glossary](https://www.unicode.org/glossary/#unicode_scalar_value)

A string's textual interpretation is a finite ordered sequence of scalar values.
An empty string has zero scalars and is a successful value, not failed evaluation.
This does not require a new primitive string value kind. The prelude may describe
characters and strings through existing relational and symbolic constructions.
It must expose faithful, inspectable views without hiding an unexplained host-only
character or string abstraction.

A character's numeric view denotes its scalar number under an explicit numeric
representation. Scalar validation is different from reducing a number to a fixed
bit width: masking alone cannot enforce the upper bound or exclude surrogates.
The final relation names, selected representation and literal elaboration are open.

## String literals and labels

Double-quoted literals and escapes follow the [lexical grammar](grammar.md).
Escapes denote scalars, not raw encoded bytes. For example, `"A"` and `"\u{41}"`
have the same scalar sequence. Raw surrogate values and invalid scalar escapes
are invalid source, not values silently repaired by replacement characters.
No separate single-quoted character literal is introduced; `'(...)` is quotation.

Strings remain structural textual labels. Equal spelling after escape decoding
provides textual agreement; it does not allocate a fresh nominal identity.
Fresh symbol construction and module bindings remain separate mechanisms.
The exact elaboration of a string literal into ordinary representation values
must be fixed by the chosen prelude, preserving this textual interpretation.

## Proposed equality and basic operations

The proposed default textual equality is exact scalar-sequence equality, including
order and multiplicity. It performs no implicit case folding, locale-sensitive
comparison or Unicode normalization. Thus `"\u{E9}"` and `"e\u{301}"` are different
scalar sequences even though Unicode normalization can relate them. Normalized
comparison is a separately named interpretation or operation, not a rewrite of
literal expression data. [Unicode Normalization Forms](https://www.unicode.org/reports/tr15/)

Literal representation equality remains the language's general literal equality.
If the library exposes multiple representations of the same text, their textual
comparison or conversion need not be their literal equality. Canonical literal
elaboration and inspection must be specified consistently; host encoding must not
silently decide which representation is publicly equal to another.

The proposed minimum scalar-sequence interface comprises empty construction,
concatenation, scalar enumeration, scalar count and lookup of a scalar at a
position. Proposed positions are zero-based natural numbers. Out-of-range lookup
has no output; an unknown position remains constrained or unresolved rather than
being declared out of range without proof. Position/count numeric representations
are supplied by the appropriate numeric interpretation, not assumed host integers.
Names, product/sequence encoding and the precise required API remain open.

Byte count, UTF code-unit count and scalar count must not be conflated. User-facing
character movement may require grapheme segmentation rather than scalar lookup.
Grapheme operations, when provided, must identify their Unicode data version and
any tailoring; they are not primitive scalar indexing. [Unicode Text Segmentation](https://www.unicode.org/reports/tr29/)

## Encodings and external input

UTF encoding/decoding is an explicit relation between text and an encoded sequence.
UTF-8 or UTF-16 storage does not change the public scalar sequence. An operation
must state its policy for malformed input. A strict decoder, replacement decoder
and byte-preserving representation are different operations; none is selected as
an implicit universal policy by this draft.

External byte sequences can be represented without asserting they are valid
strings. An invalid or unresolved decoding must not be promoted to a certified
scalar sequence merely to fit a host string API. Runtime I/O is governed by the
separate effects protocol, not by construction of a string value.

## Representation, solving and inspection

Relational views may use scalar sequences, index maps, inductive structure or
another declared encoding. Packed storage is an implementation optimization only
if it preserves those views. The public view must define sequence extent so that
an absent position does not silently remove a required character or lose ordering.
No particular choice is made here between index maps and inductive sequences.

Relations such as concatenation can be conversed and constrained under ordinary
language rules. This does not promise complete string-equation solving or automatic
enumeration of all factorizations of unknown strings. Incomplete reasoning retains
joint restrictions and reusable symbolic work; absence of a found match is not
proof of failure.

Inspection and reconstruction preserve scalar content, chosen public representation,
sharing and constraints. Printing may choose escapes for readability, but cannot
silently normalize, case-fold, replace invalid data or change a nominal value into
a textual label. Stored bytes are not the sole specification of text meaning.

## Deferred work

Before implementation, select character and sequence constructors, literal
elaboration and the exact minimum operation names. Confirm the proposed textual
equality/indexing defaults. Version-sensitive Unicode operations such as case
mapping, normalization, collation and segmentation need explicit library contracts
and data-version declarations; this draft does not require their immediate
implementation or fix a family-wide Unicode data release.

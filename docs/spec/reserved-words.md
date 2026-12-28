# Reserved words and punctuation

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

This is the authoritative reserved-word list for the language-family grammar.
It is separate from the prototype parser's keyword set. Reserved words cannot be
ordinary identifiers, qualified-name components, binder names or parameter names
following `?`. They are case-sensitive, lowercase, whole-word tokens: `freshly`
is an identifier; `fresh` is not. No escaped-identifier syntax is specified yet.

## Selected redesign

`any`, `all` and `from` are selected expression forms; `from` supplies a cloud, not a constraint block. `as` is selected for identity-preserving aliasing; its precise lexical treatment remains to be formalized. `fresh` is reserved pending module work. The old `collect` form and proposed `match` spelling are superseded; their eventual reservation status is not decided here. `anything` and `infallible` remain reserved without semantics. Retire expression `...`; declaration spread migration remains open. The tables below describe the pre-migration grammar, not the target keyword contract.

## Legacy active keywords

| Word | Meaning |
| --- | --- |
| `namespace` | Introduce a named lexical namespace |
| `module` | Construct a named module body with a bounded logical context |
| `import` | Seal/instantiate a module target in an enclosing module context |
| `fresh` | Select generative instantiation in `import fresh target` |
| `new` | Construct a fresh nominal symbol value |
| `free` | Construct a fresh anonymous logical variable in a module context |
| `not` | Complement a constraint |
| `let` | Introduce sequential nonrecursive local declarations |
| `in` | Separate local declarations from their expression body |
| `collect` | Introduce a quantified cloud comprehension |
| `from` | Separate its head from the scoped constraint body |

For example:

```text
Items = import Structures.List(Word32);
FreshItems = import fresh Structures.List(Word32);
tag = new;
```

`fresh` is not a standalone expression. It modifies import's nominal identity
policy; it is not an alias for `new`. Ordinary and generative imports both
freshen retained logical variables, while only generative imports replace the
module's owned nominal identities.

## Reserved for future specification

| Word | Intended area | Current status |
| --- | --- | --- |
| `this` | Possible explicit self reference | No evaluation meaning; open recursion remains deferred |
| `any` | Expose individual alternatives from a cloud | Selected for the upcoming redesign; replaces the proposed `match` spelling |
| `all` | Collect alternatives as a cloud | Selected for the upcoming redesign; replaces the proposed unary `collect` spelling |
| `match` | Held spelling | Reserved; no new meaning selected |
| `anything` | Held spelling | Reserved; no meaning selected |
| `infallible` | Held spelling | Reserved; no meaning selected |

`collect` remains reserved, with its current comprehension syntax listed above;
its treatment in the redesigned grammar is not specified by this naming decision.
These reservations describe the target specification. The current prototype's
parser and examples retain their existing keyword set until the coordinated
syntax migration; in particular existing ordinary bindings named `all` have not
yet been migrated.

Reserving a spelling does not add its proposed feature or imply that it must be
implemented. In particular, ordinary local module references do not use `this`.

## Ordinary names

`then`, `else`, `if`, `unless`, `choose` and `reduce` are not reserved. Where
provided, combinators and evaluation-request builders are prelude bindings.
`choose` has no special source meaning; precipitation is prefix `...`.
`as` and `static` are also ordinary names: import results use ordinary binders,
and a namespace's static status follows its enclosing context.

This list is explicit rather than inferred from examples. New language forms
must update it and the [grammar](grammar.md) together. Tooling annotations use `@qualified.name(arguments)`; see [annotations](annotations.md). Quotation and interpolation add punctuation rather than keywords.

## Punctuation

The current tokens are:

```text
(  )  [  ]  {  }  ,  ;  .  ...  =>  :  ?  @  =  '  $  ~
```

`...` and `=>` are single tokens. Maximal matching distinguishes precipitation from
qualified-name dots. `?` must be adjacent to its parameter identifier; `...` must
be adjacent to its operand. `=` introduces binders, `=>` constructs associations,
and `:` attaches a constraint. Neither `:=` nor `==` is currently a token.
Double quotes delimit [Unicode string literals](strings.md); backslash introduces their escapes.
`#` begins a line comment outside strings. A leading minus belongs to a numeric
literal; it does not yet introduce an arithmetic-operator grammar.

Quotation is `'(...)`; value interpolation is `$(...)` and expression-tree
splicing is `~(...)` within quotation. Their pattern forms introduce distinct
value and subtree holes under the [quotation rules](symbolic-expressions.md). A lone quote
before a name does not introduce an atomic symbol. These tokens inside a string
literal remain string content rather than quotation or interpolation syntax.

"Cloud" and "precipitation" are documentation terms, not reserved words. Clouds are the language-level collection abstraction; their mathematical foundations remain open. Legacy precipitation exposes members as result alternatives without
prescribing a range, enumeration order or storage representation.

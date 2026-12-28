# Expression grammar and lexical rules

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

This is the language-family grammar for expressions, namespaces, module bodies,
imports and binders. It is a specification, not the implemented prototype parser.
Parameter introduction and lexical captures follow [the binding rules](bindings-and-captures.md). Project-manifest spelling remains open.
Quotation and interpolation are specified in [symbolic expressions](symbolic-expressions.md). The selected redesign removes parenthesized products and retains complete bracket products. The legacy productions below are retained only as migration reference.
See [declarations and imports](declaration-syntax.md) for their interpretation.

## Tokenization

Whitespace separates tokens where necessary and otherwise has no significance.
In particular, `f(x)` and `f (x)` have the same token sequence. Whitespace inside
strings is data. Comments start with `#` and continue to the end of the line.

Identifiers provisionally use ASCII letters and underscores initially, followed
by ASCII letters, digits or underscores. This preserves a simple lexical starting
point without deciding whether a later revision admits Unicode identifiers.
Keywords are recognized only as complete identifiers: `notable` is an identifier.
Adjacent tokens use maximal matching: `...` and `=>` are single tokens.

## Selected grammar migration (authoritative direction)

Retain `=>`; use `any` and `all` with optional `from` supplying an ordinary cloud, and `expression as name` for identity-preserving aliasing. Parentheses group expressions; `()`, `(x,)` and comma-separated parenthesized products are removed. Brackets elaborate as specified in [application and construction](application-and-construction.md). Retire expression precipitation `...` and constraint-block `collect`; declaration spread migration and precise precedence/binder productions remain to be formalized. Do not infer target grammar from the legacy BNF.

## Legacy grammar reference (not target acceptance)

The upcoming redesign selects `any`/`all`, non-strict application and noncallable
clouds. Its coordinated grammar migration is pending; the productions below
continue to describe the current syntax. `any`, `all`, `match`, `anything` and
`infallible` are held by the target reserved-word list without parser forms here;
`collect` remains reserved with its current comprehension form.

The authoritative [reserved-word list](reserved-words.md) distinguishes active
keywords from words held for future syntax. The active keywords are `namespace`,
`module`, `import`, `fresh`, `new`, `free`, `not`, `let`, `in`, `collect` and `from`; `this` is reserved without
a production in this grammar.

The punctuation tokens are `(`, `)`, `[`, `]`, `{`, `}`, `,`, `;`, `.`, `...`, `=>`, `:`,
`?`, `@`, `=`, `'`, `$` and `~`. A single dot separates qualified name components; three dots denote
selection. `?` must be adjacent to its following identifier. It is not part of
an ordinary identifier. Signs in numeric literals are not arithmetic operators.

`then`, `else`, `choose`, `if`, `unless` and `reduce` are not reserved by this
expression grammar. Prelude names and prototype keywords must not silently add
to the family grammar's reserved set. `as` is not reserved; imports use ordinary
binders. No separate `static` keyword is introduced: enclosing context determines
whether a namespace is static.

## Lexical productions

The following productions describe token spelling. Juxtaposition here means
character concatenation; it does not permit whitespace within a token.

```bnf
<identifier> ::= <initial> <identifier-tail>
<identifier-tail> ::= ε | <continuation> <identifier-tail>
<initial> ::= <letter> | "_"
<continuation> ::= <initial> | <digit>
<letter> ::= "A" | … | "Z" | "a" | … | "z"
<digit> ::= "0" | "1" | "2" | "3" | "4"
          | "5" | "6" | "7" | "8" | "9"

<variable> ::= "?" <identifier>
<name> ::= <identifier> | <name> "." <identifier>

<numeric-literal> ::= <digits> | "-" <digits>
<digits> ::= <digit> | <digit> <digits>

<string-literal> ::= '"' <string-characters> '"'
<string-characters> ::= ε | <string-character> <string-characters>
<string-character> ::= <unescaped-character> | "\\" <escape>
<escape> ::= '"' | "\\" | "n" | "r" | "t"
           | "u" "{" <hex-digits> "}"
<hex-digits> ::= <hex-digit> | <hex-digit> <hex-digits>
<hex-digit> ::= <digit> | "A" | … | "F" | "a" | … | "f"
```

The ellipses between quoted letters abbreviate finite character ranges; they are
not the source selection token. `ε` denotes the empty string. Keywords are
excluded from `<identifier>`. An unescaped string character is a Unicode scalar
other than double quote, backslash, carriage return or line feed. Unicode escapes
must contain one to six hexadecimal digits and denote a Unicode scalar, excluding
surrogates. Literals denote opaque atoms, distinct from modules and relations;
their numeric interpretations follow the symbolic numeric contract. Literal
syntax does not implicitly supply an arithmetic interface or module entries.

## Legacy expression productions (migration reference)

Here juxtaposition denotes consecutive tokens, allowing intervening whitespace
or comments. `<identifier>`, `<numeric-literal>` and `<string-literal>` are tokens
recognized by the lexical rules. Qualified names use punctuation between tokens;
variable spelling additionally obeys the adjacency rule above.

```bnf
<expression> ::= <association>
               | <expression> ":" <association>

<association> ::= <complement>
                | <complement> "=>" <association>

<complement> ::= <application>
               | "not" <complement>
               | <import-expression>

<application> ::= <precipitation>
                | <application> <precipitation>

<precipitation> ::= <atom>
              | "..." <precipitation>

<atom> ::= <name>
         | <variable>
         | <literal>
         | "new"
         | "free"
         | <cloud>
         | <parenthesized>
         | <complete-product>
         | <module-expression>
         | <let-expression>
         | <comprehension>
         | <quotation>
         | <interpolation>
         | <tree-splice>

<comprehension> ::= "collect" <expression> "from" "{" <conditions> "}"
<conditions> ::= ε | <expression> ";" <conditions>

<quotation> ::= "'" "(" <expression> ")"
<interpolation> ::= "$" "(" <expression> ")"
<tree-splice> ::= "~" "(" <expression> ")"

<literal> ::= <numeric-literal> | <string-literal>

<cloud> ::= "{" "}"
           | "{" <cloud-items> "}"

<cloud-items> ::= <expression>
                 | <expression> ";"
                 | <expression> ";" <cloud-items>

<parenthesized> ::= "(" <annotations> <expression> ")"
                  | "(" ")"
                  | "(" <expression> ")"
                  | "(" <expression> "," ")"
                  | "(" <expression> "," <product-items> ")"

<complete-product> ::= "[" "]"
                      | "[" <product-items> "]"

<product-items> ::= <expression>
                  | <expression> ","
                  | <expression> "," <product-items>
```

## Namespace and module productions

```bnf
<source> ::= <declarations>

<declarations> ::= ε
                 | <declaration> <declarations>

<declaration> ::= <bare-declaration>
                | <annotations> <bare-declaration>

<annotations> ::= <annotation> | <annotation> <annotations>
<annotation> ::= "@" <name>
               | "@" <name> "(" <annotation-arguments> ")"
<annotation-arguments> ::= ε | <expression> | <expression> "," <annotation-arguments-nonempty>
<annotation-arguments-nonempty> ::= <expression>
                                 | <expression> "," <annotation-arguments-nonempty>

<bare-declaration> ::= <identifier> "=" <expression> ";"
                | "namespace" <identifier> <body>
                | "..." <precipitation> ";"

<body> ::= "{" <declarations> "}"

<module-expression> ::= "module" <identifier> <body>

<let-expression> ::= "let" <body> "in" <expression>

<import-expression> ::= "import" <import-target>
                      | "import" "fresh" <import-target>

<import-target> ::= <import-head>
                  | <import-target> <precipitation>

<import-head> ::= <name>
                | "(" <expression> ")"
```

A local expression `let { declarations } in expression` reuses the declaration
grammar, including empty blocks, namespaces, spreads and annotations. Its body
extends through the full expression: `let {} in x : P` guards the body, while
`(let {} in x) : P` guards the whole local expression. The canonical renderer
parenthesizes local expressions. See [local declaration scope](bindings-and-captures.md#local-declarations).
This form creates neither a module nor additional import authority; existing
root-program and module-context import rules still apply. Syntax alone does not
provide declaration-checkpoint source reconstruction.

An import target is a named definition, a chain of applications headed by a name,
or a parenthesized arbitrary expression. The reserved modifier `fresh`
unambiguously selects generative instantiation after `import`; it has no
standalone expression meaning. `new` retains its symbol-construction meaning. `import (expression)` supports targets that need
other expression forms. Import binds less tightly than its target's applications;
use `(import M)` when applying or selecting the resulting interface.

A body spread contributes association values to the interface. It is not a lexical
binder. `...(import M);` is a declaration under the spread production: its operand
is the parenthesized import expression. Arbitrary bare expression statements are
not admitted. Names on binders' left-hand sides are unqualified identifiers;
the containing namespace supplies their qualification. A namespace declaration
needs no trailing semicolon. A binding whose value is a module expression does.

Syntactic placement does not authorize refinement: import expressions require an
enclosing module context, including inside nested namespaces. A stored association
with a module body is permitted in a static namespace; the body is constructed
only upon application. There is no implicit file-level module.

Precipitation spelling additionally requires adjacency between `...` and its operand.
Repeated precipitation `......x` tokenizes as two precipitation operators. Parentheses allow an
arbitrary expression as the selected operand.

## Legacy precedence and structural examples

The production levels determine precedence without a conflict-resolution table.
Application associates left; association construction associates right.
Constraints associate left: `a : P : Q` means `(a : P) : Q`, successively
constraining the retained subject in a shared logical context. A genuinely nested
condition is written `a : (P : Q)`. These groupings remain distinct syntax,
including in quotations. Neither grouping specifies a temporal evaluation order.
Use the [structural conjunction library](structural-recursion.md) rather than
assuming tuple construction conjoins requirements.

| Source | Grouping or role |
| --- | --- |
| `f x y` | `(f x) y` |
| `f(x)` | `f x` |
| `f(a, b)` | Application to one product argument |
| `...f x` | `(...f) x` |
| `...(f x)` | Select from the application result |
| `not f x` | `not (f x)` |
| `import F(x)` | Import target is `F(x)` |
| `(import M)(x)` | Apply the resulting interface to `x` |
| `import fresh M` | Generative import of `M` |
| `...(import M)` | Select associations from the imported interface |
| `a => b => c` | `a => (b => c)` |
| `a => b : P` | `(a => b) : P` |
| `a => (b : P)` | Explicitly guarded output |
| `a : P : Q` | `(a : P) : Q` |
| `a : (P : Q)` | Explicitly nested condition |
| `()` | Empty product |
| `(x)` | Grouping |
| `(x,)` | Singleton product |
| `[]` | Complete empty product; successful `{}` |
| `[x]` | Complete singleton product |
| `[a, b] : d` | Complete product with an additional joint requirement `d` |
| `{}` | Empty choice value |
| `...{}` | Selection producing no alternatives |

`f not P` is invalid: use `f (not P)`. `choose(x)` parses as ordinary application
of a name, not as an alternative spelling for precipitation.

## Binding and completeness

`free` constructs a fresh anonymous logical variable in an enclosing module
refinement context. It is an expression, not a binder. Static namespace values
cannot acquire open logical captures by evaluating `free`; a stored module
generator may contain it inside its deferred module body.

Variables have an explicit parser production: `?x` introduces a parameter;
ordinary `x` references it. Association scope and nested captures follow
[parameter introduction and lexical references](bindings-and-captures.md).
These are elaboration checks; the parser alone does not establish binding validity.

The grammar defines syntax, not execution order, result ordering or constraint
decidability. Enumeration order is implementation-dependent and does not affect
relational equality. Progress and fairness guarantees remain profile decisions.
Interpolation and tree splicing are valid only inside quotation, with scope,
pattern roles and staging defined
in [symbolic expressions](symbolic-expressions.md). Only active escape operands resolve names and introduce current-stage logical variables; raw quoted syntax is not resolved. Quotation and module forms are specified above. No prototype parser change is
implied by this specification.

Annotations are metadata, specified in [annotations and checks](annotations.md).
Their names follow `@` immediately. An annotation argument list is consumed when
`(` follows its name; use explicit `()` for a nullary annotation whose expression
target begins with `(`. Grouped expression annotations require their own outer
parentheses, so their extent is unambiguous.

Terminology: `{...}` constructs a **cloud** (Exfol's collection abstraction); prefix `...`
is **precipitation**. See [clouds and precipitation](core-and-syntax.md#clouds-and-precipitation).
The grammar names do not prescribe enumeration order or evaluation strategy.

## Legacy comprehension constraint blocks (superseded)

`collect head from { condition; ... }` forms a scoped quantified collection.
The braces after `from` delimit conjoined requirements, not ordinary cloud
alternatives. An empty block is allowed; every nonempty clause requires its
trailing semicolon. `from` terminates the head and is a reserved whole-word token.
Introductions in the body belong to the comprehension, with nested scopes kept
separate. The head is resolved in the completed body scope. See the accepted
[comprehension contract](../proposals/cloud-comprehensions.md) for all-satisfying-
assignment semantics, completeness and symbolic suspension obligations. Parser
support does not imply complete quantified solving. `for` is not reserved.

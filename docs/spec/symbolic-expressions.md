# Symbolic expressions and quotation

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

Quotation and value interpolation construct ordinary inspectable expression data.
They are part of the [family grammar](grammar.md), not implemented prototype forms.
Strings, fresh symbols and resolved module/namespace bindings already provide tags
and names; no atomic-symbol literal such as `:name` is introduced.

Quotations are first-class expression data whose structure programs may match and transform. A residual is an evaluator-level representation of a pending computation, not an additional Exfol value kind. Its possible results are ordinary Exfol values (or no results). Programs may match, compare and constrain those possible results; they must not observe the residual representation, stopping reason or fact of suspension. Matching must retain and propagate semantic obligations rather than reject a suspended operand merely because it is suspended. Components and external tools may inspect, transfer, refine and resume residuals. Compatible evaluator improvements must preserve justified conclusions. Constrained free variables are ordinary underspecified values; reconstructing residual source reconstructs the computation, not a quotation. See the [solver and evaluator contract](solver-and-evaluator-contract.md).

## Quotation, embedded values and tree splices

Syntax:

```text
'(expression)       construct symbolic expression data
$(expression)       evaluate and embed an ordinary value inside a quotation
~(expression)       evaluate and splice an expression subtree inside a quotation
```

Parentheses are mandatory for all three forms. A single quote is not a prefix on an
identifier: `'name` is not an atomic symbol or a quotation. Ordinary prelude
constructors may build the same symbolic data without using quotation syntax.

```text
program = '(Math.add(5, Math.multiply(6, 3)));
```

This constructs an application expression tree. It does not call `Math.add` or
`Math.multiply`. Those names are resolved lexical references, not automatically
new symbols minted from their spelling. Their stored identities must survive
reconstruction within the extraction scope. The constructor protocol and handling
of contextual numeric literals still require a separate expression-data contract.

Quotation is an expression form, with the same syntactic role as other atoms.
Calls and explicit choice selection can operate on the resulting value. The
quoted expression uses the ordinary expression grammar; quotation does not
silently add infix `+` or `*`, a separate mathematical parser, or macro expansion.
Such arithmetic notation can be discussed independently.

## Interpolation

Within a quotation, interpolation evaluates an ordinary expression in the
surrounding lexical context and embeds each resulting value as an opaque literal
value node in the symbolic expression. It does not automatically graft a returned
expression tree as active code.

```text
?x => '(Math.add($(x), 1))
```

This association constructs an addition request with the supplied value embedded.
Compare quoted `f(x)`, which constructs an application request, with `$(f(x))`,
which performs the application during construction and embeds its result.

Embedded choices remain choice values unless explicitly selected. If an
interpolation produces several result alternatives, quotation construction retains
the corresponding correlated alternatives. A failed required interpolation fails
that construction branch. Pending interpolation produces retained construction
work, not an invented literal or an empty choice. Shared variables, nominal values
and constraints are retained when embedding; interpolation does not copy them
into independent identities.

`~(expression)` instead evaluates its operand to an expression subtree and inserts
that subtree as syntax, preserving its lexical binding information. It does not
execute the inserted tree. `$` remains opaque value embedding, even if the value
happens to look like code. Under the selected redesign, `any` exposes alternatives; it is not tree splicing. Legacy `...` is retired in the migration.

```text
'(Math.add($(value), 1))
'(Math.add(~(tree), 1))
```

Both escapes retain finite alternatives, joint constraints and resolved allocations.
A proved invalid tree splice is a construction error; unestablished validity
remains an explicit obligation rather than accepted executable syntax.

## Scope and nested quotation

Quoted association parameters bind inside the quoted expression. Outer logical
parameters are embedded explicitly through interpolation rather than accidentally
captured by same-spelled quoted parameter occurrences. Ordinary resolved names
retain lexical references; quotation does not create a dynamic caller-name lookup.
These are requirements for the quotation boundary, not a resolution of
the language's [lexical parameter-reference rules](bindings-and-captures.md).

Interpolation and tree splicing are permitted only within quotation and apply to
their nearest
enclosing quotation. Nested quotations are stored as quotation-expression nodes,
not recursively executed when their outer quotation is constructed. An escape
inside a nested quotation is deferred until that nested quotation is constructed.
Multi-level escape syntax is omitted initially. Source reconstruction must
preserve quotation depth, binder scope and embedded sharing.

## Keyed expression protocols

A domain-specific symbolic value is an ordinary association cloud exposing a quotation
under a key provided by the standard library or an explicit dependency. The
symbolic interpreter explicitly exposes the cloud with `any` before applying its key to obtain the quotation. For example,
using an illustrative arithmetic library key:

```text
?x => {
  Math.expressionKey => '(Math.add($(x), 1))
}
```

The key is an already bound value, not a newly minted atomic symbol. A library
constructor can build the same wrapper through ordinary higher-order associations.
This preserves currying and captures: the enclosing association's local argument
is embedded without losing its identity or constraints. No tuple wrapper or special
domain-quotation syntax is required.

Different keys may expose different interpretations or views. Arithmetic contracts,
including step-preserving floating point or permitted transformations, must be
specified by those protocols rather than inferred from quotation punctuation.
Names in the example are illustrative, not a fixed prelude API or reserved words.

The wrapper is subject to ordinary relational behavior, including potentially
multiple outputs for its key. A consumer must validate its protocol requirements
and payload; merely using the public key is not proof of a valid expression.
Malformed data and unresolved validity are distinct. Quotation does not itself
execute arithmetic or authorize reassociation, floating-point contraction or
conversion between numeric representations.

## Grammar and remaining library work

```bnf
<quotation> ::= "'" "(" <expression> ")"
<interpolation> ::= "$" "(" <expression> ")"
<tree-splice> ::= "~" "(" <expression> ")"
```

All three forms are atoms in the grammar. A quotation-depth/scope check rejects
interpolation and tree splices outside quotation and establishes the nested behavior above. This is analogous
to the contextual placement checks already needed for imports. Strings tokenize
normally, so quotes and dollar signs inside strings do not introduce these forms.

This adds punctuation `'`, `$` and `~`, no reserved word and no symbol-literal grammar.
The final expression-node observation APIs, literal elaboration and general
capture rules follow [lexical parameter references](bindings-and-captures.md). These must
permit first-class construction and inspection without requiring quotation sugar.

## Matching quotation structure

Quotations are values whose expression structure can be observed and matched
through the expression-data protocol. Application retains the source grammar's
left association. Schematically, using mathematical node names rather than new
source constructors:

```text
'(f x y) represents Apply(Apply(f, x), y)
```

A structural pattern `Apply(holeF, holeX)` could therefore match that expression
with `holeF` bound to `Apply(f, x)` and `holeX` bound to `y`. A programmer expecting
`holeF` to name only a function reference would need a further restriction on
that subtree. Ordinary constraints can require an appropriate node shape, resolved
reference or other property under the selected expression protocol.

## Variance of quotation and escapes

The same forms have construction and matching roles. The following describes their intended structural relationship, not an evaluator algorithm or a new general inverse-solving guarantee.

| Form | Covariant (construction) | Contravariant (matching) |
| --- | --- | --- |
| `'(e)` | Construct scoped expression data describing e, without executing the quoted program. | Require expression data matching the quoted structure, recursively matching its nodes and escapes. |
| `$(e)` | Embed a resulting ordinary value as a literal value node. | Require a literal value node and match its embedded value against the escape operand. |
| `~(e)` | Insert a resulting scoped expression subtree without executing it. | Match the entire corresponding scoped expression subtree against the escape operand. |

For example, the following schematic associations distinguish extracting a value from extracting syntax:

```text
'($(?value)) => value
'(~(?tree)) => tree
```

On a quotation constructed by embedding the ordinary value 5, the first returns 5; the second returns the expression data for that embedded-value node, not 5 itself. On an application tree, association-construction tree or cloud-construction tree, the first fails to match the node shape; the second captures the tree without executing it. This is intentional: quotation exposes constructor structure even when the constructor is primitive in ordinary evaluation. Interpolation matching must not evaluate or collapse constructor syntax into a value. In particular, symbolic interpreters must be free to assign their own meaning to application rather than having core evaluation imposed by matching.

```text
'(?x => x)       # association-construction syntax
'($(?x => x))    # embedded ordinary association value
'({1; 2})        # cloud-construction syntax
'($({1; 2}))     # embedded ordinary cloud value
```

The pattern `'($(?value))` refutes the first and third examples by node shape and matches the second and fourth, binding value to the ordinary association or cloud respectively. The pattern `'(~(?tree))` matches all four as scoped expression data. A structural pattern such as `'({~(?left); ~(?right)})` illustrates inspection of cloud-construction children rather than matching the evaluated cloud's inhabitants; Cloud-construction syntax preserves the ordered sequence of child expressions, including repeated occurrences. Thus `'({1; 2})`, `'({2; 1})` and `'({1; 1; 2})` are pairwise unequal as symbolic expression data, irrespective of equality of their evaluated clouds. Structural matching observes those ordered children, not a permutation or duplicate-eliminated extension. This follows from quotation representing Exfol syntax as data, rather than its evaluated denotation. It does not require preserving whitespace, comments or source locations, nor change the existing scoped binding and alpha-equivalence contract. Concrete node interfaces remain expression-data protocol work. An embedded quotation value is still a value node, not a splice. Whether source numeric literals elaborate to exactly the same node representation as embedded values remains part of the expression-data protocol.

A splice inserts one subtree, not a sequence of sibling nodes or an argument list. In an application, it may occupy either child position, including a child which is itself an application. Multiple result alternatives are alternatives for that subtree, not a request to flatten its contents. Extraction retains lexical dependencies; insertion checks them against the destination scope.

Ordinary matching should preserve correlations, explicit required constraints and scoped identity. A known incompatible node shape refutes; unresolved shape or equality is not proven failure. An unused captured result does not erase the required structural match. Escape operands may be arbitrary ordinary expressions in contravariant positions, not just variable holes. Use ordinary matching and constraint propagation; formalize nested variance without introducing an escape-specific inverse evaluator. Value interpolation matches embedded value nodes, not the denotation of arbitrary quoted syntax. This structural distinction is selected; literal elaboration and concrete node interfaces remain open.

## Quotation patterns

In an association's input pattern, the same escapes have matching roles:

| Pattern form inside quotation | Role |
| --- | --- |
| Bare `?x` | Parameter introduction belonging to the quoted program |
| `$(?value)` | Outer association-local hole matching an embedded literal value node |
| `~(?tree)` | Outer association-local hole matching an arbitrary expression subtree |

Pattern escapes admit arbitrary ordinary expressions. A variable hole is merely a simple instance; a literal or constrained expression may also be matched. Ordinary matching governs the operand, subject to the quotation boundary and scope requirements. This does not authorize executing the quoted program or arbitrary effects.

```text
'(~(?function) ~(?argument)) => [function, argument]
```

For input `'(f x y)`, this matches the outer application and captures the trees for
`f x` and `y`. A node-shape constraint can require the function subtree to be a
simple reference. In contrast, `'(?x => x)` matches quoted binding structure
modulo the specified alpha-equivalence; its `?x` is not a hole in the surrounding
association. Repeating an outer hole requires equality of the captured scoped
values under the language's representation-equality contract.

Quotation pattern captures are scoped expression values. They do not become text
or newly unbound code when returned from an association. Nested quotation depth
controls which surrounding association an escape belongs to; inner deferred
quotations do not accidentally introduce holes into an outer pattern.

## Hygiene and safety obligations

Lexical references are identified by binding identity and scope, not by identifier
spelling. Moving syntax must not capture a reference merely because the destination
introduces a same-spelled binder. Alpha-renaming of local binders preserves meaning.
Quoted names must not later be looked up in an unrelated consumer's environment.

Extracting a subtree that depends on a quoted enclosing binder retains that
binding dependency. The subtree may be carried and inspected as scoped data; it
is not executable as closed code merely because it was extracted. A splice checks
that its dependencies are available under the destination binding context. It
may use a justified capture-avoiding rebasing, but must not silently associate
an old reference with a different binder. An incompatible scope is an error;
an undecided scope obligation is retained. Intentional binding substitution needs
an explicit checked operation, not an unhygienic default.

For example, extracting the body of `'(?x => x)` must retain that the occurrence
refers to that particular quoted binder. Splicing it under a newly written `?x`
does not make them the same binder merely by spelling. A closed extracted tree,
by contrast, can be moved without such an enclosing dependency.

Source locations and diagnostics are not binding identities. Reconstruction must
preserve scoped references, holes, embedded sharing and quotation depth without
replaying allocations. User-constructed expression data is not trusted executable
code until the selected interpreter's structural/scope requirements are established.

This is a data-construction and pattern facility, not an implicit macro-expansion
phase, arbitrary compile-time execution permission or universal `eval`. Its safety
obligations apply regardless of whether expression data is stored as relations,
shared graphs or another justified representation. Algorithms and concrete node
interfaces remain implementation/prelude work, not proved by the small syntax.

## Design background

Racket's syntax objects explicitly retain lexical-binding information alongside
quoted structure, illustrating why a plain tree of identifier strings is
insufficient for hygienic movement. This motivates our scope-preservation
requirement, not adoption of Racket's entire macro system.
[Racket syntax objects](https://docs.racket-lang.org/guide/stx-obj.html)

Rust documents mixed-site hygiene and fragment-specific macro matching, illustrating
that familiar macro punctuation alone does not determine scope or matching rules.
Exfol's rules above are its own contract rather than an assumption that another
language's macro behavior transfers unchanged.
[Rust macro hygiene](https://doc.rust-lang.org/reference/macros-by-example.html#hygiene)

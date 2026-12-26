# Exfol language family specification

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

Exfol is the working codename for a family of languages sharing source syntax
and a core prelude. Individual languages will receive different names. The
existing Exfol prototype remains an implementation and test bed; these drafts
do not change its parser or semantics.

Family members may differ in their treatment of partial functions, solving and
evaluation strategies. Such differences must be stated in a semantic profile,
so that shared notation does not imply identical program behavior.

Start with [core concepts and syntax](core-and-syntax.md) and the
[expression grammar and lexical rules](grammar.md). Accepted directions
and unresolved proposals are distinguished there. The
[Next support guide](../next-transition.md) documents the current implementation;
[prototype syntax](../syntax-and-examples.md) covers the original implementation.

The [standard-library policy](standard-library.md) requires explicit prelude
imports and defines the initial relation-combinator acceptance boundary.

The [module semantics](modules.md) specifies relational interfaces, sealed
contexts, instantiation and separate compilation.

The [namespace specification and examples](namespaces.md) develops lexical construction
and parameterized namespace values as the foundation for modules.

[Sealing and instantiation](sealing-and-instantiation.md) formalizes context
closure, logical freshening, nominal generativity and their observable laws.

The [declaration and import syntax](declaration-syntax.md) explains the integrated
grammar with static catalogues, nested parameterized imports and re-export spreads.
Remaining external contracts, such as manifests and diagnostic pragmas, are listed
explicitly.

The [reserved words and punctuation](reserved-words.md) list is authoritative for
this family grammar and distinguishes active keywords from future reservations.

The [recommended implementation architecture](implementation-architecture.md)
separates parsing, solving, evaluation and execution, with reusable analysis and
probing interfaces for language servers, REPLs and other developer tools.

[Solver and evaluator conformance rules](solver-and-evaluator-contract.md) state
the family-wide preservation, termination, branching, scope, residual and proof
obligations, with explicit boundaries for semantic-profile choices.

[The symbolic numeric layer](numeric-symbolic-layer.md) specifies numeric meaning
and representation correspondences without requiring binary, Peano or machine encodings.

[Symbolic expressions and quotation](symbolic-expressions.md) specifies quoted
expression data, interpolation and ordinary keyed protocols for interpretation.

Quotations are first-class values; residuals describe unfinished evaluation exchanged by components. Programs may match the possible ordinary results of suspended computations, not their residual representations. See the solver and evaluator contract above for the non-observability requirement.

The [initial Unicode string draft](strings.md) records scalar-based textual meaning
and provisional sequence operations, leaving representation and full APIs open.

[Structural recursion schemes](structural-recursion.md) specifies list/tree folds
and an inductive `allOf`, separating complete-value constraints from partial
indexed-relation construction without adding conjunction syntax.

[Application and construction](application-and-construction.md) specifies argument
existence, array desugaring and curried construction of complete alternatives.

[Quantified cloud comprehensions](../proposals/cloud-comprehensions.md) specify
scoped constraint bodies and collection over all satisfying local assignments.
Finite materialization and unresolved quantified source have separate support
obligations; the implementation work is tracked in
[the capability record](../agents/work/cloud-comprehensions.md).

[Parameter bindings and captures](bindings-and-captures.md) distinguishes explicit
parameter introduction from ordinary lexical references.

The next implementation has an independent [frontend and example suite](../next-iteration.md);
prototype and family syntax remain separate.

[Annotations and checks](annotations.md) specifies inert declaration/expression
metadata and the bootstrap testing protocol.

Terminology: a set-valued choice is a **cloud**, and prefix `...` is
**precipitation**. Their [core definitions](core-and-syntax.md#clouds-and-precipitation)
distinguish stored alternatives from the results of precipitation.

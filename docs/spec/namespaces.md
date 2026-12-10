# Namespace semantics and examples

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Purpose and status

A namespace organizes lexical bindings and exposes selected bindings through an
ordinary relation. It does not introduce a distinct ordinary value category.
Modules add an explicit sealing, dependency and instantiation boundary to this
construction; a namespace alone does not provide separate compilation.

The agreed named declaration form is:

```text
namespace Name {
  name = expression;
  other = expression;
}
```

The declaration introduces `Name` and its qualified members. Binders use `=`,
not association construction `=>`: they introduce names rather than look up
pre-existing keys. `name = new` binds a fresh nominal value; binding a name does
not itself request nominal allocation. The [grammar](grammar.md) and
[declaration syntax](declaration-syntax.md) define these forms, separately from
the prototype parser.

## Lexical construction and relational value

A namespace construction establishes a lexical scope, evaluates or symbolically
constructs its member bindings, and yields a relation exposing those members.
Every binding declared directly in the namespace is exported. Selectors or
projections applied to the namespace may restrict the resulting public interface;
there is no separate per-binding export list in this contract. A member value may be any admitted value, including another namespace
relation, a choice, an association or an unresolved logical value.

A member name denotes an ordinary string key with exactly the identifier's
spelling. `N.name` looks up `"name"` in the interface bound to `N`, just as
`N("name")` does; nested qualification performs successive lookups, not lookup
of one dotted string or a fresh nominal key. Binding does not allocate an export
key symbol. Qualified lookup returns the stored
member value without implicitly selecting its contained alternatives.
Qualification through arbitrary computed expressions is not included.

Ordinary string keys allow unrelated implementations to expose the same interface
and let ordinary relations select, rename or constrain exports. Fresh symbols
remain available as exported values and data-family tags. A string that is not
an identifier is accessed by ordinary application, not dotted qualification.
String keys do not introduce lexical binders merely by occurring in a relation.

For example, the following specifies the distinction between local scope and
the exported interface:

```text
M = module Example {
  local = 1;
  ...{"forwarded" => 2; "local" => 3};
  observed = local;
};
```

`observed` is 1: the spread does not change the lexical binding `local`.
The exported lookup `M.local` has alternatives 1 and 3; `M.forwarded` yields 2,
but the spread has not introduced a local variable named `forwarded`. A bare
`forwarded` reference therefore still follows ordinary lexical lookup, including
any enclosing binding of that name. `M.observed` yields 1. The overlap on `local`
requires a diagnostic acknowledgement, not a choice of winner. Strings are export
keys; a lexical identifier becomes bound through a declaration, not through the
mere presence of a same-spelled key in the interface. Next implements this scope
distinction; overlap diagnostics and their acknowledgement remain planned.

A key may have more than one output. For example, a binder initialized by
`...{3; 5}` can contribute two alternatives under its key. Duplicate declarations
of the same key are therefore not prohibited as a way to enforce functionality;
namespace interfaces remain ordinary potentially multivalued relations.
The diagnostic policy warns about repeated key declarations and requires
explicit suppression/acknowledgement for intentional repetition. Acknowledgement syntax is deferred; repeated-name lexical resolution is specified
in [declaration syntax](declaration-syntax.md).
Warnings must not silently discard associations, impose first-match behavior or
change constraints. The same warning/acknowledgement policy applies
when a local binding overlaps a key contributed by a spread re-export, or when
two spread re-exports overlap. A local declaration does not implicitly override
an already contributed association; the interface may then return multiple values
for the key. Report the local declaration and contributing re-export sites where
provenance is available. Exact detection can be incomplete for symbolic keys;
failure to prove disjointness is not proof of a collision. Diagnostics must
distinguish established collisions from uncertain overlap. Neither warning
suppression nor source order selects a winner. Lexical resolution follows preceding local declarations; body spreads do not
introduce unqualified binders. This is separate from a proven-functionality requirement,
which can be requested explicitly through a contract.

Empty choice is a valid member value. An absent member key, a member whose value
is `{}`, and a member with unresolved computation are three distinct situations.
An empty namespace exposes no members and yields `{}` as its interface value.
It is not failed construction merely because its interface is empty.

## Binding and closed resolution

Binding rules are ordered and nonrecursive. A member initializer
can refer to earlier members and enclosing lexical bindings. It cannot refer to
its own new binding or to a later member. The new binding enters scope after its
initializer. An earlier enclosing binding with the same spelling is therefore
still visible within that initializer; later uses resolve to the local binding.
Reordering members can change lexical visibility, but not the relational meaning
of an already constructed set of export associations.

Outer association parameters are available inside a namespace on that
association's right-hand side. Nested associations introduce their own local
parameters under the association binding rules. Namespace construction does not
introduce an additional parameter binder or silently freshen captured variables.
Association captures follow [the parameter binding rules](bindings-and-captures.md).

References in a member resolve to established lexical bindings. They do not look
members up dynamically in a later replacement of the exported interface. There
is no implicit self binding or open recursion. Forward references and mutually
recursive declarations are not introduced by this draft.

## Basic namespace and closed capture

```text
namespace TextTools {
  suffix = "!";
  identity = ?x => x;
  decorate = ?x => (x, suffix);
}
```

The interface exposes `suffix`, `identity` and `decorate`. For example:

```text
TextTools.suffix             yields "!"
TextTools.identity(3)        yields 3
TextTools.decorate("hello") yields ("hello", "!")
```

`decorate` retains the lexical `suffix` value. Constructing another interface
that replaces the exported `suffix` does not change the existing `decorate`.
Its retained internal definition may be discovered through inspection; restricting
export names does not provide secrecy.

## Parameterized construction

Parameterized constructions use associations returning explicit module bodies:

```text
namespace Factories {
  makePairing = ?supplied => module Pairing {
    value = supplied;
    doubled = (supplied, supplied);
  };
}
```

The static catalogue stores a generator association. Supplying 5 yields a module
whose interface exposes `value` as 5 and `doubled` as `(5, 5)`. Supplied logical
parameters retain their correlations in the constructing context. Importing and
sealing the result follow the explicit module boundary rules; ordinary namespace
lookup does not instantiate it. See [module construction and import examples](declaration-syntax.md).

## Nested namespaces

```text
namespace Tools {
  namespace Identity {
    apply = ?x => x;
  }
}
```

`Tools.Identity.apply(7)` yields 7 through successive qualified member lookups.
The nested interface is stored as an ordinary value. Qualification neither creates
a fresh instance nor allocates symbols. The enclosing namespace can also provide
lexical values captured by the nested construction.

## Transformation, contracts and modules

A namespace value supports the same higher-order operations as any relation.
Selectors can impose contracts on it; projections restrict exposed keys; adapters
rename or transform members. Combining contracts must refine the same namespace
context and preserve correlations. A contract is not itself a projection.

An arbitrary transformed interface does not establish new lexical names inside
already constructed members. Its associations may be inspected, conversed or
combined without triggering declaration execution or fresh instantiation.

A module seals a namespace and its complete joint context for separate use.
Ordinary and generative imports follow the [module contract](modules.md), including
whole-context logical freshening and nominal ownership. Namespace construction
alone does not refresh enclosing variables, establish nominal ownership or execute
external runtime effects. Allocation of `new` in a parameterized construction
needs a specified effect/occurrence policy; these examples do not select one.

## Related contracts

Module and namespace source forms are integrated into the [grammar](grammar.md).
Nested nominal ownership and
diagnostic acknowledgement syntax remain outside this syntax slice. Construction
with failed or unresolved required declarations follows the member language's
checking contract, preserving empty values and joint alternatives distinctly.

The draft does not require a global registry of namespace values. Lexical names
identify bindings; package/dependency identity is a project-resolution question.

## Static namespaces and source files

A static namespace provides a closed catalogue of definitions without creating
a local logical refinement context. Its top-level bindings cannot contain
unresolved logical variables, directly or through captures. Association-local
parameters in stored generators are permitted: they are bound syntax, not open
logical state belonging to the catalogue. Such generators may construct modules
with their own explicit boundaries; see [parameterized modules](modules.md#parameterized-module-construction).

The project resolves static namespace definitions separately from module imports.
A file can define a static namespace without implicitly instantiating a module.
The initial source-organization direction is one defining file per qualified
namespace, with parent namespaces aggregating independently defined children.
A project manifest maps qualified names to source files; a directory convention
may provide defaults, but does not define nominal or instance identity by itself.
For example, `Structures.List` and `Structures.Tree` can resolve to separate files.

Cross-file references are explicit dependencies in a finite acyclic graph.
File boundaries introduce neither logical refinement contexts nor fresh module
instances. Repeated resolution reuses established definitions and symbol
identities. Reopening the same namespace body from multiple files is deferred,
avoiding implicit declaration ordering and cross-fragment lexical visibility.
Manifest spelling remains open. Static namespaces use the same `namespace`
declaration form, with static status determined by their enclosing scope.

The project makes dependency roots available, not every dependency member as an
unqualified name. Static qualification and ordinary lexical aliases can expose
convenient names for closed interface selectors and module generators without
instantiation. Applying such a definition is ordinary application; a module import
is the separate operation that establishes an instance in a refinement context.
See [import placement](modules.md#import-placement-and-static-definition-resolution).

Fresh anonymous logical variables are explicitly constructed by `free` inside a
module context. Binding `x = free;` names the resulting variable; binding
`alias = x;` shares it. A product `(free, free)` creates independent variables.
This expression does not relax the static namespace prohibition on open values.

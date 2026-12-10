# Namespace declarations and module import syntax

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

This specifies the language-family module syntax. The complete productions are
in [the grammar](grammar.md); [module semantics](modules.md) and
[sealing and instantiation](sealing-and-instantiation.md) specify meaning.
These forms do not change the prototype parser.

## Binders and namespace declarations

```text
namespace Tools {
  identity = ?x => x;
  tag = new;
  sameTag = tag;
}
```

`namespace Name { ... }` introduces a namespace binding. `name = expression;`
introduces a member binding and contributes its resulting values under that
member key. `=` is the binder spelling; `:=` is not an additional spelling.
Binding introduces a qualified name; it does not itself allocate a fresh nominal
symbol. `tag` and `sameTag` above refer to the same allocated value.

Bindings and spread declarations end in semicolons. Namespace declarations do
not. All bindings are exposed. A member's export key is the ordinary string
matching its identifier spelling: `run = expression;` contributes `"run" => value`
for each resulting value and introduces the lexical binding `run`. Qualification
uses those string keys. By contrast, constructing `"run" => expression` creates
association data without introducing a lexical binding. The distinction remains
even though exports use strings; `=` is retained as the declaration spelling.

Declarations are ordered and nonrecursive. An initializer sees enclosing bindings
and earlier local bindings, not its own newly introduced binding or later members.
Repeated local declarations retain all their contributed alternatives under the
same key. For subsequent lexical references, the local name denotes the choices
of values contributed by the preceding declarations of that name, as ordinary
result alternatives, not a newly constructed choice value. Earlier captured
references do not retroactively acquire later declarations. This is a prefix of
lexical declarations, not order-dependent enumeration of the final interface.
A local binding shadows an enclosing same-spelled name after its initializer.

## Anonymous logical variables

`free` is a primitive expression creating a fresh unrestricted logical variable
within the enclosing module refinement context. It does not require a name:

```text
Configuration = module ConfigurationModule {
  value = free;
  alias = value;
  pair = (value, value);
  independent = (free, free);
};
```

`value`, `alias` and both components of `pair` share one variable. The components
of `independent` are distinct fresh variables. `=` only introduces a lexical
binding; it does not allocate a variable or reopen an earlier constraint context.
Required uses refine the retained joint context, and sealing closes that context
under the module contract. Inspection preserves anonymous identity and sharing.

A module generator may store a body containing `free` without allocating its
variables until that body is constructed. A static namespace cannot evaluate
`free` into an open top-level value, directly or indirectly. Association parameters
such as `?element` are a separate binding mechanism, not aliases for `free`.

## Static catalogues and module generators

```text
namespace Structures {
  List = ?supplied => module ListModule {
    element = supplied;
    identity = ?x => x;
  };
}
```

A namespace at static scope creates no logical refinement context. Its values
must contain no unresolved logical captures. Parameters bound inside stored
associations are permitted: `List` is a generator association, not yet a module.
Its module body is constructed after application supplies `supplied`, which may
be symbolic within the caller's bounded context.

`module Name { ... }` is an expression. The internal name identifies its local
qualification and diagnostics, not a global registration, a new export named
`Name`, or a recursive self value. Ordinary unqualified member references use
closed lexical bindings. Qualified local references name preceding members of
that body; they do not dispatch through a later transformed interface. No `this`
semantics is introduced. Anonymous forms and standalone module-declaration sugar
are not included in this grammar.

## Import expressions

Standard-library modules use these same explicit imports; no prelude is injected
implicitly. See [standard-library visibility](standard-library.md).

```text
Application = module ApplicationModule {
  IntList = import Structures.List(Numbers.Word32);
  Alias = IntList;
  SeparateList = import Structures.List(Numbers.Word32);
  FreshList = import fresh Structures.List(Numbers.Word32);
};
```

Imports are expressions permitted only with an enclosing module context. Static
definitions are resolved through project dependency roots. The target may name a
module definition or apply a generator; intermediate lookups and module-producing
applications need no source-level bindings.

The generative modifier is `fresh`, leaving `new` exclusively as symbol
construction. An ordinary import preserves established nominal identities; a generative import
replaces module-owned symbols while preserving dependency-owned symbols. Both
freshen the joint imported logical context. `Alias` shares `IntList`; the second
import establishes an independent instance. There is no `as` clause or inferred
instance name. A binder names a retained result; spreading an import need not
name it.

`import` includes application in its operand: `import F(x)` imports the result
of `F(x)`. Parentheses delimit a more general target, such as an interface-selector
application. To operate on an imported result instead, write `(import M)(key)`
or `...(import M)`.

Namespace values do not acquire module metadata merely from their shape. Import
requires an established module definition or a module construction carrying the
context and ownership needed for sealing; it does not guess ownership from an
arbitrary relation. A target proved not to be an importable module is a static error. An unresolved
target retains a symbolic import obligation; it must not be mistaken for an empty
or valid module. A boundary requiring a resolved import rejects an undischarged
obligation. A target is evaluated once per import occurrence. Arguments
remain correlated with the specialization; freshening must not detach supplied
logical parameters from the caller.

## Sealing selectors and nested imports

Interface selectors and adapters remain ordinary higher-order definitions. For
example, with a project-provided selector `Interfaces.Sequence`:

```text
Application = module ApplicationModule {
  IntList = import (Interfaces.Sequence(Structures.List(Numbers.Word32)));
};
```

The selector imposes requirements on the constructed module's interface; the
import operation establishes the sealed boundary and instantiates the selected
result. The selector does not silently erase context or nominal ownership.
Projection is distinct from predicate checking. This notation adds no special
interface clause or laxity modifier. Unresolved requirements remain represented;
obligations required to be proved at sealing follow the checking contract.

Nested parameterized imports use exactly the same syntax:

```text
namespace Collections {
  Collection = ?element => module CollectionModule {
    Items = import Structures.List(element);
    element = Items.element;
  };
}
```

The nested import runs on module construction, not on storing the generator. It
preserves the supplied parameter's identity without reopening the static catalogue
or the dependency's sealed context. Required uses can relate several imported
instances; sealing the wrapper retains their joint restrictions.

## Re-exporting through spreads

```text
Application = module ApplicationModule {
  ...(import Utilities);
  helper = ?x => x;
};
```

A body spread contributes the selected associations to the exported interface.
The imported instance is created once, preserving sharing across its associations.
It does not introduce their keys as unqualified lexical names. Bind an import to
an alias when local code needs qualified access; `...Alias;` can then re-export it.
A spread must yield associations; unresolved contributions remain symbolic, and
proved non-association contributions are invalid rather than invented bindings.

Local declarations and other spreads can overlap contributed keys. There is no
implicit override: all contributed associations remain, potentially making a key
multivalued. A local reference to a declared name follows the lexical rules above;
lookup through the finished interface sees every contributed association.

Repeated declarations and established key collisions produce diagnostics requiring
explicit acknowledgement for intentional overlap. Diagnostic provenance should
identify both contributors. Potential symbolic overlap is distinguished from a
proved collision. Acknowledgement syntax is deferred to the diagnostic/pragmas
specification; it does not change values or select a winning declaration.
Programmers can use explicit prelude projection, renaming or override operations
when that is their intended meaning.

## Source resolution and remaining external contracts

The project maps qualified static namespaces to files. Static aliases use ordinary
binders, for example `ListFactory = Structures.List;`, without module instantiation.
Each qualified namespace has one defining file; children may reside in different
files. Reopening a single namespace body across files is not included.

Manifest syntax, runtime effect policies, general
diagnostic acknowledgement syntax
belong to their respective specifications. They do not require another module
syntax form. The sealed-context and nominal-ownership contracts remain mandatory
regardless of file layout or chosen implementations.

## Failed named bindings and testing direction

If a bound initializer is proved to produce no values, implementations should
report that the name received no value. This diagnostic does not depend on an
explicit assertion. A successful initializer returning `{}` is not such a failure;
an unresolved initializer must not be reported as proved empty. The ordinary
case has a static warning; required proof/checking boundaries may separately
reject failure under their stated contracts.

Basic testing uses [annotations](annotations.md), including `@check.equal`,
`@check.empty` and `@check.residual`. They observe isolated contexts without
refining or filtering module outputs. Disproved and unresolved checks remain
separate diagnostics; tooling chooses advisory or build-failure policy.

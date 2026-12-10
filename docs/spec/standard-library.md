# Standard library visibility and relation combinators

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Decision: explicit imports

The language family has no implicitly imported prelude. A module using standard
library relations imports the library through ordinary module syntax:

```text
Application = module ApplicationModule {
  P = import Standard.Prelude;
  pipeline = P.then({3 => 5}, {5 => 7});
  answer = pipeline(3);
};
```

`Standard` is a project dependency root, supplied explicitly by project/dependency
configuration. Its filesystem resolution, packaging and versioning are separate
contracts; the language does not invent a search path or silently inject that
root into every project. Bootstrap fixtures may declare the static catalogue in
their source bundle until dependency loading is implemented.

No `NoImplicitPrelude` pragma or equivalent suppression switch is needed.
Library names are ordinary lexical names, not keywords. Qualified calls make the
origin of operations visible. A programmer can bind a local alias explicitly or
use the existing spread/re-export mechanisms; neither is an automatic import.
Ordinary imports preserve nominal identities and follow the same sealing and
freshening rules as other modules. Standard modules receive no exemption.

This policy avoids hidden dependencies and makes replacement libraries and
incremental compilation boundaries explicit. An editor may offer an import edit;
it must not change name resolution invisibly. The older prototype's built-in
operators retain their existing semantics until that implementation is retired.

## Initial relation API

The initial candidate source is `library/next/relations.exfol`. It exposes a
static `Standard.Prelude` module with these higher-order relations:

| Relation | Lookup behavior |
| --- | --- |
| `P.identity(x)` | Return x |
| `P.then(f, g)(x)` | All g(y) for every y returned by f(x) |
| `P.else(f, g)(x)` | All f(x) outputs if any exist; otherwise all g(x) outputs |
| `P.converse(f)(y)` | All x such that f(x) returns y |

These names are defined in Exfol, not primitive host operations. The comma call
notation supplies one indexed product argument to `then`/`else`, not two
independent application arguments. `P.then(f,g)` composes in the order g after f.
`else` is left-domain-biased, not set union and not a request to take only one
left result. A returned empty relation value counts as a left success.

The definitions now pass all 28 current acceptance cases through general closed
module execution, finite inverse input-position solving and scoped reconstruction.
This is not a claim of general synthesis or arbitrary inverse-solving support.
A host implementation of these operators is not a valid way to satisfy additional
next-version library acceptance tests.

## Testing and support boundary

`next-prelude-tests` has two layers:

- End-to-end fixtures use the explicit `Standard.Prelude` import and ordinary
  module interfaces. Import execution is required; all current import cases pass.
- Core capability cases use the exact parsed library definitions, without an
  import wrapper, to distinguish solver/reconstruction gaps from the module gap.
  This is test isolation, not a replacement implementation of imports.

Both require successful behavior where specified. Tests must not be marked pending
or rewritten to accept unsupported errors. Failure lists distinguish module,
inverse-solving and reconstruction gaps from regressions in supported lookup.
A genuinely incomplete observation must never be presented as proved failure.

Runtime I/O requests use fresh tags defined in ordinary modules and an explicit
driver registration by nominal identity, as recorded in the
[parity sprint contract](../parity-sprint.md). Optional future fixed-name registry
annotations do not change nominal equality or require a break to existing libraries.

Bootstrap `Rec.*`, `Text.*`, `Data.source` and `IO.*` currently resolve as runtime
hooks in the executable slice. They are an implementation boundary, not evidence
of an implicit standard-library import or a final exception to this policy.
Their eventual public exposure belongs to the prelude/kernel migration.

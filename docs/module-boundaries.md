# Module boundaries and free variables

Ordinary sealed imports, separate compilation and source-dependency graph builds
have a first implementation.
Generative imports use `import new Alias from "path"`. Lexical namespace blocks alone are not import
instances. The implementation seals all selected exports in one reusable source
expression and instantiates that expression once per import.

## Using the first implementation

```sh
./scripts/dev compile examples/modules/config.exfol examples/modules/config.exfolm
./scripts/dev eval examples/modules/main.exfol
```

The result is `[[5, 5], [6, 6]]`. Import syntax is
`import Alias from "relative/path.exfolm"`; paths are relative to the importing
source file. Explicit artifact imports do not need dependency source. The evaluator
receives decoded artifacts explicitly and never reads dependency source. The
browser has a bundled sealed-module example; a general import-file editor/upload
interface is not implemented. Missing artifacts report a compiled-dependency error.

A source import instead uses `import Alias from "relative/path.exfol"`. Running
`compile` on the root builds these source dependencies recursively, writing an
adjacent `.exfolm` for each dependency before checking its importer:

```sh
./scripts/dev compile examples/modules/source-imports.exfol examples/modules/source-imports.exfolm
./scripts/dev eval examples/modules/source-imports.exfol
```

The result is `[5, 6]`. `eval`, `check` and inspection resolve source import names
to the already compiled adjacent artifacts; they do not rebuild or execute
dependency source. Run `compile` again to incorporate source changes. An explicit
`.exfolm` import is loaded directly and never triggers a source build. Other
artifact filenames are likewise treated as artifacts. Paths are resolved from
the canonical importing source location, including when the root is a symlink.

By default compilation exports all value bindings, including qualified namespaces
and imported re-exports. Optional trailing names select roots, for example
`./scripts/dev compile config.exfol config.exfolm value pair read`. Hidden logical
variables and their constraints remain bound in the joint expression. There is
no source-level export declaration yet.

The versioned artifact contains export names, jointly reconstructed source and
exact cache inputs. It is a prototype format, not a stable ABI. Recompiling with
unchanged source, selected exports and consumed dependency interfaces reuses it
byte-for-byte, including nominal identities. Dependency cache provenance is
excluded from the consumed interface: changing a dependency's source without
changing its exported expression/context does not rebuild the importer. Changed
interfaces invalidate affected dependents. The explicit `compile` command builds
the finite source-dependency graph, memoizes shared dependencies per invocation,
and reports canonical-path cycles. It is not a background watcher.
Declaration tag persistence across changed-source rebuilds is not yet guaranteed;
unchanged cache loads/imports never regenerate tags.

`Exfol.Evaluator.sealModule` / `sealModuleExports` produce artifacts after source
checking. `evaluateProgramWithModules` accepts a dependency map. `Exfol.ModuleArtifact`
encodes/decodes the checked syntactic envelope. Import validates reconstructed
shape and scope with effects disabled; the envelope is not proof of arbitrary
claims. A hand-built artifact cannot capture importer names or obtain a `new`
effect provider. Failed required exporter checks cannot be deferred to importers.

Seal a module's exported logical context when its exports are established. Retain
the complete joint constraints, including unresolved obligations and variables
mentioned only by constraints. Sealing closes the context against later importer
updates; it does not require deciding every obligation or making values concrete.

Constraints have immutable value semantics. An importer refines its own instance
by constructing a new constrained result. It cannot mutate the exporting module's
context or affect another importer through shared solver state.

## Separate and incremental compilation (ordinary first pass implemented)

The module boundary also bounds backward constraint propagation. Within a module,
later uses may refine a named result's shared free variables. A fresh variable
introduced only for one call remains local unless it escapes in a retained result;
it does not by itself require a module-wide binding. Across an import boundary,
uses refine the importing module's instance, never the compiled dependency.

Compile a module against sealed dependency interfaces without inspecting its
importers or requiring whole-program constraint collection. An interface must
retain exported values, their complete joint context and residual obligations,
and nominal identities needed to preserve meaning. Required checks in the
exporting module must satisfy their checking policy at that boundary; a later
importer cannot repair an unproved required check or an inconsistent definition.
Sealing a legitimate residual value does not assert that every assignment works.

Support incremental compilation by tracking source and dependency-interface
changes. Reuse unchanged compiled modules; invalidate affected dependents when
their consumed interface changes. Cache artifacts must preserve logical scopes,
cross-export correlations, and established nominal identities rather than share
mutable solver state or regenerate tags merely on cache load. The initial format stores exact compilation inputs instead of hashes; consumed
interfaces contain exported names and the jointly reconstructed expression,
without the dependency's own cache-input history. Cross-rebuild allocation
persistence and a scalable interface fingerprint remain design work.
Whole-program optimization may be optional, but must not be necessary for correct
compilation or checking.

Every import boundary instantiates the complete exported context with fresh
logical variables. Explicit re-exports also refresh their logical context rather
than expose the dependency's variable identities. Preserve sharing and correlations
among all bindings in one exported/imported context: freshen the context as a
whole, never each variable occurrence or each exported binding independently.
Each explicit import instance has an independent fresh logical context, even
when another instance imports the same module. This permits importing a module
under different qualified names and refining its exported variables differently.
References and aliases of an existing instance preserve sharing. Independence
comes from instantiation, not from a change in spelling or qualification.

Refining an instance specializes every exported value and call that depends on
its logical variables. For example, constraining an exported configuration
variable must also constrain an exported relation that captures it. The compiled
interface must preserve those dependencies and their complete joint constraints;
retaining a previously selected result alone is insufficient. This provides
parameterized-module behavior through relational refinement without mutating or
recompiling the exporter. It does not guarantee that every parameter becomes
concrete.

For example, if a dependency exports `x` and `pair = [x, x]`, one importer can
refine its instance to `x = 5` and another to `x = 6`, independently. In each
instance, both elements of `pair` still refer to that instance's `x`. If modules A
and B explicitly re-export values from a shared dependency D, a consumer importing
A and B receives independent logical contexts for those two paths. The shared
dependency must not introduce hidden logical-variable aliasing between the paths.
This diamond-dependency example does not authorize cyclic module execution.

## Nominal identity and generative imports

Ordinary imports and re-exports preserve existing `new` tag identities. Distinct
ordinary instances have independent logical variables but compatible nominal
data families. Aliases likewise preserve tags. Structural normalization must not
merge distinct nominal declarations.

`import new Alias from "path"` explicitly creates a generative instance.
A generative instance freshens the whole logical
context and allocates fresh identities for that module's own `new` declarations.
Replace each such identity consistently throughout the instance, including
private values, captured relations, and exported constructors and recognizers.
Do not allocate separately for each export or reference. Tags obtained from
dependencies remain unchanged unless those dependencies are themselves explicitly
instantiated generatively. Blindly replacing every tag reachable from an export
would incorrectly replace dependency-owned identities.

One `new` primitive is sufficient for this direction: module instantiation policy
determines whether an existing declaration identity is reused or a new instance
of that declaration is allocated. A second symbol-generation primitive is not
currently required. Artifacts record ownership of source-local allocations.
Restored tags and tags allocated by generative dependency imports are not owned
by the importing module. Identity persistence across edited-source builds remains deferred.
Repeated references, aliases, rechecking, and cache reuse must not accidentally
create another generative instance or replay its allocation.

| Operation | Logical context | Nominal tags |
| --- | --- | --- |
| Reference or alias an instance | Shared | Preserved |
| Ordinary import instance | Freshened as a whole | Preserved |
| Generative import instance | Freshened as a whole | Fresh for local declarations; dependency tags preserved |

## Architectural guidelines

These guidelines apply to ordinary and generative imports:

- Preserve correlations within a component while making independence between
  instances explicit. Freshening each export independently breaks its internal
  relationships; sharing one context across independent instances creates an
  unintended constraint channel.
- Use ordinary imports when independently configured components should exchange
  values from the same nominal data family. Use generative imports when distinct
  local constructor or selector identities are intentional. Nominal separation
  is not enforced isolation: the importer can deliberately bridge instances.
- Put intentionally shared protocol tags in an explicit dependency. Generative
  consumers preserve those dependency tags, making shared identity visible in
  the architecture rather than implicit in literal spelling.
- An importer choosing generative separation supplies any desired marshalling.
  Conversion is not automatically guaranteed. Use constructor-aware adapters:
  replacing every matching tag in arbitrary nested data or relation interfaces
  can change unrelated values, and some interfaces may not admit a useful bridge.
- Keep colon-prefixed literal labels out for now. Strings already provide
  structural agreement by spelling; imported nominal tags provide explicit
  identity agreement. Neither requires a separate compile-time label category.
  A globally fixed label would remain shared through generative instantiation,
  adding a third identity policy that can make intended separation less clear.
  Such labels can serve standardized protocols, but no demonstrated need currently
  justifies them alongside strings and dependency-owned tags.
- Treat instance creation as a semantic event, not a byproduct of evaluation or
  caching. Refinement narrows the same instance's possibilities; it does not
  replace fixed definitions, restore eliminated branches, or repair an exporter
  that failed its required checks.

Ordinary module-transfer tests cover independent importers,
diamond re-exports, preserved cross-export correlations, independent repeated
import instances, shared aliases, call specialization through captured variables,
retained unresolved obligations, and preserved ordinary-import tags. Generative tests cover distinct local tags across instances, consistent constructor and
recognizer identities within an instance, unchanged dependency tags, deliberate
bridges, and allocation stability under repeated reference and cache reuse. Raw evaluator values
and displayed variable IDs remain session-local; they are not an alternative
cross-session transfer API.
Compilation tests must also compare clean and incremental builds, confirm reuse
of unchanged modules and invalidation after relevant interface changes, and show
that importer refinements never trigger reanalysis of the exporting module.

## Termination and representation

Import parses one finite expression and uses existing terminating construction
and constraint merging. The evaluator never recursively loads source or retries a solver to
a fixed point. The CLI build driver separately walks a finite graph of source
imports, canonicalizes paths, rejects active-stack cycles (including symlink
aliases), and memoizes completed build requests. Each uncached module is checked
against sealed dependencies. No cross-module solver fixed point is introduced. Multiple export alternatives receive a shared hidden discriminator
so distributing tuple fields into bindings cannot manufacture cross-branch
combinations. All exports from an import share that context; a second import
allocates independently. Finite branch products may still be expensive.

Module tests cover independent imports, selected exports with hidden variables,
correlated concrete alternatives, captures, diamond re-exports, negative
constraints, nominal literals, empty exports, scope rejection, and source round
trips. Process tests remove dependency source before import, preserve cached fresh
tags, reject invalid exporters, and compare changed-dependency incremental outputs
with a clean build. Source-graph tests cover shared diamond dependencies, nested
paths, direct/mutual/symlink cycles, affected-dependent invalidation, unchanged
siblings and source-only dependency edits. Artifact writes use adjacent temporary
files and atomic rename; failed validation leaves the previous root artifact
untouched. Stable declaration tags across edited-source recompilation and a
stable artifact ABI remain follow-ups.

## Prototype versioning boundary

Durable cross-version serialization is deferred and must not delay prototype
modules. Round-trip reconstruction may assume the extraction scope and reference
its existing qualified symbol bindings. It does not need to locate symbols from
an older program version in a newly compiled scope. Ordinary imports/cache loads
preserve artifact identities; edited-source rebuilds may allocate new constructor
symbols and invalidate affected dependents. No declaration-lineage tracking or
automatic compatibility promise is required now. Data/program archives,
serialization schemas, content-addressed references and migration relations remain
[future versioning work](open-questions.md#durable-serialization-and-versioning-backlog).
Scope-relative reconstruction may remain the default for later interactive
tooling too. Durable program serialization does not yet imply that inspection
itself must produce an archive; that interface decision awaits the versioning
design. The current raw tag literal remains a legacy implementation detail to replace in
programmer-facing inspection with scope-aware binding references.

## Generative implementation boundary

Version 2 artifacts include nominal ownership metadata. Ordinary imports also
accept version 1 artifacts; generative imports reject artifacts with unknown
ownership and request recompilation. Source compilation upgrades those artifacts.
Instantiation first restores the sealed expression with allocation disabled, then
allocates one replacement per owned tag and simultaneously substitutes throughout
values, captures, guards, relation keys and joint constraints. Importer constraints
and dependency-owned tags are preserved. The traversal and allocation list are
finite; no lookup fixed point or retry loop is introduced.

This is construction-time nominal allocation, not a general runtime effect
system. References and cache loads preserve an existing instance. Re-evaluating
a source-level generative import creates a new instance. The source graph driver
handles both import forms; `examples/modules/generative.exfol` demonstrates
separated constructors and independently refined exports.

# Module boundaries and free variables

This is the accepted policy for future imports and exports. The current evaluator
implements lexical module namespaces, but not module import/export syntax or this
instantiation behavior. Scoped constraint bundles provide the freshening mechanism.

Seal a module's exported logical context when its exports are established. Retain
the complete joint constraints, including unresolved obligations and variables
mentioned only by constraints. Sealing closes the context against later importer
updates; it does not require deciding every obligation or making values concrete.

Constraints have immutable value semantics. An importer refines its own instance
by constructing a new constrained result. It cannot mutate the exporting module's
context or affect another importer through shared solver state.

## Separate and incremental compilation (required, not implemented)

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
mutable solver state or regenerate tags merely on cache load. Interface format,
fingerprints, and allocation persistence remain implementation design work.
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

Support generative module instantiation as a separate, explicit import form;
concrete syntax is undecided. A generative instance freshens the whole logical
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
currently required. Exact allocation lifetime, declaration ownership in compiled
interfaces, and identity persistence across builds remain implementation questions.
Repeated references, aliases, rechecking, and cache reuse must not accidentally
create another generative instance or replay its allocation.

| Operation | Logical context | Nominal tags |
| --- | --- | --- |
| Reference or alias an instance | Shared | Preserved |
| Ordinary import instance | Freshened as a whole | Preserved |
| Generative import instance | Freshened as a whole | Fresh for local declarations; dependency tags preserved |

## Architectural guidelines

These are emerging design guidelines, not claims that imports are implemented:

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

Before module transfer is implemented, tests must cover independent importers,
diamond re-exports, preserved cross-export correlations, independent repeated
import instances, shared aliases, call specialization through captured variables,
retained unresolved obligations, and preserved ordinary-import tags. Generative
tests must cover distinct local tags across instances, consistent constructor and
recognizer identities within an instance, unchanged dependency tags, deliberate
bridges, and allocation stability under repeated reference and cache reuse. Raw evaluator values
and displayed variable IDs remain session-local; they are not an alternative
cross-session transfer API.
Compilation tests must also compare clean and incremental builds, confirm reuse
of unchanged modules and invalidation after relevant interface changes, and show
that importer refinements never trigger reanalysis of the exporting module.

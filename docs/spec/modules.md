# Module semantics

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Purpose and status

Modules support code reuse, lexical organization, separate checking and incremental
compilation. Their exported interfaces are ordinary relations. Module boundaries
establish scope and instantiation rules without introducing a new category of
ordinary values.

This specifies the language-family contract with [source syntax](declaration-syntax.md)
and a shared grammar. It carries forward the prototype's sealed-context and
nominal-identity
policies. The prototype's implemented forms and artifact limits remain documented
in [module boundaries](../module-boundaries.md). Statements here concern the family
design; they do not claim a new implementation.

## Definitions, instances and interfaces

Modules build on [namespace construction](namespaces.md): a lexical construction
that yields an ordinary export relation. Parameterized namespace construction is
ordinary higher-order evaluation; sealing and importing add explicit boundaries.

A module definition consists of local declarations, declared dependencies,
namespace bindings, interface selectors and the obligations established by their uses. It establishes
a lexical scope. A file is a source container, not intrinsically a module.

A sealed module retains the checked exported values together with their complete
joint logical context, remaining symbolic obligations, captured private values,
and nominal identities and ownership needed for instantiation. Sealing closes
lexical and refinement scope; it does not require all values to be concrete.
The sealed representation is compilation machinery, not an additional ordinary
value kind. A physical artifact format is outside this contract.

A module instance is a particular instantiation of that sealed context. Its export
interface is a relation from export keys to exported values. A single exported
value may itself be a product, choice, association, relation, symbol or symbolic
expression. Looking up an export does not implicitly select alternatives from a
choice stored as its value.

An export interface is an ordinary choice of associations. The module instance
also establishes the shared logical context in which those associations are
interpreted. It is incorrect to reconstruct each exported binding independently
and lose that context.

## Lexical scope and exports

Local names resolve lexically. Dependencies become available through explicit
bindings; imports cannot resolve private exporter names against importer scope.
Closed lexical resolution is the default. Local references resolve to their
lexically established bindings, including explicit symbolic logical bindings;
they do not implicitly dispatch through a subsequently modified interface.
Known local definitions are resolved when encountered under the declaration's
binding rules. This does not introduce forward-reference or recursive-definition
semantics. Overlaying a replacement export does not rebind captures in other
exports. Ordinary local references therefore require neither open recursion nor
`this`.

Qualified access identifies an export by its ordinary string member key.
`M.run` looks up `"run"` in `M`; it does not use a fresh symbol associated with
the declaration. Binding names, export keys and fresh nominal values are distinct
concepts. Independent modules can therefore implement the same string-keyed
interface without sharing nominal export-key declarations.

Every namespace binding is exported. Applying an explicit interface selector
establishes the supported selected interface at the sealing boundary. A plain
predicate selector does not automatically project away other keys: restriction
must be part of the chosen interface operation. There is no separate implicit
private/export distinction between namespace declarations.

The selected interface supplies the roots of the sealed context. Private definitions reachable from
those roots remain represented as captures or hidden bindings where necessary.
Unexported names are unavailable to lexical lookup by the importer. Privacy is
name visibility, not a promise that an inspectable relation conceals its structure.
A private symbol or internal definition may be discoverable through an exported
value that contains it. Interface restriction is an API convention, not an
enforceable abstraction barrier against inspection. Depending on discovered
internals is an accepted potential footgun: those internals carry no compatibility
promise. Future pragmas or provenance-based diagnostics may warn about such
dependencies; those diagnostics must not change value semantics. Their detection
and syntax are not specified here.

An exported empty choice is a present export with value `{}`. An absent export
key is a failed lookup. Those cases must remain distinct. Likewise, an unresolved
export must not be silently omitted merely because analysis cannot finish it.

Required obligations are checked according to the member's checking contract
before sealing. An importer cannot repair an inconsistent exporter or retroactively
discharge an obligation that had to be proved at the export boundary. Obligations
allowed to remain symbolic are retained explicitly without asserting their truth.

## Import and alias identity

The [sealing and instantiation contract](sealing-and-instantiation.md) gives
explicit context-closure and simultaneous-renaming rules for these operations.

An import explicitly creates an instance. Two import occurrences create independent
logical contexts even when they refer to the same sealed definition. References
and aliases to one existing instance preserve its shared context; changing a
qualified name alone does not instantiate anything.

Freshening must operate on the entire exported context at once. It preserves
sharing, correlations, retained constraints and captures among exports, including
variables mentioned only in constraints or hidden bindings. It must not freshen
each occurrence or each export separately.

Required uses in an importing module may refine its instance. Refining an export
also refines every exported relation that depends on it. Refinement narrows the
permitted assignments, never expands them, chooses an arbitrary witness or
mutates the sealed dependency. Inspection uses immutable copies rather than
adding requirements to the lexical program.

For example, a module exporting a logical variable and a product containing that
variable twice must preserve both occurrences as the same variable. One instance
may refine it to 5 and another to 6. Each product then reflects its own instance's
refinement. The exporter need not be recompiled for either use.

Explicit re-export boundaries retain joint dependencies while refreshing their
logical scope. In a diamond dependency graph, independently imported paths must
not alias mutable logical state merely because they share a dependency. Nominal
identity follows the separate rules below.

## Ordinary and generative instantiation

| Operation | Logical context | Nominal identity |
| --- | --- | --- |
| Reference or alias | Shared with existing instance | Preserved |
| Ordinary import | Freshened jointly | Preserved |
| Generative import | Freshened jointly | Fresh for owned declarations; dependency identities preserved |

An ordinary import preserves established symbol identities. Independent logical
configuration therefore does not prevent exchanging data from the same nominal
family.

A generative import allocates one replacement for each nominal declaration owned
by the instantiated module. Replacement is consistent through exports, captures,
constraints, keys and private data retained in the interface. Repeated references
to the declaration receive the same replacement within that instance. Distinct
instances receive distinct replacements.

Dependency-owned symbols remain unchanged. This includes symbols obtained through
a generative dependency import: they do not become owned by the importing module.
Ownership must be retained explicitly rather than inferred from reachability.
Re-instantiating a nested generative dependency, instead of preserving its sealed
instance identities, would be an additional policy not selected here.

References, inspection, final checking and cache loading do not create additional
instances or replay symbol allocation. Performing a new explicit generative
instantiation is a new allocation event. Loading a module must not execute
external runtime effects. Construction-time nominal allocation is separate from
runtime effect requests stored as exported expression data.

## Relational operations on interfaces

Any relation can be used as an interface value. That does not make it a sealed
module definition or give it dependency, ownership and compilation metadata.
An explicit sealing operation through an interface selector establishes a new
module boundary; import operators may perform this operation. Shape alone does
not establish a sealed definition, and plain selector application outside a
sealing boundary does not implicitly allocate a module instance.

Composition, union, converse, selection and other ordinary operations act on an
interface according to their relational definitions. Their results are ordinary
relations. They do not implicitly import dependencies, create fresh scopes, seal
new modules or allocate new nominal identities. Captured logical dependencies
remain shared with the original instance unless explicitly instantiated again.

This permits interface adaptation, renaming, selection and combination through
prelude relations. Combining interfaces with overlapping export keys follows the
chosen relational operator; it must not silently apply a special module merge
policy. Converse may produce multivalued relations and need not resemble a
name-to-value interface.

## Contracts and interface restriction

A higher-order selector can constrain a module interface. A projection can remove
exports from its public interface; an adapter can rename exports or transform
their conventions. These are distinct operations. Predicate selection alone does
not hide unmentioned exports. A wrapper may project and re-export an interface
to communicate which exports the author supports, without preventing inspection
of retained internal definitions.

Both authors and importers may apply contracts. Author obligations required at
sealing are established there; importer contracts refine only their instance.
Combining contracts must constrain the same instance and preserve joint logical
correlations, rather than create independent instances for each contract.

## Deferred open modification

Open recursion and a dynamically rebound `this` are not required for this module
model. No evaluation meaning for `this` is added by this draft.
Any future experimental self-dispatch execution belongs to a separately selected
specialized evaluator over symbolic requests, not implicit core module lookup.
Interleaving that evaluator with induction cannot bypass mandatory termination,
finite representation or monotone refinement. See
[the open-recursion boundary](../open-questions.md#open-recursion-and-the-mandatory-termination-boundary).

A future alternative is a module-valued logical variable constrained by several
components until enough of its interface is inferred for use or instantiation.
This may support open assembly without changing closed lexical references into
implicit dynamic dispatch. Its interaction with sealing, dependency resolution,
negative constraints, nominal ownership and termination remains undesigned.
In particular, it does not yet authorize importing arbitrary unresolved relations
or creating cyclic build dependencies. Defer this feature until a motivating use
case warrants specifying it.

## Nesting and source organization

The design should permit multiple module definitions in a file and lexical
nesting. These are source-organization features, not additional value categories.
Exporting a nested interface exposes an ordinary relation as an export value.

Lexical nesting alone must not silently create an instantiation boundary. A nested
scope may refer to enclosing bindings; a separately sealed nested definition must
retain those dependencies explicitly. The [syntax contract](declaration-syntax.md) marks module construction and import
explicitly. Qualified access selects the stored member and never creates an
instance. Nominal ownership in separately sealed nested definitions still needs
a precise source-allocation rule.

## Separate and incremental compilation

A module is checked using its source and sealed dependency interfaces, without
collecting requirements from importers. Importer refinements affect only the
importer's instances. Whole-program analysis or optimization may be offered but
must not be required for ordinary module compilation.

Dependencies form a finite acyclic graph in the initial contract. Cycles are
reported rather than introducing recursive module execution or a solver fixed
point. Each interface reconstruction and freshening traverses finite retained
structure. Symbolic obligations remain symbolic when the mandatory terminating
solver cannot resolve them.

Implementations may cache checked modules. Cache reuse preserves meaning,
correlations, nominal identity and established instance identity. Changes to a
consumed interface invalidate affected dependents; source-only changes preserving
that interface need not. Fingerprint algorithms, artifact formats and filesystem
resolution are implementation choices. Allocation and dependency identities must
be accounted for in deciding whether an interface really is unchanged.

## Inspection and versioning

Exported relations obey the common inspection round-trip contract: reconstruction
preserves meaning in the extraction scope and a second round trip preserves the
canonical representation. Qualified bindings may supply existing nominal symbols.
Inspection must retain correlations across exports rather than print unrelated
fresh variables for shared bindings.

Durable cross-version identity, program archives, migration and stable serialization
formats are deferred. Edited-source rebuilds may change nominal declarations and
invalidate dependent interfaces. No claim of compatibility across arbitrary
rebuilds follows from a scope-relative inspection round trip.

## Recorded decisions

- All namespace bindings are exported; interface restriction is explicit.
- Namespace keys may have multiple outputs. Repeated declarations are permitted;
  collisions require diagnostic acknowledgement without changing the relation.
- Sealing is explicitly requested through an interface selector. Import operators
  can perform that sealing as part of establishing the boundary, but cannot offer
  unsealed imports whose constraints flow back into dependency compilation.
- Refinement after import is permitted. A wrapper imports independent contexts,
  relates their variables locally, and seals/re-exports the correlated result.

The [syntax contract](declaration-syntax.md) specifies binders, body spreads,
module expressions, ordinary and generative imports, and selector application.
Export-key representation, nested allocation ownership, package manifests and
warning acknowledgement remain separate contracts.

## Parameterized module construction

The agreed direction uses ordinary association parameters and a module body on
the right-hand side:

```text
(?p1, ?p2) => module ModuleName {
  first = p1;
  second = p2;
}
```

The [grammar](grammar.md) includes this form; it is not a prototype parser feature.
The association takes one product argument. Its parameters are
available in the module body through lexical capture; module construction must
retain their correlations. It does not introduce a separate function-parameter
syntax for modules. A one-parameter generator can use `?p => module Name { ... }`.

The named body supplies module-local declarations. Its internal name provides
qualification and diagnostics, not a global registration or a recursive self
value. An explicit import can apply a generator and interface selector before
sealing and instantiation, without binding intermediate results. Argument identity
and correlations survive specialization. See [import syntax](declaration-syntax.md).

## Import placement and static definition resolution

Import is an expression, commonly bound as `Name = import target;`, permitted
within a module body or an
ordinary namespace nested in a module. It uses that module's refinement context.
An import inside a module body on an association RHS occurs when the generator
is applied, not when its association definition is stored. Expression positions,
including `...(import target)`, admit imports when a
module context is present. Static namespace top-level expressions do not.

A static namespace introduces no logical refinement context and therefore cannot
perform context-creating module imports at its top level. The project makes closed
interface selectors, generators and other definitions available through static
namespace dependency roots. Lexical aliases may refer to those definitions
without instantiating them. A higher-order definition need not be imported as a
module merely because its arguments or results are modules.

An import target may contain qualified lookups and applications. Dependency
resolution obtains its closed definitions; required intermediate instantiations
and generator applications produce the requested module; sealing and logical
freshening establish the imported instance. The target is evaluated once per
import occurrence, preserving supplied argument identity and joint restrictions.
No intermediate source binding is required. Selecting an existing member is not
by itself an instantiation step. The distinction between sealed definitions,
constructed module results and ordinary relations must be specified by the
import contract, not guessed from a relation's shape.

The alias obeys lexical binding rules. Referring to it reuses the instance; a new
import occurrence requests an independent instance. Like other bindings, the
alias is exposed by default in its containing namespace/module. All imports
retain the sealed dependency boundary: consumers refine fresh instances, never
reopen dependency compilation. General runtime I/O is not executed by import.

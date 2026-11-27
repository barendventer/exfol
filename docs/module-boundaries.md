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

Every import boundary instantiates the complete exported context with fresh
logical variables. Explicit re-exports also refresh their logical context rather
than expose the dependency's variable identities. Preserve sharing and correlations
among all bindings in one exported/imported context: freshen the context as a
whole, never each variable occurrence or each exported binding independently.
Repeated references and repeated imports of the same module within one importing
module reuse that module's import instance.

For example, if a dependency exports `x` and `pair = [x, x]`, one importer can
refine its instance to `x = 5` and another to `x = 6`, independently. In each
instance, both elements of `pair` still refer to that instance's `x`. If modules A
and B explicitly re-export values from a shared dependency D, a consumer importing
A and B receives independent logical contexts for those two paths. The shared
dependency must not introduce hidden logical-variable aliasing between the paths.
This diamond-dependency example does not authorize cyclic module execution.

Freshening applies to logical variables, not nominal tags. Imported or re-exported
`new` symbols retain their existing identities. Ordinary closed values likewise
retain their meaning; instantiation is not a request to rerun allocation effects.

Before module transfer is implemented, tests must cover independent importers,
diamond re-exports, preserved cross-export correlations, repeated-import sharing,
retained unresolved obligations, and preserved nominal tags. Raw evaluator values
and displayed variable IDs remain session-local; they are not an alternative
cross-session transfer API.

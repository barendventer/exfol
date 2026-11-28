# Lexical captures in relation values

A returned relation can contain values or logical variables from its enclosing
association. These remain inspectable relation data, without an executable closure
body. [The example](../examples/captures.exfol) exercises construction and lookup.

```text
constant = {?value => {?ignored => ?value}}
five = constant(5)
assert five(99) == 5

only = {?value => {^(?value) => true}}
onlyFive = only(5)
assert onlyFive(5) == true
assert empty onlyFive(7)
```

An inner input parameter introduces a local binder, even when its spelling
matches an outer parameter. Other occurrences resolve to that local binder,
then the nearest enclosing binder, or introduce a local output/constraint binder
when neither exists. Sibling associations never share binders merely by spelling.
`^(expression)` explicitly resolves an expression in the immediately enclosing
association scope. It works in input positions and nests for more distant scopes.
A dangling enclosing reference is an error. Ordinary names retain lexical lookup.

## Representation and specialization

Private pattern terms distinguish nested scoped association constructors from
references into a parent scope. Local IDs are derived and canonicalized jointly
across input, output and constraints. Renaming/substitution follows parent links
without renaming child locals. Freshening is simultaneous renaming, rather than
recursive substitution: exchanging IDs must not accidentally follow a new name
back into another old binding.

Applying a constructor substitutes the supplied values into its nested data.
Closed captures become ordinary literal values; unresolved session variables keep
their identity and joint constraints. Each call freshens its own local output
variables, but a reference to an existing module variable remains shared. An
inner `new` occurrence is resolved once per structural source occurrence, never
replayed on each call or during final checks.

Required subsequent uses refine captured variables along with their other aliases.
Inspection refines immutable copies. The occurs check follows session-variable
references inside relation data, so neither a direct `x = {0 => x}` cycle nor an
indirect cycle through two relations can create an infinite value. Relation-local
formal parameters are not session-variable dependencies.

## Reusable supporting bindings

`let name = initializer in body` supplies a lexical, nonrecursive expression
binding. The initializer uses the previous environment; the body sees the new
name and can shadow an existing name. A required initializer must have a result;
an empty relation initializer currently requires a different construction outside
this local-binding form. Parameterized rule-body operations, including parameterized
`let` bodies, remain unsupported rather than silently introducing unrelated variables.

The source renderer uses supporting `let ... = free in ...` bindings when several
rows share a hidden variable. It applies a helper relation to those same variables
so all alternatives retain their joint context. Independent existential variables
per row would incorrectly allow two later calls to choose contradictory values.
`^(...)` preserves captured references when printing nested associations. Diagnostic
provenance is excluded from this representation. [Round-trip tests](../test/RoundTrip.hs)
cover correlated alternatives and subsequent calls as well as rendering stability.

## Support boundary and termination

Construction, transport, lookup of first-order inputs, captured scalar guard
arguments, later refinement, cycle rejection and source reconstruction are supported.
Open nested relation input templates and undetermined captured relation keys may
remain residual: the solver does not yet perform arbitrary structural unification
inside relation values. Exclusion targets constructed from formal enclosing
parameters are not yet supported. Parameterized composition/overlay constructors are implemented. Bounded application and
output mapping are implemented; call-bearing targets remain residual. Composition involving unresolved nested
constructors preserves stopped work rather than claiming an empty relation.

All new traversals descend through finite syntax or constructed values. Scope
specialization visits a finite nested constructor once; it never executes its
represented body. Dependency-cycle checking visits a finite variable graph before
recursive refinement. Existing first-order unification still eliminates variables
with an occurs check. Supporting bindings are nonrecursive. No fixed-point loop,
unbounded search or primitive recursive definition execution is introduced. These
arguments guarantee termination, not small intermediate representations.

The general `Core.Association` constructor remains unchecked; this implementation
uses the separate private scoped pattern representation.

## Kind masks and saved enclosing computations

Captured logical variables carry their joint allowed-kind masks through returned
relations and later required uses, including namespaced bindings. An inner input
that shadows an enclosing name receives its own primitive requirements. An
explicit `^(...)` guard refers to the parent variable and cannot restrict the
shadowing child instead.

An explicit enclosing computation can remain unsupported after its operands have
been resolved. Reconstruction compiles that parent expression without eagerly
running a now-closed call. Otherwise reading the emitted source would erase the
original refusal boundary. The saved expression stays inspectable and canonical;
this does not add an evaluator for arbitrary computations inside captures.

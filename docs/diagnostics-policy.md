# Draft diagnostic provenance policy

This is a proposed tooling policy, not an implemented guarantee or a change to
language semantics. Diagnostics should explain narrowing and eliminated
associations without accumulating an unbounded history through dependencies.

## Module boundary

Treat an imported module's established behavior as its starting interface.
Do not automatically propagate the history of associations eliminated while
constructing that dependency. Their absence is part of the imported value;
assuming it was intentional is a diagnostic convention, not proof that the
dependency has no bugs. Tools may offer explicit inspection of the dependency
in its own context instead of attaching its history to every importer.

Record narrowing and refinement attributable to bindings in the module being
probed. Further refinement of an imported value belongs to the caller's
diagnostics even when the affected associations originated in the dependency.

## Parameters and instantiation

A module boundary must not hide eliminations caused by the caller's choice of
parameters. Parameters supplied to a module are defined or instantiated in the
calling context; specializing the module with those parameters can therefore
produce caller-facing diagnostics about eliminated associations inside it.
This includes passing unrestricted logical variables that are subsequently
refined by the caller, not just passing concrete arguments.

Distinguish the dependency's pre-existing elimination history from elimination
caused by this particular invocation or specialization. For example, importing
a previously narrowed relation need not explain its missing associations, but
passing a selector that removes a module's otherwise available branches may
explain those removals at the parameter binding or invocation. Reusing a cached
specialization must not make this explanation depend on whether it was rebuilt.
The detailed provenance representation and cache strategy remain open.

This diagnostic attribution does not reopen a sealed dependency's refinement
context or require whole-program analysis. The caller refines its own instance.

## Size and semantic independence

Module scoping alone does not bound diagnostic volume. Group repeated causes
and apply a diagnostic collection/display budget within each module. Indicate
when explanations have been summarized or omitted; do not invent missing
evidence. Exact budgets and grouping rules remain tooling decisions.

Always preserve semantic constraints, correlations and unresolved obligations
needed to represent the imported or specialized value faithfully. Discard only
explanatory history. Provenance must remain outside relation members and
constraint semantics: enabling, disabling or truncating it must not change
results, equality, failure, checking outcomes or reusable source meaning.

A local diagnostic may report that an imported relation has no matching
association without claiming to know why. Keep proved elimination distinct from
stopped or unsupported reasoning. Warnings and errors established by the
language's checking policy are not silently suppressed by this history boundary.

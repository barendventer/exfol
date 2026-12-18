# Selective diagnostic provenance policy

This is a nonsemantic tooling policy. The initial Next implementation disables
routine branch-refutation traces by default and reports bounded summaries for
completed empty bindings in the outer source environment. Export expectations,
importer acknowledgements and broader context-attributed explanations remain
planned; see [implementation state](agents/work/selective-diagnostics.md).

## Relevant events, not every failed match

Failed branch matches are normal control flow and do not generate default proof
traces. Preserve bounded explanations for total loss of a binding in the module
being checked. No outputs means refutation; a returned `{}` is a successful empty
cloud value, and unresolved work does not prove refutation. The implemented
summary covers only already completed outer bindings, without replay or solving.

The native `probe`/`profile` option `--trace-refutations` enables the bounded
low-level trace explicitly. Collection is disabled at the event producer by
default, not merely hidden by UI grouping. Stop/error diagnostics remain enabled.

Accepted follow-up policy: exporters can annotate nonempty expectations;
importers can explicitly acknowledge particular intentional refutations. These
annotations must be transported as nonsemantic module metadata, with lexical
identity, independent import contexts and reconstruction preserved. They must not
be simulated by evaluating annotation arguments, broad suppression on an entire
import, or semantic-equality keyed caches. Syntax/handlers are not implemented.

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

## Accepted feedback implementation target

The [solver feedback task](agents/work/solver-feedback.md) implements this policy
incrementally. Its shared detailed inspection interface must distinguish semantic
uncertainty, cooperative resource stops, invalid inputs, unavailable source
reconstruction and internal invariant violations. A string explaining a refusal
is not a substitute for retaining the semantic work.

Default presentation limits are 32 diagnostic entries and eight explanatory
frames per entry. Ordering and grouping must be deterministic and truncation
explicit. Diagnostic limits are separate from evaluation and reconstruction
limits. Disabling collection or truncating explanations must not alter semantic
results or the meaning of reusable source.

Explanations report actual operations, retained obligations and dependencies;
they must not infer a proof of absence from inability to solve. Internal errors
remain implementation errors rather than ordinary successful or stopped values.
No diagnostic presentation executes an external effect or replays nominal
allocation. Full implementation and validation status belongs in the work record.

# Module export keys and spread scope

The family specification fixes binder export keys as ordinary strings matching
identifier spelling. `=` retains its lexical binder role; `=>` constructs data.
Qualified lookup uses successive string keys. This supports common interfaces,
projection, renaming and re-exports without fresh nominal export-key identities.

Body spreads contribute export associations, not unqualified lexical binders.
This scope policy is approved; it is not an unresolved choice between implicit
unqualified import and export-only spread. Documentation includes a collision
example showing local scope versus exported alternatives.
Consumers bind an imported module to an alias and use qualified access or explicit
local aliases. Colliding exports retain ordinary multivalued semantics and the
specified overlap diagnostics, not implicit overriding.

## Implementation assignment

Runtime owner `guard_runtime` writes only `src/Exfol/Next/Evaluation.hs`; the
coordinator owns tests, docs, browser integration and all builds. `guard_review`
independently reviews the change. Preserve the existing dirty guard, inspection,
constraint-associativity and policy work. No commit or publication is assigned.

The correction separates retained spread interface data from lexical `Source`
bindings, rather than dropping spread contributions from the environment and
losing them during completion. Repeated explicit binders retain their specified
lexical accumulation independently of overlapping spreads. Pending re-exports,
arbitrary association keys and association rules must not be silently omitted.

Acceptance covers enclosing and local lexical bindings, absent local names, CLI
output, overlapping exports, repeated explicit bindings, namespace spreads,
arbitrary association keys, symbolic association members, correlated free
variables, whole-context imports, pending modules and canonical reconstruction.
Native and actual WebAssembly checks run through pinned Nix with hard bounds.

## Implementation boundary

Private export storage is separate from lexical `Source` bindings. Namespace
reopening retains its actual declaration context, rather than inferring local
names from the exported relation. An explicit module/namespace boundary marker
preserves sealing and import eligibility through stopped work and reconstruction.
Numeric keys, arbitrary string keys, rules and other admitted cloud members
survive export and source reconstruction; no projection to identifier keys occurs.

Established refinement records normalize exported associations jointly. Moving
their restrictions independently into each field of an exported relation could
incorrectly make established fields optional. Nested sealed interfaces keep
independent member boundaries so an unrelated contradiction does not discard
the whole module. Pending projections preserve specialized checkpoints and
already allocated leaves, rather than replaying their source declarations.
Stopped data constructors also retain the admitted refinement world around the
whole checkpoint. A standalone reconstruction test replaces anonymous `free`
allocations with finite candidate choices: this catches an incorrect empty
relation alternative that stable printing alone would miss.

These operations traverse finite declaration histories, work trees, retained
refinement records and existing bounded context normalization. They introduce
neither recursive definition execution nor search over unspecified relations.
Namespace construction history is private metadata, not unfinished user work.

Backward propagation of a key filter through an application with an unfinished
argument remains conservative. For example, filtering `T(?key)` inside a calling
association can remain stopped while an unrelated export is pending. It produces
no invented output, retains reusable canonical work, and finishes after the
pending export is resolved. This is not completed general reverse-solving support.

## Verification

Independent conformance review passed after the final conservative checkpoint
fallback. Bounded pinned-Nix checks pass:

- 849 Next tests, including 69 module, 65 constraint, 67 nominal/I/O and 49 residual cases.
- 582 prelude acceptance/reference cases, 89 original reconstruction cases and 93 doctests.
- 416 actual WebAssembly engine tests after rebuilding the shared evaluator and
  regenerating the browser snapshot.

No GHC warnings were emitted; Nix reports its existing `nixfmt-rfc-style`
deprecation. `git diff --check` passes. No commit or publication was performed.
Overlap warnings and acknowledgement annotations remain planned; the scope fix
itself is implemented.

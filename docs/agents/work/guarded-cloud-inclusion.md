# Guarded cloud inclusion acceptance

Status: implemented finite acceptance; independent actual-diff review approves.
Broad native validation and all 437 actual WebAssembly engine tests pass.

## Scope and ownership

Runtime owner `canonical_runtime` writes `src/Exfol/Next/Evaluation.hs`.
The coordinator owns Exfol fixtures, independent tests, documentation and all
bounded builds/probes. `canonical_review` provides read-only actual-diff review.
Snapshot: `/tmp/exfol-before-guarded-inclusion.hs`; existing dirty work is preserved.
No commit, publication, new primitive or host inclusion algorithm is assigned.

## Supported case

See `test/next-constraints/guarded-cloud-inclusion.exfol`. Cloud membership and
inclusion are ordinary Exfol definitions. The association
`(?x : superset(x, (3, ?y))) => z(y)` binds the whole input while the guard infers
`y`; extra associations are permitted. Output evaluation retains every surviving
joint context, rather than selecting one satisfiability witness.

- `select((3,5,7))` yields exactly `5`.
- `select({0=>3;1=>5;1=>7;2=>9})` yields exactly `5` and `7`.
- `select((4,5,7))` and `select({0=>3})` yield no outputs.
- A known required field whose value is logical can yield a successful constrained
  answer; inspection retains its restrictions and correlation.
- Single negation retains an exclusion, and double negation can recover supported
  positive refinements without a chosen witness.

This extends the finite supported fragment, not complete reasoning about arbitrary
open cloud inclusion or reverse guarded applications. Incomplete reasoning must
not be reported as proved absence. The general stopped-work/refusal boundaries
remain documented in `docs/next-constraints.md` and `docs/next-stopped-lookups.md`.

## Runtime mechanism and invariants

Before matching a guarded target, prepare expression-position local introductions
in its condition: allocate one fresh logical identity per introduction and replace
that introduction with a reference. Preserve the resulting scope across every
matching alternative. Existing evaluation, admission and constructive negation
then derive constraints; no runtime dispatch recognizes the inclusion definition.

Callable associations within a guard establish their own scopes. Lowered tuple
rows remain traversable data. Binder discovery, source reconstruction and canonical
literal comparison use that same distinction. Invocation shadows only the current
association's lexical parameter slots, retaining logical contexts, captured
identities and completed occurrence ownership. Nested callable formals are not
rewritten as outer variables during preimage reconstruction.

A guard on a whole nested callable is reconstructed through the existing callable
constructor elaboration, keeping its condition inside the binder scope. Literal
comparison mirrors that construction; structural inequality shortcuts decline
uncertain guarded forms. General unordered binder comparison remains available
when nested scopes prevent the ordered-pattern shortcut.

Preparation traverses finite syntax, stops at nested callable/module scope
boundaries, and allocates at most once per guard-local introduction per activation.
It does not evaluate the condition or allocate nominal symbols. Existing finite
joint solving and occurs checks provide the refinement. Reconstruction is a finite
scope-preserving traversal; no new recursive execution or global mutable context
is introduced.

## Original-prototype evidence

`test/parity-reference/guarded-fields-original.exfol` applies this inline rule:

```exfol
{?x => ?y where ?x(0) = 3, ?x(1) = ?y}
```

Applying it to `{0 => 3; 1 => 5; 2 => 7}` through the actual prototype CLI returns
`5`. The input is a relation, not the prototype's primitive tuple. Binding the rule
to a separate name first still reports undetermined relation nonemptiness. This is
fixed-field precedent, not a claim of generic prototype cloud-inclusion support.

## Validation

The targeted bounded pinned-Nix constraint suite passes all 84 cases. It covers
scope across chained guards and references before introduction, all solutions,
missing/incompatible fields, fresh calls, nested shadowing and retained outer
captures, returned closures, later refinement in either discovery order,
dependent-only contradiction elimination, CLI execution and stable reconstruction.
A returned guarded callable also retains its literal key identity after reading
its source. Independent static review approves the actual complete increment.

The broader bounded native run passes 920 Next regression cases, 599 prelude
cases, 95 reconstruction cases and 93 doctests, including the self-hosted parser
on its own source. This includes two allocation checks and two explicit
reconstruction invariant cases. No GHC warnings were emitted. Seven added actual
WebAssembly checks cover inclusion, reconstruction and nested guarded callable
key identity. All 437 browser engine tests pass, and the build regenerated the
Site engine snapshot through the normal script. No publication was requested.

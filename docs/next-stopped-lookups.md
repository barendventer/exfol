# Reusable stopped lookups in the next evaluator

The pure probe distinguishes a **stopped lookup** from a successful logical value.
For example, `f=free;` supplies a value for `f`, but inspecting `f(5)` cannot yet
establish whether application produces any outputs. Inspection retains the
already evaluated function, argument and immutable joint context.

The version 1 JSON protocol reports `status: "stopped"`, an empty `values` array,
and a separate `residual` representation when no outputs are established. Mixed
known and pending alternatives use `status: "partial"`, known output previews in
`values`, and a `residual` for the **whole computation**. The previews must not be
combined with that residual as independent alternatives: their shared scope and
restrictions are preserved by the whole expression. The diagnostic message is not part of
that expression. A reusable residual is ordinary Exfol source; no new suspension
syntax or successful suspension value is introduced. Reading and inspecting it
must stop equivalently, with stable source on the second reconstruction.

## Implemented slice

The inspection path follows applications in both function and argument positions,
relation bodies, guarded targets and the generated lexical sharing used by source
reconstruction. A finite saved-work tree retains the enclosing application around
pending operands, with already evaluated values as leaves. It is inspection
machinery, not a successful value passed to the outer relation. Structural work
also retains cloud construction, association keys and outputs, precipitation,
guards, complement and generated lexical sharing.

`{7;f(1)}` remains one unfinished cloud; reporting `{7}` would lose potential
membership. `...{7;f(1)}` instead exposes known `7` and pending application. Both
forms reconstruct as ordinary source. Alternative-specific constraints stay on
their branches while shared logical variables retain one identity. Looking up a
known key need not evaluate an incompatible association's pending output.

A saved partial indexed relation `(f(1),7)` can lose its first row if `f(1)` later
fails. A complete product `[f(1),7]` instead has no outputs in that case. A proved
absent field suffices to refute a complete product even if another field is
pending; this follows the ordinary desugared guard rather than a separate product
matching rule.

For example, `(?ignored=>7)(f(1))` remains stopped while `f(1)` is unresolved.
If the saved unknown is narrowed to `{1=>{}}`, that argument exists and the
continuation returns 7; narrowing it to `{}` instead proves no outputs. An ignored
parameter cannot erase its argument's existence obligation. Likewise `(f(1))(5)`
retains the application of the eventual result. If either application operand has
proved no outputs, the whole application has none. A later operand may refine a
previously unknown callee. Changed saved operands are then reduced from their
cached values: the result can complete, fail, or become a smaller checkpoint.
Leaving an already decidable call marked stopped would break the round-trip
contract.

Logical identities in the saved operands share one reconstruction scope.
Equations and disequalities remain attached to their joint context. Named nominal
arguments use existing extraction-scope references; resolved `new` operations are
not replayed. An unexecuted guarded `new` remains future source and does not
allocate during reconstruction. An anonymous nominal value without a usable binding can report
reconstruction unavailable rather than printing `new` to make a different value.
Strict program/I/O preparation does not accept a stopped lookup as a request.

## Remaining boundaries

Source bindings retain pending work, and ordinary imports freshen the whole
shared logical context. Importer refinement can resume affected exports without
discarding independent exports or replaying allocations. See
[module contexts and examples](next-module-contexts.md).
Generative imports and separately compiled Next artifacts remain future work.
Allocation-free query-stage budget checkpoints are implemented. Declaration,
module and nominal source checkpoints remain required gaps; see
[checkpoint acceptance](parity-sprint.md#query-stage-checkpoint-milestone).
No external effects are executed by inspection.

The saved-work tree is a separate host representation, not an admitted Exfol value.
Reconstruction traverses finite saved operands and contexts without applying the
pending lookup. Generated binders avoid extraction-scope names, preserving nominal
references even when user bindings are named `free0` or `q0`. Tail evaluation consumes the existing finite reduction budget;
occurs checks prevent cyclic substitutions. This preserves mandatory termination,
while the bootstrap's default fuel policy remains a separate parity limitation.

## Builtin references in reconstructed callables

Callable source can retain bootstrap names such as `Rec.run`. Lexical parameters
and captures take precedence over builtin resolution; reconstruction must not
redirect a reference through a shadowing name in the extraction scope. Probe
regressions cover local qualified names, extraction-root shadowing, reapplication
and stable source. This support does not establish reconstruction of evaluated
operation values or captured operation aliases; those remain separate gaps.

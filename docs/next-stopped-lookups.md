# Reusable stopped lookups in the next evaluator

The pure probe distinguishes a **stopped lookup** from a successful logical value.
For example, `f=free;` supplies a value for `f`, but inspecting `f(5)` cannot yet
establish whether application produces any outputs. Inspection retains the
already evaluated function, argument and immutable joint context.

The version 1 JSON protocol reports `status: "stopped"`, an empty `values` array,
and a separate `residual` representation. The diagnostic message is not part of
that expression. A reusable residual is ordinary Exfol source; no new suspension
syntax or successful suspension value is introduced. Reading and inspecting it
must stop equivalently, with stable source on the second reconstruction.

## Implemented slice

The inspection path follows applications in both function and argument positions,
relation bodies, guarded targets and the generated lexical sharing used by source
reconstruction. A finite saved-work tree retains the enclosing application around
pending operands, with already evaluated values as leaves. It is inspection
machinery, not a successful value passed to the outer relation.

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
not replayed. An anonymous nominal value without a usable binding can report
reconstruction unavailable rather than printing `new` to make a different value.
Strict program/I/O preparation does not accept a stopped lookup as a request.

## Remaining boundaries

Pending work inside a product, a cloud member or a guard condition still refuses
when the surrounding computation cannot be represented.
Mixed successful/stopped alternatives and multiple stopped alternatives also
refuse in this slice. These are missing continuation/aggregation capabilities,
not proofs of absence. Budget exhaustion still lacks a reusable checkpoint.
No external effects are executed by inspection.

The saved-work tree is a separate host representation, not an admitted Exfol value.
Reconstruction traverses finite saved operands and contexts without applying the
pending lookup. Generated binders avoid extraction-scope names, preserving nominal
references even when user bindings are named `free0` or `q0`. Tail evaluation consumes the existing finite reduction budget;
occurs checks prevent cyclic substitutions. This preserves mandatory termination,
while the bootstrap's default fuel policy remains a separate parity limitation.

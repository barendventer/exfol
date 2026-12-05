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

The inspection path follows result-position applications, relation bodies,
guarded targets and the generated lexical sharing used by source reconstruction.
Function and argument computations still have to establish their own successful
values before the lookup can be saved. Thus an ignored parameter cannot erase a
pending argument's existence obligation.

Logical identities in the saved operands share one reconstruction scope.
Equations and disequalities remain attached to their joint context. Named nominal
arguments use existing extraction-scope references; resolved `new` operations are
not replayed. An anonymous nominal value without a usable binding can report
reconstruction unavailable rather than printing `new` to make a different value.
Strict program/I/O preparation does not accept a stopped lookup as a request.

## Remaining boundaries

Pending work inside a product, a cloud member, an argument or another non-tail
position still refuses when the surrounding computation cannot be represented.
Mixed successful/stopped alternatives and multiple stopped alternatives also
refuse in this slice. These are missing continuation/aggregation capabilities,
not proofs of absence. Budget exhaustion still lacks a reusable checkpoint.
No external effects are executed by inspection.

The saved lookup is a separate host representation, not an admitted Exfol value.
Reconstruction traverses finite saved operands and contexts without applying the
pending lookup. Tail evaluation consumes the existing finite reduction budget;
occurs checks prevent cyclic substitutions. This preserves mandatory termination,
while the bootstrap's default fuel policy remains a separate parity limitation.

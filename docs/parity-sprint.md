# Next-version parity sprint

The sprint adapts demos through general language capabilities and connects the
next implementation to the CodeMirror playground. The original implementation
remains a separate mode until the remaining migration gates pass. No application
algorithm may be replaced with host code to make a demo work.

## Assignments

| Unit | Owner role | Acceptance |
| --- | --- | --- |
| Closed modules, inverse matching, closure reconstruction | Runtime | All next-prelude-tests; module/capture tests; shared evaluator regression slice |
| Nominal runtime I/O protocol | Runtime + ordinary Exfol library source | Fresh tag allocation injected; explicit registry; no name-based dispatch; pure construction; native pipe/file tests |
| Next browser mode and examples | Tooling | Same Probe API in actual Wasm; separate grammar assistance/drafts; no JavaScript semantics; legacy mode preserved |
| Scope and protocol review | Independent conformance | Review actual changes, extend invariants, report required unsupported gaps |

These are working assignments, not claims of full parity. Record completed
capabilities and current gaps in the transition guide after verification.

## Agreed runtime-symbol contract

Runtime-supported requests use fresh nominal tags declared by ordinary Exfol
modules. Public relations construct ordinary inspectable request data containing
those tags, arguments and continuations. Constructing or importing a request does
not execute external I/O. The selected driver imports/resolves the canonical
module, obtains the actual tags, and explicitly registers the corresponding host
handlers. Dispatch uses nominal identity, never qualified spelling, a string label,
or arbitrary member names discovered in a user's module.

Ordinary imports share the established nominal identities. Generative imports
will deliberately create independent owned tags and require explicit interpreter
registration; unsupported generativity must refuse rather than alias existing
tags. Pure evaluation without an allocation provider cannot manufacture globally
fresh identities. Native/browser providers need cryptographic entropy or an
explicitly injected test source; allocation failure and duplicate identities are
errors, not a reason to retry forever or degrade to weak randomness.

Inspection may reference the bindings in its extraction scope to retain tag
identity. It must not print a UUID literal, silently allocate a replacement tag,
or claim that an unavailable reconstruction has satisfied the round-trip contract.
Module-level documentation and browsing should expose these constructors and
protocol symbols as ordinary members once that tooling is available.

Registry annotations with fixed external names may be added later without
changing existing fresh-tag libraries. They would describe explicit registration
or wire protocols, not make all same-spelled symbols equal. Stable cross-version
serialization/versioning remains deferred. No registry annotation syntax is
introduced by this sprint.

Pure evaluation/inspection hooks and external execution requests may both use
symbol protocols but have separate execution policies. The old bootstrap
IO/Data/Rec string-dispatched operations are migration compatibility machinery,
not the desired standard-library resolution model.

## Delivered and verified slice

Bounded validation passes 582 prelude acceptance/reference tests,
799 Next regression cases and 410 actual WebAssembly cases. CodeMirror has
Next/Original modes and eighteen next-version examples, including shared-variable
inspection. Visual interaction QA remains separate from engine tests.

Structural/module continuations pass all 61 constraint, 44 module, 41 residual
and 58 nominal/I/O examples. Resumed allocations are shared through captured
references and mixed checkpoints; reconstructed source preserves lazy allocation
and canonical second reconstruction. Original reconstruction checks (89 cases)
and executable documentation (91 doctests) also pass. See the
[active work record](agents/work/structural-stopped-work.md).

Inspector queries can introduce local names directly, such as
`cond(false, ?x, ?y)`. Scope resolution precedes hygienic indexed lowering and
preserves nested association scopes. Both successful constrained values and
stopped lookups reconstruct with explicit variable scope. The actual Wasm suite
has 410 passing cases, including the updated partial-evaluation demo queries.

Full parity is not claimed. Ordinary logical export contexts and structural/mixed
stopped continuations are implemented. Guards with known and unfinished
alternatives still need stronger existential coverage. Generative imports, separate
compilation, broader higher-order/inverse solving, quotation evaluation and
budget checkpoints remain gaps. Stopped work exposes ordinary reusable source
through a separate probe outcome; see [the support boundary](next-stopped-lookups.md). The old implementation is
retained. The nominal driver uses `next-run --standard-io`; compatibility named
operations are rejected by that driver and remain isolated to the legacy path.

## Finite prelude construction

`then`, `else` and `converse` remain ordinary relations in
`library/next/relations.exfol`. General finite-domain inference now materializes
finite results at construction boundaries. Tests compare all 256 operand pairs
on a two-value universe for composition and overlay, plus all 16 converses, against
independent finite reference tables. Process fixtures cover imports, captures,
multivalued outputs, empty results, returned empty clouds, relation-valued keys,
identity narrowing and source reconstruction. No host dispatch recognizes these
library names.

Normalization preserves unbounded rules and unresolved logical candidates rather
than choosing witnesses. It avoids speculative `new`/`free` allocation, including
through captured callees and inverse domain discovery. Allocator-count regressions
exercise construction, inspection and actual calls. Atomic application alternatives
have no outputs; they do not abort other successful alternatives.

Full symbolic operator parity remains unfinished. The implementation still uses
a global bootstrap budget, and arbitrary inverse synthesis remains unsupported.
These limitations are separate from the validated finite prelude construction and
ordinary logical module context cases. Qualified pending captures reconstruct
without demanding complete module evaluation; the active work record documents
the scope, sharing and generated-name acceptance checks.

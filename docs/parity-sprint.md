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

Bounded native validation passes 599 prelude acceptance/reference tests and
920 Next regression cases, plus 437 actual WebAssembly engine cases. CodeMirror has
Next/Original modes and eighteen next-version examples, including shared-variable
inspection. Visual interaction QA remains separate from engine tests.

Structural/module continuations pass all 84 constraint, 69 module, 49 residual
and 86 nominal/I/O examples. Resumed allocations are shared through captured
references and mixed checkpoints; reconstructed source preserves lazy allocation
and canonical second reconstruction. Reconstruction checks (89 original and six Next cases)
and executable documentation (93 doctests) also pass. See the
[active work record](agents/work/structural-stopped-work.md).

Inspector queries can introduce local names directly, such as
`cond(false, ?x, ?y)`. Scope resolution precedes hygienic indexed lowering and
preserves nested association scopes. Both successful constrained values and
stopped lookups reconstruct with explicit variable scope. The actual Wasm suite
has 437 passing cases, including the updated partial-evaluation demo queries.

Canonical literal equality now covers supported closed callable structure:
association-local alpha-renaming, unordered clouds, captures and nested scopes,
without symbolic execution or specialist reductions. Callable set consumers remove
only proved duplicates and preserve captured applicability. The Exfol-written
parser still parses its own source under unchanged resource limits. See the
[equality validation record](agents/work/next-canonical-equality.md).

Full parity is not claimed. Ordinary logical export contexts and structural/mixed
stopped continuations are implemented. Guards can now use known answers to prove existence despite unfinished
alternatives, with finite joint-context coverage and retained conditional work.
General coverage remains conservative. Generative imports, separate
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
identity narrowing and source reconstruction. Finite structural preimages also
cover repeated fields, closed captures, relation-valued candidates and set duplicate
collapse. Incompatible repeated fields yield an empty table. Unrestricted projection
and constant-output preimages remain symbolic; an unsupported sibling cannot be
dropped to obtain a finite bound. No host dispatch recognizes these library names.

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

## Recent local corrections

Constraint chains now associate left in both parsers; guarded association
parameters remain scoped across the entire chain. Reconstruction uses ordinary
string-key lookups for nominal extraction paths that cannot be qualified names.
The standard fixes export keys as strings and distinguishes re-export from local
binding. Body spreads now contribute exports without introducing or changing
lexical bindings. Overlaps preserve every alternative. Reopened namespaces,
stopped projections and reconstructed data retain their shared constraints;
see [the implementation and remaining solver boundary](agents/work/module-spread-scope.md).
Overlap warnings and acknowledgement annotations remain planned.
These local changes have not been published to the hosted playground.

## Guarded whole-input patterns and cloud inclusion

Implemented finite acceptance: `(?x : superset(x, (3, ?y))) => z(y)` binds the
whole input, permits additional associations, and propagates the guard's refinements
into `y` before evaluating the output. With identity `z`, `(3,5,7)` yields `5`;
a field with alternatives `5` and `7` retains both. Missing or incompatible required
fields have no outputs. The algorithm remains ordinary Exfol source in
[test/next-constraints/guarded-cloud-inclusion.exfol](../test/next-constraints/guarded-cloud-inclusion.exfol).

The original prototype demonstrates the fixed-field counterpart through inline
application with `where` clauses. A separately named guarded declaration still
fails its nonemptiness check. Next's support uses general guard-local parameter
preparation and the existing joint solver, not a host implementation of inclusion.

Targeted validation passes all 84 constraint tests, including whole-association
scope, negation, call-local freshness, outer captures, nested guarded callables,
later refinement/refutation, CLI execution and reusable source. Broad native
validation and all 437 actual WebAssembly engine tests pass. General open
inclusion and arbitrary reverse guarded solving are not claimed complete. See the
[capability and review record](agents/work/guarded-cloud-inclusion.md).

## Scope-preserving beta-reduction acceptance

`test/NextPrelude.hs` includes the requested construction-normalization case:

```text
(((?q1 => ((q1 ?q2) => q2)) ?q0) => q0)
```

The immediate application can substitute the outer parameter for `q1`, but must
retain the nested association's own `q2` binder and its capture of the outer
parameter. Moving an introduction into the nested scope is not a sound textual
shortcut. The acceptance checks removal of this specific redex and stable reusable
reconstruction. Additional capture/correlation behavior checks are required when
implementing the reduction; this test alone is not a proof of the transformation.

This is a known failing normalization acceptance case, not a regression or a
completed feature. No original-prototype equivalent or currently blocked parity
example has been established: the prototype uses a primitive converse, while
Next expresses converse through a nested association. Schedule the general
reduction with post-parity normalization unless a required prelude/materialization
case demonstrates that it is a parity dependency. Do not broaden literal equality
into evaluation to address it.

Validation: the focused pinned-Nix test compiles and fails on the retained
immediate application, as intended for the missing capability (one case, one
failure; `/tmp/exfol-beta-acceptance.log`). It is not marked pending or treated
as successful refusal.

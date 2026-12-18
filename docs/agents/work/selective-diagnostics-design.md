# Selective diagnostic metadata seam investigation

Owner: runtime architecture investigator. Read-only investigation; no implementation or builds. Assigned writable path is this handoff only.

## Recommendation

Do not claim exporter `@expect.nonempty` persistence from source scanning plus existing `Work` snapshots. That approach can support a deliberately source-local first pass, but it cannot meet the requested completed-module import contract. Use an explicit diagnostic artifact carrier alongside the semantic export, retaining expected export names even when those exports have zero alternatives. A diagnostic payload on the existing `Sealed` wrapper is the smallest practical complete-module seam; it is not sufficient alone without an explicit metadata-preserving accumulation policy and an environment carrier for in-progress modules.

Changing all result APIs to paired semantic/report artifacts is another sound design, but substantially larger: modules are values and may be stored in closures, returned through relations, spread, reconstructed and imported indirectly. A report attached only to the top-level inspection cannot follow those routes. Do not use a table keyed by `Value` equality, by pretty source, or by diagnostic span.

## Evidence

- `bindDeclarationsFrom` currently discards `AnnotatedDeclaration` metadata, and `Core.lower` erases expression annotations.
- Initial `Core.Module` completion and `resumeModule` construct `Sealed (Cloud exports)` from surviving associations. At this boundary declaration syntax and the closed environment disappear. An expected binding with zero alternatives leaves no association from which to recover its expectation.
- `ModuleExports` carries captured environments while incomplete, and import freshening copies that whole context; it is a useful pending carrier, not a substitute for completed-export metadata.
- `sourceIn` reconstructs a completed sealed module from surviving members only. `sourceWork ModuleExports` emits plain `Bind` declarations and also loses original declaration annotations. `futureDeclaration` preserves annotations only for code that has not executed.
- `Value` equality explicitly ignores sealing. Rule equality passes captures through `semanticEnvironment`, while `Environment` and `Work` otherwise derive equality. Merely adding a field to `Environment` contaminates equality unless erased or explicitly excluded.
- Extensive `List.nub`, `literalUnique`, and ordinary cloud set operations identify semantic equals. Equal semantic modules may carry different diagnostic expectations; ordinary deduplication can erase one artifact even if its payload is ignored by equality.

## Concrete carrier and touchpoints

A bounded first contract can support nullary exporter expectation on explicit named module exports, and importer acknowledgement by a lexical qualified path. Store finite `ExportDiagnostics` paths/contracts separately from relation members and constraints. Do not store executable annotation arguments or whole lexical environments inside the closed payload. A nullary expectation has no logical IDs; freshening copies it unchanged. If diagnostic subject IDs are added later, define their own renaming and occurrence identity instead of reusing spans.

1. Add a diagnostic environment field for named expectations/acknowledgements while declarations are being built; exclude it from `Eq Environment` and from `semanticEnvironment`. Update `emptyEnvironment`, `envFromList`, `envUnion`, `envFilter`, `envDelete`, `mapEnvironment`, `renameEnvironment`, and relevant record updates. Preserve lexical shadowing, reopened namespaces, and repeated declaration accumulation deliberately.
2. Capture recognized declaration metadata in `bindDeclarationsFrom` before discarding its wrapper. Unsupported placements and malformed arguments need visible diagnostics, not guessed semantics. `@intentional.refutation(A.member)` must resolve the lexical subject occurrence on an isolated context; it must not evaluate and refine the argument or allocate fresh symbols.
3. At BOTH initial module completion (`Core.Module`) and `resumeModule`, seal the named contracts along with the semantic interface, including names with no surviving rows. Keep baseline construction history out of payloads.
4. Update `Sealed` reconstructing traversals: `semanticValue`, `completionPayload`, `refineExport`, `renameValue`, `materialize`, closure/scope mapping visitors, `project`, `refineStored`, and `normalizeContext`. Every rebuilding branch must retain the payload; value equality, literal matching, inequality proofs, logical-ID discovery, domain traversal, and structural matching ignore it. `importClosed`/`importInspection` preserve contracts on independent freshened contexts.
5. Consume expectations at the caller's binding/refinement observation point. Compare the completed imported baseline and its refreshed caller instance; pending work does not establish refutation. Acknowledgement suppresses only the matched caller-facing warning, never changes the expected export, alternatives, constraints, or unrelated warnings. Imported dependency elimination history remains discarded.
6. Reconstruct metadata explicitly in `sourceIn Sealed` and `sourceWork ModuleExports`. For an expected export now absent, emit an annotated empty-producing declaration (`...{}`), not an empty cloud value. Preserve contracts for surviving declarations and nested paths. Canonicalize annotation emission so a second metadata round trip stabilizes. Existing semantic round-trip assertions cannot detect metadata loss, so add explicit diagnostic artifact checks.
7. Address semantic deduplication before claiming arbitrary value transport: merge compatible diagnostic payloads when semantically equal artifacts coalesce, using a defined finite union policy. A wrapper payload ignored by equality plus ordinary `nub` is lossy. Alternatively constrain/document first-pass handling to a unique named module occurrence and leave indirect/ambiguous transport an explicit gap; do not silently advertise general propagation.

## Feasible stages

A source-local first pass may diagnose expectations on explicit declarations, evaluate them in already captured immutable snapshots, and acknowledge a caller's direct qualified reference. This is safe only when described as source-local checking, with completed/indirect module persistence explicitly unimplemented. It cannot satisfy the full user request by itself.

For the requested persistence, implement the named-export carrier, closed sealing/import retention, reconstruction, and nonsemantic equality checks as one coherent slice. Avoid broad expression annotation execution or arbitrary dynamic argument evaluation. Then extend metadata accumulation through arbitrary value alternatives and dynamic export shapes with separate evidence. If that transport is required immediately, the deduplication policy belongs in the first slice.

## Acceptance and risks

Required independent tests: expected absent versus ordinary empty-cloud result; initial and resumed sealing; caller-caused refutation after fresh import; two importers with independent refinements; dependency history suppressed while exporter expectation survives; exact acknowledgement versus unrelated and shadowed paths; same semantic module with differing metadata; repeated named exports/spreads/nested modules; metadata enabled/disabled/truncated yielding identical semantic alternatives and literal equality; completed and stopped source reconstruction preserving both semantic meaning and diagnostic contract across two round trips; invalid/unknown annotations remaining nonsemantic; no allocation/effect replay by inspection.

Termination: finite annotation scans and finite stored export paths, structural wrapper preservation, existing finite freshening map. Diagnostic collection budgets must not erase contracts required for later warning eligibility: budget rendered explanations, not the retained contract. Payload union must be finite and canonical; do not accumulate unbounded import history.

No checks run. Findings are source inspection only. Largest maintenance risk is adding payload-aware constructors without auditing semantic deduplication; apparent equality transparency then conceals metadata loss.

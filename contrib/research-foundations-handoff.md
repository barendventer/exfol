# Research foundations and documentation consolidation handoff

## Objective
Audit and consolidate documentation, not redesign the implementation. Exfol is research first and a potential product second. Investigate whether necessarily terminating symbolic computation with intrinsic partial and abstract evaluation, transparent higher-order relations, improved diagnostics and artifact emission is practically viable. Restrictions and negative findings are legitimate outcomes.

## Foundations
- Denotational ambition is not limited to decidable or operationalizable questions. Implementations are permanently incomplete realizations of the intended semantics; soundness is required, completeness is not.
- Mandatory evaluation terminates; selected runtime evaluators may lack termination guarantees.
- Any admitted value, including relations, may occupy either association position. Functions are transparent manipulable data, not opaque callable handles.
- Native specialists may be opaque and perform irreversible work, discarding operational history while preserving semantic results, dependencies and unfinished obligations.
- Constrained free variables are valid underspecified values, potentially normal results, not suspensions. Explicit quotations and constructed expression data can likewise be normal data.
- Residual representations are not first-class values; programs can and must be allowed to match their possible ordinary Exfol results, propagating constraints that may refute or refine pending work, including across imports. The fact or representation of suspension is not observable. Quotations can be arbitrarily transformed. Suspensions represent unfinished computation, retaining semantic state and progress necessary for resumption, including by another implementation or runtime evaluator. Investigate portable component interfaces; private checkpoints are not substitutes for semantic state.
- Modular, extensible cooperating reasoning components are foundational because operational incompleteness is permanent. Specialists may maintain private constraint contexts or participate in core constraint solving. Existing symbolic data and nominal atoms can express specialist vocabulary; no new primitive constraint extension mechanism is currently required.
- Specialist refusal is not semantic falsity or absence. Specialists may establish conclusions, refine constraints, decline, or suspend. Preserve original obligations when refinements are weaker.
- Equality can itself suspend. Suspensions generally propagate outward through dependent applications; independent work should remain reducible. Distinguish representation comparison, normalization and semantic equality.
- Exfol as a language of types with programs inferred through proof search is a research perspective, not a commitment to a particular type theory or arbitrary witness selection.

## Audit
Review principles.md, requirements.md and related specifications for conflicting equality contracts (literal representation matching versus extensional normalization and suspended comparison), stale implementation-status statements (e.g. generative imports), conflation of underspecification and suspension, overly broad transparency requirements, and implementation limitations elevated to semantics. Distinguish research hypotheses from established findings. Do not silently settle genuine semantic conflicts.

## Proposed organization
Separate research charter, semantic foundations, operational contracts, language specification, implementation profiles/conformance, and research/work records. These are conceptual layers, not mandated filenames. Preserve useful existing requirements and acceptance cases; avoid document proliferation.

## Deliverables
Documentation inventory and consistency audit; concise consolidated foundations; semantic conflicts for human review; migration plan; classification of foundational, experimental, provisional and implementation-specific requirements; safe documentation edits. Keep unsupported cases and negative findings visible. No implementation redesign or unapproved semantic changes. Silence is not approval.

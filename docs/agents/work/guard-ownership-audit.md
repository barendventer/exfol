# Next guard ownership: Phase 0 audit

Status: source audit and proposed implementation gate; no runtime change. Runtime
owner: ownership_design. Independent reviewer: ownership_conformance. Coordinator
owns integration, tests and current-work links. Audited source at
`2f210510371b1ec86ebb2164d158e8acd2951edd`; the coordinator reports unchanged runtime
source across the preceding tests-only/rebase commits. References below are to
that snapshot, not guarantees of future line numbers.

## Scope and evidence

The current strict evaluator must distinguish a value's local conditions from
independently required matching. This audit does not implement the proposed
non-strict semantics in `contrib/needed-narrowing-refactoring-plan.md` §3.2/§4.
That proposal explicitly gates the semantic change at G1; Phase 0 and capture-safe
beta reduction under current semantics can proceed separately. In particular,
this audit does not authorize skipping evaluation of unused arguments, changing
their refutation behavior, changing allocation order, or adding a scheduler.

No build or test was run for this document. Coordinator-provided current evidence
is callable 31/31 and constraints 90/97. The split tests expose reconstruction
activation separately from live activation; canonical source passing does not
establish semantic round-trip correctness. See
`unknown-callable-narrowing.md` for preceding run-specific evidence and the
rejected patch `.agent-logs/callee-applicability-rejected.patch`.

## Existing representation and boundaries

All source references are in `src/Exfol/Next/Evaluation.hs` unless stated otherwise.

| Boundary | Current mechanism and precise entry | Ownership consequence / obligation |
| --- | --- | --- |
| Successful data and required worlds | `Value` at line 159 has `ContextualValue [Work] Value`, `Solved` and `Restricted`; `Inspection` at 177 has `CallInspection [Value] Inspection`. `callWorlds`, `withCallWorlds`, `mapCallInspection` at 188–211 combine requirements. | There is an explicit distinction while the `Inspection` wrapper survives. There is no explicit direct-guard owner in `Value`; context wrappers do not identify whether they arose on this value or were carried from an operand/capture. |
| Guard localization | `inspectTailBare` guard branch at 1236–1249 inspects the condition, reifies its call worlds, and invokes `inspectGuard`. `inspectGuard` at 1780–1789 admits condition values, refreshes bindings, then inspects the target under the resulting scope, or a disjunction in `Required`. | Existing guards localize their child requirements. However, the resulting joined environment is not a condition-only evidence channel: it contains ambient assumptions too. Do not label the entire resulting scope as the target's independently required guard. |
| Required matching | `inspectApply` at 1869–1966 keeps `MatchAttempt` requirements apart from successful scopes; `MatchAttempt`, `matchedRequirements`, `matchAttempts` at 3939–4000 retain complete/refuted matching attempts. `matchingRequirement`/`matchingGuardRequirement` at 4010–4021 extract logical assignments and relevant disequalities. | Fixed structural mismatch is different from a refuted logical obligation. A selected callee/member's owned condition needs to join required matching without promoting an unrelated captured argument condition. Existing matching records alone cannot recover that lost origin. |
| Parameter binding | `matchAttempts` at 3956 admits a contextual argument and recurses on `bare value`; fresh `Core.Introduce` at 3962 inserts the value received by that recursion into `Source [name]`. | The binder can receive the stripped value while its conditions reside in the branch scope. A future ownership representation must preserve the admitted operand for binding independently of the stripped solver/dispatch view. |
| Closure creation and capture | `evaluateBare` constructs `Rule input output environment` at 3295. `activateRule` at 4228 removes input-local names from captures. `usedCapture` at 5379 filters semantic captures and retains relevant callable work by logical dependencies. | Capturing a guarded argument is not a guard on the new closure. Logical-variable relevance is useful capture filtering, but does not prove independently required ownership. A returned capture must recover its original conditional value. |
| Closure resolution | `resolve` at 5163, especially `capturedValue` at 5194, preserves captured proof wrappers rather than discharging them against the current caller. | This is an existing protection worth preserving. It cannot reconstruct ownership already flattened before capture. A new channel must traverse resolution and retain the same logical identities. |
| Admission and attachment | `admit` at 5279 folds outer contextual work, substitutions and disequalities into one immutable scope. `scopeResult` at 5317 rebuilds these as outer wrappers. `attach` at 5324 admits then returns `scopeResult next (bare value)`. | This is the principal flattening seam: original wrapper placement/origin is replaced by joined scope context. Callee-only snapshots taken afterward cannot tell direct applicability from captured argument availability. A new owned wrapper without a provenance-preserving attachment contract is insufficient. |
| Row construction | `inspectRow` at 2137–2152 admits key and output together and builds `scopeResult scope (Row (bare key) (bare value))`; required metadata is forwarded through `mapCallInspection`. | Key/output local contexts can become outer row availability. A representation change must distinguish a selected row's owner from conditions owned by its output. Merely retaining call worlds does not settle this placement. |
| Cloud construction | `constructCloud` at 2154–2170 treats wrapped complete outcomes as complete, then constructs `Cloud (concatMap knownValues results)`. `knownValues` at 2131 discards `CallInspection` metadata by design. | Member call-required worlds can disappear at this boundary. They must be retained with the member's alternative support; conjoining every member's worlds as a cloud requirement incorrectly refutes independent siblings. |
| Precipitation | `inspectPrecipitation` at 2172 forwards outer `CallInspection`; the preview helper at 2186–2193 resumes constructed members then takes `concatMap knownValues`. `precipitate` at 3354 returns raw cloud members or admits a wrapped cloud and attaches its scope to each member. | Raw members preserve existing wrappers; the preview path can drop requirement metadata. Wrapped-cloud availability is propagated to selected members, so whole-cloud ownership and member ownership must remain separately expressible. This is not evidence that every precipitation path drops conditions. |
| Public reification | `reifyInspection` at 230 admits required worlds and attaches them to known values; unfinished work retains `inspectionWork wrapped`. `valueSource`/`sourceIn` at 3540–3615 render contextual work, solved equations and restrictions as ordinary guards, and reconstruct rule captures through `ruleSource` at 3639. `sourceWork` at 3737 renders `Guarded`, `Scoped`, captures and sharing as ordinary source. | Required worlds and local conditions eventually share ordinary guard syntax. Correct placement and scope must encode the distinction; retaining private metadata until printing is not sufficient. Reconstructing already flattened context cannot restore its original owner. |
| Import/refresh | `importInspection` at 1670 reifies call worlds before import. `freshenWork` at 1688 computes one map over `allWorkIds`; `renameValue` at 1747 traverses wrappers, rows, clouds and captures. `importClosed` at 3373 refreshes the sealed context. | Any new owned evidence must participate in the same whole-context ID traversal/renaming, preserving internal aliases and nominal UUIDs. This is an audit obligation, not a newly observed import regression. |

There is also a strict value-only path; repairing inspection alone cannot claim
runtime conformance. `evaluateBare`'s ordinary guard at 3296 evaluates/adopts
condition scopes and uses `scopeResult` or `Required`; its `Core.Choice` at 3307
collects evaluated values. `apply` at 3381 admits both operands, strips both with
`bare`, resolves them and attaches the resulting scope to outputs. `applyBare`
at 3390 handles a row by `unify` and a rule by `match` followed by evaluation of
its output. The adjacent inspection operations preserve richer stopped/required
metadata, but both paths share the ownership-sensitive admission/attachment seam.

Two earlier internal reification boundaries also matter: `reifiedKnownValues`
at 1567 turns `CallInspection` worlds into `scopeResult` wrappers before
`storeInspection` stores a complete binding; `inspectionWork` at 2096 turns those
worlds into scoped alternative work for pending results. Both deliberately carry
semantic context rather than private matching state. Any new ownership channel
must retain its distinction at both conversions, before public source emission.

## Acceptance matrix and what is actually lost

`test/NextCallableAcceptance.hs:96` runs the same locality assertions through a
direct guard, `let`, identity, precipitation and the curried closure
`((?v=>?ignored=>v) (99:not(f 5))) 0`. These pass in the coordinator's current
callable suite. Constructing the binding must preserve both independent worlds
`f={}` and `f=(5=>7)`; selecting its guarded value in the latter world must have
no outputs. The rejected callee snapshot patch broke the curried case. This is
concrete evidence that operand position and joined context are insufficient
ownership proxies, not evidence that the restored baseline fails this case.
The adjacent test at `NextCallableAcceptance.hs:122` checks independently required
captured matching beside a local guard, in both declaration orders.

The current constraints tests distinguish:

- `NextConstraints.hs:414`: a guarded callee remains dormant before a required
  call (passing); line 416: an applicable required call activates its condition
  (failing); line 420: fixed nonmatching input does not activate it (passing).
- Lines 422 and 424 separately check a selected member's excluded and allowed
  output worlds. Exclusion fails; allowed output passes. Lines 426 and 432
  separate activation after joint reconstruction (failing) from canonical source
  stability (passing). These are independent assertions now; the activation
  failure must not mask reconstruction coverage.
- Line 437 checks an independent unguarded callable sibling (passing). A global
  conjunction of member conditions would violate this boundary.
- Line 441 checks captured output-exclusion aliases in both declaration orders
  (failing), and line 451 begins the CLI exclusion checks (failing). Scope/context
  transport must preserve their negative restrictions; do not claim that simply
  carrying unknown-callable work completes them.
- Lines 253 onward retain the disjunctive required-declaration acceptance gaps.
  Lines 399 onward exercise passing identity/`let` required table worlds and joint
  reconstruction; line 410 protects against crossing function/argument worlds.

The distinct observed losses are therefore (1) required metadata discarded while
collecting some cloud/preview outcomes, and (2) missing provenance after
admission/attachment makes direct callee activation indistinguishable from
captured local availability. Source round-trip activation exposes the same
required semantic distinction across a public boundary. The source audit does
not prove that each failing test has only one cause.

## Required transport contract and worked boundary

The minimum next representation change needs both a preserved operand channel
and predicate-produced evidence separate from ambient availability. A possible
admission interface, not an approved implementation, is:

```haskell
data Admission = Admission
  { solverScope :: Environment
  , retainedOperand :: Value
  }

admitOperand :: Monad m
  => Environment -> Value -> Evaluation m [Admission]
```

The solver may use a stripped view; binding a fresh parameter stores
`retainedOperand`. Attachment preserves nested ownership instead of rebuilding
it from `solverScope`. Identity returns that same envelope; closure construction
keeps it inside the captured parameter; returning the parameter recovers it.
Neither cloud construction nor row construction hoists child owners. Projection
selects a row/member's owner separately from owners nested in its output.

For `g=(1=>7):eq x 3`, the explicit guard owns the alternative `1=>7`.
`required=g 1` selects an applicable correspondence, so that owner's condition
must enter the required world `x=3`. `required=g 2` selects no correspondence and
does not activate that condition.

For `a=99:not(f 5)`, the condition belongs to `a`. Passing it to
`?v=>?ignored=>v` binds `v` to that conditional operand. The returned closure
captures conditional `v`; it does not acquire `v`'s guard as a direct callee
requirement. Applying the closure to `0` returns conditional `v`. The conditional
result has no output under `f=(5=>7)`, while the independent binding for `f`
survives. These are current locality requirements, not the proposal's future
unused-argument rule.

**Producer contract still missing:** existing `inspectGuard` supplies joined
environments, not evidence containing only predicate-produced requirements with
their original owners. `scopeResult` of that environment is not such evidence.
Nor is `inspectionWork admitted` automatically free of ambient local assumptions.
Before activating a new owner, its producer must explicitly distinguish those
facts, retain disjunctive support and resolved allocations, and provide reusable
semantic work at the extraction boundary. An extra wrapper whose payload is the
whole joined environment does not satisfy this contract.

## Beta/substitution integration seam

The useful integration seam is runtime rule application (`inspectApply`'s `Rule`
branch at 1915), between input matching and inspecting the output under each
matched scope. Beta construction should reuse the same capture/parameter
semantics and retained operand channel rather than replace source names blindly.

`Core.Introduce` is a formal binder, not an arbitrary occurrence to replace.
Nested callable inputs own separate binder scopes; inner names shadow outer
ones. `activateRule`, `localNames` at 4185, `preparePatternGuard` at 4055, and
`usedCapture` encode parts of this discipline. Reconstruction's `ruleSource`
already alpha-renames local binders and substitutes immutable captures in their
extraction scope. A construction reducer needs an audited equivalent discipline
for `Core.Name`, generated IDs, nested binders and captures; it cannot substitute
through a child binder or rebind a captured logical variable. It must preserve
the owned argument envelope, shared hidden IDs and already resolved nominal
allocations. Reusing a printer's transformation without checking these runtime
obligations is not a beta-reduction proof.

## Recommended finite next slice and stop condition

Do not implement callee activation from the currently available joined scopes.
The next executable design task is a condition-produced evidence channel for
one finite explicit guard, preserving the caller's root as a rollback floor.
It must specify which operations produce its assignments, disequalities,
required worlds and local availability; environment subtraction and syntax-shape
ownership tests are excluded. Independent review must approve that producer and
its admission/attachment consumer together before source work is assigned.

A subsequent bounded transport-only implementation can be useful without
activation if it has an explicit predicate evidence producer and preserves that
evidence through identity, fresh parameter binding, closure capture/return,
finite rows/clouds and ordinary source. Acceptance would be: all existing 31
callable tests; the passing dormant/nonmatching/sibling/world-correlation cases;
already supported semantic transport round trips and stable second reconstruction;
the known failing joint activation-after-reconstruction case remains an explicit
acceptance gap, not passing transport evidence; existing allocation-counter regressions
unchanged. Root owns the actual checks and independent review. Merely adding an
unused wrapper or metadata counter is not this slice.

Only after that boundary is sound should a finite applicable-row/member
activation slice target the live and reconstructed callee acceptance failures.
Successful closed matching must activate the selected owner, failed fixed
matching must not, and sibling alternatives remain independent. General symbolic
rule/alias cases outside a bounded slice remain honest failing acceptance gaps.

Termination obligations: evidence is finite semantic data; traversals descend
syntax, owned values or existing acyclic captures. Admission, matching and finite
alternative products consume the existing mandatory budget. Transport never
retries unchanged saved work, replays resolved effects or enumerates an infinite
domain. No new scheduler, resource increase or strictness policy is part of this
audit. Stop condition for this assignment is this independently reviewable audit;
the producer contract above remains open.

# Dependency-scoped refinement correction

Accepted semantics and required coverage are in
[dependency-scoped refinement](../../dependency-scoped-refinement.md).

## Ownership

- Coordinator: regression suites, fixtures, documentation, integration and checks.
- Runtime worker: `src/Exfol/Next/`, implementing general dependency-scoped
  declaration refinement; no application-specific host behavior.
- Independent conformance reviewer: read-only runtime and test review, adversarial
  probes, scope/correlation/reconstruction and termination assessment.

The dirty baseline includes the accepted requirement and priority documentation,
the query-local inspector milestone, and the cloud-membership intersection
regression. Preserve those changes. No commit or publication is assigned.

## Acceptance evidence

Run native Next suites through the pinned Nix environment, including process
tests, nominal allocation and source reconstruction. Rebuild and test the actual
WebAssembly evaluator. Independent review must inspect the final diff and probe
cases beyond the initial reproducer.

Distinguish dependency-scoped local elimination and closed surviving exports
from the remaining whole-context sealing/freshening of logical module exports.
The latter must not be presented as implemented merely because a concrete export
survives another binding's contradiction.

## Risks covered

Ground results can depend on logical existence conditions. Construction under a
previously successful refinement must not attach that condition to independent
siblings in a saved partial relation. Captured constraints must survive source
reconstruction, and declaration ordering must not change which independent
contributions survive. Complete products still require a compatible joint world.

## Delivered slice and verification

Next now retains directed declaration requirements, follows each alternative's
support separately, and prunes stored rows, captures, closed exports, qualified
roots and driver-selected `main`. Local guards retain their joint semantics.
No external effects or declaration reevaluation were added to solving.

Pinned native verification passed 814 Next examples across the regression suites,
582 prelude cases, 91 doctests and 89 first-order reconstruction cases. The rebuilt
actual WebAssembly suite passed 384 tests. No GHC warnings were emitted; Nix reports
its existing formatter alias warning. Independent conformance review passed the
delivered slice after adversarial CLI and reconstruction probes.

Logical export sealing/freshening and generative imports remain acceptance gaps.
The playground was rebuilt locally; no publication or commit was requested here.

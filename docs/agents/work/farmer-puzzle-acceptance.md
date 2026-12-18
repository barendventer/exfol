# Farmer-puzzle source review and acceptance

Application author: farmer_examples; coordinator owns tests/configuration and
validation. Independent reviewer: farmer_review (read-only source, test and
containment review). Writable scopes were disjoint; runtime was not modified.
Original user_inputs files remain unchanged. See [source review](../../farmer-puzzle-review.md).

Delivered: action-level and crossing-level Exfol examples, explicit exact goals,
well-scoped guarded transitions, whole-state construction, finite fuel, readable
callable witnesses, and dormant Rec searches. Fixed tests observe Exfol results;
no host transition interpreter or search was added. Source-level constructor
sequencing preserves all required fields. Each recursive request consumes fuel.

Evidence: `.agent-logs/farmer-acceptance-final-2b45uamz/output.log`, 31/35 pass,
no compiler warnings/resource exhaustion. All published/manual witnesses and
transition checks pass. Required acceptance expectations remain failing for:

- `validMovesFor startingMap` (crossings): complete finite extension expected;
- `hasSolution seven` (crossings): successful search expected;
- `hasSolution seventeen` (actions): successful search expected;
- `hasSolution sixteen` (actions): complete refutation expected.

All four currently return stopped work. They are not marked pending or changed
into refusal-boundary tests. Each query gets 100,000 steps; costly cases use
bounded child processes with ten-second limit and existing memory ceilings.
Earlier materialization heap exhaustion is recorded in the source-review report.

Capability request to runtime owner (unassigned): improve general finite-domain
materialization and bounded Rec search over computed symbolic requests, retaining
correlations, faithful resumable obligations and analyzer termination. The examples
are application retries/acceptance, not permission to implement puzzle logic in
Haskell. Minimize each stopped query before implementing a general mechanism.
No higher resource ceilings or application-specific host primitives requested.
Current target ends at source review and acceptance coverage, not solver completion.

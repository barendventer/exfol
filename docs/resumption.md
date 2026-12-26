# Explicit refinement, resumption, and explanations

Quotations and explicitly constructed expression data are first-class values: programs may match and transform their structure. Residuals are evaluator-level descriptions of unfinished work, not first-class Exfol values. Components and external tools may inspect, transfer, refine and resume residuals while preserving their meaning; ordinary Exfol programs must not match, compare, quote as data, or branch on residual structure or the fact of suspension. Dependent computations retain their unresolved obligations; independent work may proceed. Compatible improvements in evaluator capability may resolve more work but must not change previously justified semantic results. Constrained free variables are ordinary underspecified values, not residuals. Reconstructible source for a residual denotes the pending computation, not a quotation of it.

`resumeResidual residual assignments` retries a finite saved computation once.
Each assignment is `(logicalID, parsedExpression)`. IDs are obtained from
`inspectResidual`; they belong to that snapshot's session, not a process-global
namespace. This is a Haskell API, not proposed Exfol constraint syntax.

For a program `x = free`, inspection of `x(1)` stops because
its target is unknown. Supplying `(0, {1 => 5})` as a parsed expression resumes it
with output 5 and retains that target equation in the joint result context.
Supplying `{2 => 5}` proves failure. Each supplied expression is evaluated in the
saved lexical environment, so existing tags and names retain their identity.
`new` is disabled for refinements. Resumption itself receives no effect provider;
resolved operands, including earlier allocated tags, are reused as values.

Assignments are conjunctive equations. Repeated conflicting equations eliminate
the branch rather than overwrite the earlier value. Targets outside the saved
work's scope are errors. Refinement never updates the original lexical environment.
Fresh local variables introduced while solving are threaded into returned
residual snapshots, so a further step preserves their identity. For sequential
steps, use a residual returned by the preceding step. Independently resumed forks
are separate branches and must not be merged by comparing numeric variable IDs.

Resumption reconstructs tuple, lookup, guard, and relational-operation products
from resolved operands. It combines contexts before operating, removes proved
contradictions, and returns remaining work when it cannot proceed. An empty
refinement can return exactly the same residual; that is a fixed point, not an
instruction to retry. Staged and joint refinement tests compare representations
in cases where no fresh unresolved local renaming is required.

This API resumes stopped computations. Refinement of an already completed
constrained outcome and source definitions that retain stopped work are separate
extensions. Ordinary module artifacts transfer successful joint contexts; they do
not accept unproved required bindings. Individual residuals can cross sessions through
[reusable ordinary source](residual-source.md), which recreates their scope and
resolved effects without preserving diagnostic/session IDs. Existing
source binding inference continues to refine successful named variables normally.

## Optional solvers

An external tool can inspect a residual and propose assignment expressions through
this interface. The core treats those as additional hypotheses, not proofs of
universal equality, original nonemptiness, or completeness. It recomputes its own
structural checks under those hypotheses. No interface accepts an external
`unsat` or `proved` flag as a core theorem. A solver's failure to provide a
candidate does not prove emptiness. Likewise, exploring one candidate does not
replace the original complete solution space.

Optional search or evaluators can have their own fuel/time policy outside the
mandatory pass. Nothing invokes them automatically, and no trusted-proof channel
is provided. If proof certificates are added later, their interpretation and
terminating checker must be specified independently.

## Nonsemantic provenance

`outcomeDiagnostics` exposes `EliminatedBranch computation reason` records for
failed concrete lookups, structural/occurs-check contradictions, incompatible
joint refinements, and exclusions proved to reject an input. The saved computation
shows the conflicting operands; it can serve as a concrete counterexample when
those operands are ground. This first pass does not compute minimal unsatisfiable
cores or complete source dependency chains.

`stripOutcomeDiagnostics` removes these explanations and stopping diagnostics
without changing results, contexts, existence, or representation equality.
`renderOutcome` keeps the compact display; `renderOutcomeWithDiagnostics` includes
eliminated branches. Use:

```sh
./scripts/dev explain examples/symbolic-domains.exfol 'outsidePrimary([1,1])'
```

A finite pass records explanations as it eliminates branches. No solver reads
those records. Resumption traverses saved work structurally once, applying the
terminating constraint solver at each finite operand product. Providers and
symbolic recursion are never executed during resumption. Result growth remains
possible despite termination.

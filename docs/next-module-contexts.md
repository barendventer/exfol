# Stopped exports and importing logical contexts

Native allocation-sharing and reconstruction acceptance passes. The
completion-cache memory regression is corrected and tests run under hard
resource limits. See the
[active work record](agents/work/structural-stopped-work.md).

Next retains successful bindings and pending computations separately inside its
immutable lexical environment. Pending work is evaluator machinery, not a new
language value. A binding may retain both successful alternatives and pending
work. Unknown existence must not be recorded as a failed required use.

A module closes this shared context. An ordinary import creates one fresh logical
instance of the whole context: exports, saved work, captured bindings, equations,
disequalities and dependency supports use the same variable renaming. Existing
nominal symbols retain their identities. Refining one import cannot constrain a
second import or modify the exporting module.

```exfol
Template = module Pending {
  target = free;
  result = target(1);
  seven = 7;
};
App = module Application {
  A = import Template;
  required = ({{1 => 9} => {}})(A.target);
  result = A.result;
};
```

`App.result` is `9`: the importer narrows its own `target`, which enables the
saved lookup. Before that refinement, `Template.result` is stopped work with
reusable source. If the importer instead constrains `target` to `{}`, the lookup
has no outputs; `seven` remains available. A repeated export name retains all
surviving contributions, including a known value alongside a pending one.

Qualified lookup can inspect an independent export without requiring the whole
module to finish. Pending exports inside namespaces and captures remain attached
to their shared context. Completed re-exports must survive alongside pending
bindings. Whole-module inspection retains unfinished membership rather than
claiming that the known subset is the complete module.

## Reconstruction and execution boundaries

Reusable source preserves variable sharing, pending lexical captures and public
binding keys. Generated outer binders avoid those keys; renaming a module's public
binding would change its interface. Unexecuted allocation remains future `new`
syntax. Completed allocations use their established extraction-scope references
and are not replayed by specialization, import or reconstruction.

Repeated references to the same pending occurrence cannot simply be printed as
copies of its expression: each copy could allocate a different symbol later.
Reconstruction shares such a computation through an ordinary reader closure over
a private helper module. The closure is already a value even while the binding it
reads is unfinished. Applying that reader resumes the shared binding; it does not
add helper keys to the inspected module's public interface. Sharing is restricted
to identical saved work, and surrounding branch constraints remain in their own
scopes. A captured earlier contribution remains distinct from later contributions
under the same public name.

Captures such as `Template.result` can refer to another module's unfinished
binding. Reconstruction projects known module members from saved work without
requiring the whole module to finish; unknown structure remains a saved ordinary
application. Several qualified paths retain the same captured variables and
occurrence identities. This also works through nested namespaces. Generated
reader helpers and rule/product parameters use distinct names so source sharing
cannot introduce accidental capture.

Strict program preparation rejects a selected entry point with pending work.
An independent completed entry point can still be selected when other bindings
are pending. Solving and inspection never execute external I/O requests.

## Completion identity and logical worlds

A source binding has an execution-occurrence ID distinct from its public name.
Repeated names accumulate contributions, while a closure keeps the earlier
binding it captured. Import freshening remaps occurrence IDs and logical IDs
together; inspecting another query starts a separate evaluation state.

The completion-sharing increment uses a private per-probe memo for completed
occurrences and explicitly unfinished checkpoints. An occurrence ID alone is
insufficient: applicability also records
its original logical dependencies, transitively connected assignments and
restrictions, and the remaining semantic work in saved contexts. Normalization
must not erase the original dependency IDs before that check. Operational cache
maps are excluded from the work fingerprint and are not substituted recursively.
Stopped or partial work retains its status. Advancing a cached checkpoint replaces
that checkpoint, including when the advance happened on a cache hit.

Cached result contexts exclude unrelated caller facts. On a hit the current
caller context is reattached, so an earlier caller's unrelated assignment cannot
remove a later caller's answer. This memo does not install logical substitutions
in a mutable global store, and it never executes external I/O. These mechanisms
do not establish full symbolic evaluation or arbitrary synthesis support.

Allocations need a separate identity from result completion: specialization can
move logical facts into saved syntax without creating a new allocation. When a
guarded target stops, syntactic `new` sites are retained as private lazy bindings
with distinct occurrence IDs. Those bindings allocate only after the guard
succeeds, and their resolved symbols are shared by subsequent reads. This finite
traversal does not enter parameterized association bodies or module declarations;
those establish their own activations. Separate actual calls and ordinary imports
retain distinct allocation occurrences. Source reconstruction keeps these lazy
allocations inside their guards instead of hoisting an eager `new` outside them.

## Termination and remaining boundaries

Sequential bindings capture earlier immutable environments, forming a finite
acyclic graph. Freshening collects its identifiers and applies one finite
bijection, including identifiers used only by captured context keys. Resumption
visits finite saved work and binding lists under the existing reduction budget;
it does not repeatedly execute original declarations until a fixed point appears.
Cached successful leaves are reused rather than recomputed.

This does not complete next-version parity. Generative imports and separately
compiled Next artifacts remain future work. Guards can await an unfinished alternative despite another
known successful alternative. Budget exhaustion still lacks a
reusable checkpoint, and the bootstrap budget is not a proof that unrestricted
program evaluation terminates. See [stopped computations](next-stopped-lookups.md)
and [transition gates](next-transition.md).

# Reusable expressions for stopped work

Quotations and explicitly constructed expression data are first-class values: programs may match and transform their structure. Residuals are evaluator-level descriptions of unfinished work, not first-class Exfol values. Components and external tools may inspect, transfer, refine and resume residuals while preserving their meaning; ordinary Exfol programs must not match, compare, quote as data, or branch on residual structure or the fact of suspension. Dependent computations retain their unresolved obligations; independent work may proceed. Compatible improvements in evaluator capability may resolve more work but must not change previously justified semantic results. Constrained free variables are ordinary underspecified values, not residuals. Reconstructible source for a residual denotes the pending computation, not a quotation of it.

The APIs and syntax below describe the original prototype. The next evaluator
currently supports [result-position stopped lookups](next-stopped-lookups.md);
general continuations remain a parity goal.

A refusal to evaluate further must expose usable source at the refusal point.
The source describes the saved computation with its resolved operands, rather
than declaring it a success or replacing it with an empty relation. It can be
parsed, inspected again, refined and resumed, or consumed by an additional
evaluator. There is no explicit suspension syntax in this pass.

```text
x = free
```

Inspecting `x(1)` remains undetermined. `source FILE 'x(1)'` now prints an ordinary
expression with a lexical binding for its unknown target. Reconstruct that
expression in an empty environment using the expression API or another `inspect`
query. A strict definition can still reject it: reusable syntax does not relax
the rule that ordinary definitions require a proved result.

## Preserved information

`renderResidualSource` emits the finite computation tree and explicit supporting
bindings. Repeated session variables share a binding, association-local parameters
remain separate, and equations/disequalities retain their branch scope. Saved
nominal values use `tag "UUID"`; no resolved `new` effect is replayed. Diagnostics,
source locations and eliminated-branch explanations are excluded.

Existing `where` clauses are also accepted inside parentheses, for example:

```text
(7 where 7 = x(1))
({} where outside(x, 1))
```

These clauses constrain the enclosing expression without introducing a result
name. Local `let` initializers also accept declaration-style `where` clauses with
the local result name. Returning `{}` remains distinct from no outputs.

`renderSourceOutcome` retains the existing combined expression for completed
solution spaces and also supports a single stopped alternative. For mixed or
multiple stopped alternatives, `renderSourceBranches` exposes one independently
reusable expression per alternative. The CLI command `sources FILE EXPRESSION`
prints one per line; each line is a separate expression. The browser displays
separate reusable-alternative cards when it cannot supply one combined expression.
No branch is silently omitted or promoted to success. Reconstructing the entire
mixed outcome as one expression awaits a general expression-alternative operation;
the per-alternative API is not a combined-outcome encoding.

## Round-trip and evaluation contract

Under the same evaluator, reconstruction must preserve the remaining computation's
meaning, sharing, constraints and nominal identities. After reconstruction, a
second round trip must preserve canonical source. The tests cover lookup, tuples,
unary/binary operators, captured operands, exclusions, pending clause operands,
and effects. Saved work may reduce further under an improved or explicitly supplied
evaluator, including reducing to proved failure; that does not invalidate the
meaning of the earlier expression.

Serialization visits finite work and value trees and never resumes them. Reading
uses the existing terminating evaluator; it introduces no recursive definitions
or implicit evaluation of symbolic recursive requests. Host cancellation or a
killed browser worker cannot provide such source unless an evaluator checkpoint
was actually returned.

## Next query-budget checkpoint support

Next's detailed probe can reconstruct cooperative budget stops for a certified
allocation-free query in an empty source program. Supported syntax includes
scalar/callable application, clouds, associations, partial/complete indexed
products, guards, negation, precipitation and query-local introductions. Saved
frames retain completed siblings, alternatives, admitted joint constraints and
the surrounding operation when resumed work pauses. A proof substep is not
returned as the query's value.

Before query preparation, reconstruction retains the original surface scope;
after preparation it reifies existing logical identities and correlations.
Reconstructing may allow different amounts of subsequent conservative reduction,
but must preserve meaning and stable source round trips. Later refinement checks
cover escaping captures and shared pending obligations.

Declaration/module/import, nominal-allocation and general host-operation budget
checkpoints remain outside this certificate. They may retain an exact in-process
continuation while reusable source is unavailable; that is an acceptance gap,
not completion of the source contract. Canonical local-Let reconstruction of
shared pending work remains separate follow-up work. See the
[current checkpoint evidence](agents/work/solver-feedback.md).

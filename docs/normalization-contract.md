# Conservative normalization and comparison stability

This is an accepted compatibility requirement for the future blessed symbolic
normalizer and comparisons using it. It is not an implemented general symbolic
normalizer. The current evaluator has construction-time normalization and a
conservative diagnostic equality procedure; see [current support](evaluation.md#diagnostic-partial-equalities).

## Meaning and results

A comparison procedure must specify the equality property it checks: its
interpretation of symbolic expressions, supported value semantics, and treatment
of logical variables and their joint context, including quantification. A symbolic
request is already an Exfol value; interpreting it is a separately selected
operation. Normalization must preserve that stated meaning and terminate.

For a fixed query, comparison returns exactly one of:

- **Equal:** the stated equality is established.
- **Not equal:** the stated equality is disproved.
- **Unproven:** neither conclusion has been established by this procedure.

The current diagnostic API calls these `ProvenEqual`, `ProvenDifferent`, and
`Undetermined reason`. Unproven is not a third truth value of equality itself,
lookup failure, an empty value, or proof that evaluation diverges. Invalid inputs
and operational errors remain errors; they must not manufacture an inequality.

Comparison may use normalization and other conservative reasoning. Reaching the
same meaning-preserving normalized representation can establish equality.
Different residual or normalized representations alone do not establish inequality:
a later improvement might show them equal. A procedure needs independent evidence
of inequality, or a justified complete decision method for that particular fragment.
Not finding another simplification is not such evidence.

Bare `assert left == right` continues to compare stored representations after
ordinary construction. It does not invoke the future interpreted comparison.
This contract does not freeze construction representations or turn bare assertion
mismatch into semantic inequality.

## Compatibility across improvements

Let C_v(q) be a comparison result at implementation version v for a fixed query q.
The query includes both original operands, the chosen equality procedure and
semantic interpretation/version, and the complete logical context and nominal
identities. An improved implementation with unchanged semantics must obey:

| C_v(q) | Permitted C_(v+1)(q) |
| --- | --- |
| Equal | Equal |
| Not equal | Not equal |
| Unproven | Equal, not equal, or unproven |

This is monotonic growth of established knowledge. A decisive answer cannot
become unproven merely because the new implementation uses a different strategy.
Adding normalizer rules must improve reasoning about the same meaning, not
silently introduce new equations that change that meaning.

Refining a logical context, selecting a different interpretation, changing nominal
identities, or changing operands creates a different query. The table does not
promise the same result for that query. A semantics change requires an explicit
semantic-version boundary; it is not a compatible normalizer improvement.
A soundness bug may require retracting a previously incorrect answer. Report that
as a correctness defect and correction, not a permitted precision improvement. The
literal-key implementation includes one such correction: table diagnostic equality
previously treated differing nested symbolic relation representations as semantic
inequality. Those cases now return unproven, with regression coverage for symbolic
keys, outputs and cofinite exceptions. Ordinary key matching uses its core equality contract. Its current structural
shortcuts do not complete the accepted extensional comparison requirement; core
reductions may establish equality, and unfinished obligations must suspend. See
[core reduction and replacement](core-reduction-and-replacement.md).

## Downstream consumers

Consumers may rely on decisive results across compatible improvements. They must
retain unproven as unresolved information and may retry it after an implementation
improvement. They must not depend on a particular query continuing to be unproven.
No automatic retry loop is implied; the mandatory pass still terminates.

Assertion acceptance is separate from comparison:

| Comparison | Strict / pessimistic | Permissive / optimistic |
| --- | --- | --- |
| Equal | Accept | Accept |
| Not equal | Reject | Reject |
| Unproven | Reject as unproved | Accept with unresolved status retained |

Under a compatible improvement, a strict accepted assertion remains accepted;
a strict unproved rejection can become accepted. A permissive assertion accepted
as unproven can later be rejected when inequality is established. Neither policy
changes the underlying result. Permissive acceptance must not supply a proof,
justify a rewrite, discharge a mandatory proof obligation, or constrain operands
to make equality hold. A future assumption mechanism would need separate,
explicit conditional semantics; it is not supplied by permissive acceptance.
Source syntax for these assertion forms remains undecided.

Normalized bytes, display spelling, traversal order, and content hashes are not
stabilized by this protocol. Consumers needing persistent canonical identities
must separately version their encoding/normalization scheme; hashes of different
normal forms cannot automatically prove semantic inequality. Cached comparison
results must identify their original operands, semantic procedure/version, and
joint context with preserved scope and nominal identity. Cache unproven results
as provisional, allowing reconsideration with a newer implementation. This does
not promise cross-version validity for implementation-specific proof artifacts.

## Serialization round trips

Value serialization separately requires meaning preservation and an idempotent
canonical scoped reconstruction: for `N = read ∘ show`, require `N(v) ≅ v` and
`N(N(v)) = N(v)`. This includes functions/relations and higher-order results.
Attached association-local `where` clauses implement the first-order source form.
These laws concern a stable, faithful serialization form, not a complete semantic
normal form or byte stability across encoding versions. See
[the source reconstruction contract](inspection-round-trip.md).

## Validation obligations

When implementation begins, retain regression queries for decisive answers and
check that compatible changes preserve them. Add examples where unproven becomes
equal or not equal, differing residual forms stay unproven without evidence, and
both assertion policies preserve proof status. Test scope and correlated contexts,
not just closed literals. Every added mandatory simplification or comparison rule
needs a soundness justification and a termination argument. These are planned
checks, not claims about an implemented cross-version test harness.

If open recursion is introduced, branch repetition or an exhausted expansion
allowance must leave faithful symbolic work, not establish divergence or
inequality. Cycle detection alone does not ensure termination when states keep
changing. Checked or bounded expansion is a candidate safeguard; see
[the open-recursion discussion](open-questions.md#open-recursion-and-the-mandatory-termination-boundary).

Programmer-defined rewrite rules are not part of this milestone. Their discussion
is [backlogged pending a motivating use case](open-questions.md#discussion-backlog-programmer-defined-rewrite-rules).

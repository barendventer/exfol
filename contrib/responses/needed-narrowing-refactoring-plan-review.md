# Review of the needed-narrowing refactoring proposal

Reviewed against upstream commit `458d97d` on 2026-12-18.

Proposal: [Needed narrowing for Exfol](../needed-narrowing-refactoring-plan.md).
This response evaluates the proposal; it does not change the accepted semantics
or approve the implementation phases beyond the recommendation below.

The direction is promising, but the semantic rules need clarification before
implementation. Explicit demand, retained obligations, shared computation and
optional eager scheduling fit Exfol well. They could also provide the
representation needed to solve the guard-ownership problem, but do not solve it
automatically.

## 1. Non-strict application versus deferred strictness

The proposal says an unused argument can fail without affecting the result:

```exfol
(?unused => 5) (...{})
```

But it also says unused arguments still contribute constraints that can later
eliminate dependent results. Both ideas can coexist, but we need a precise rule
defining that dependency. Merely sharing a variable or captured context is
insufficient: that was exactly the mistake in the rejected runtime fix.

We must distinguish a condition governing an argument's possible values from an
independently required condition on the surrounding computation.

## 2. Constraint intersection needs ownership

Section 3.2's instruction to intersect unused arguments' constraints into the
context is too broad. It could be implemented by promoting argument-local guards
into shared requirements, reproducing the regression.

Obligations need explicit ownership and alternative support through substitution,
closures, clouds and reconstruction. Demand determines when to investigate an
obligation; ownership determines what its refutation eliminates. Those should be
separate concepts.

The regression that rejected the previous runtime change was:

```exfol
((?v => ?ignored => v) (99 : not (f 5))) 0
```

The intermediate closure carries the earlier argument's local guard. Its presence
on the callee of the second application does not make it an independently required
condition. Defining this expression must preserve the independent possibility
`f = (5 => 7)`; demanding its conditional result under that possibility has no
outputs. Keep both sides of that boundary in the acceptance tests.

## 3. Demand grades should describe observations

The demand grades should not necessarily form a linear ladder. Knowing an outer
constructor, proving expression existence, proving cloud membership completeness
and comparing two values are different requests. Equality can sometimes finish
without fully materializing either operand. Conversely, display must remain useful
when full materialization is impossible.

Prefer explicit observation requests with dependency relationships over requiring
everything to progress through `exists → shape → alternatives → full`.

## 4. Speculation preserves meaning, not identical finite-budget reports

Speculation may turn a suspension into a proved result or refutation. Therefore
speculation-on and speculation-off runs cannot always return identical statuses.

The useful contract is that both preserve the same meaning. Additional work may
resolve uncertainty, but cannot contradict an earlier decisive answer or silently
discard restrictions.

## 5. Allocation needs invocation identity

The proposed rule that the same occurrence demanded twice yields the same symbol
needs qualification. Reusing one established computation must preserve its symbol,
while two actual calls to the following relation must remain fresh relative to
each other:

```exfol
make = ?ignored => new;
```

Existing tests in `test/NextNominalIO.hs` already enforce that distinction.
Allocation-on-construction is plausible, but construction needs an exact definition
for delayed bodies and speculative work. Source identity alone is insufficient.

## 6. Audit the implementation slices separately

Some implementation assumptions concern the original prototype rather than Next.
The proposal acknowledges that its code claims are unverified. Its audit should
separate the two implementations, strict value-only API restrictions, argument
strictness and eager normalization. Those are distinct issues.

## Literature boundary

The needed-narrowing literature is relevant, but its completeness and optimality
results have specific rewrite-system assumptions. We should not inherit those
guarantees merely by adopting demand-driven evaluation. See Antoy, Echahed and
Hanus, [A Needed Narrowing Strategy](https://www.michaelhanus.de/papers/JACM00.pdf).

## Recommendation and evidence

Proceed with Phase 0 and capture-safe beta reduction under current semantics.
Before changing application semantics, revise the obligation rules and give them
worked derivations covering the guard-locality counterexample, unused failing
arguments, shared variables and reconstruction.

This assessment was a document and source review. No implementation changes or
test runs were performed for the assessment. The runtime regression and validation
evidence are recorded in
[Unknown-callable narrowing and guard ownership](../../docs/agents/work/unknown-callable-narrowing.md).

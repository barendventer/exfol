# Experiment: library definitions of composition and overlay

Higher-order associations suggest these definitions, without using the operator
being defined:

```exfol
compose = { [?f, ?g] => { ?x => ?g(?f(?x)) } }
overlay = {
  [?f, ?g] => {
    ?x => ?f(?x);
    ?x => ?g(?x) where outside(?f, ?x)
  }
}
```

They are candidate replacements, not implemented equivalents of primitive
construction. In particular, the parameterized `outside` guard is not currently
accepted. Keep the primitives until both behavior and the intended constructed
representations have been established. Extensional lookup equivalence is distinct
from canonical literal equality; differing syntax alone is not semantic inequality.

## Property experiment

`test/LibraryOperators.hs` defines the candidates independently of one another so
failure to construct overlay does not hide composition results. The active
`library-operator-tests` suite contains:

- All 256 ordered pairs of relations on a two-value universe, tested for each
  operator at inputs 0, 1 and the out-of-domain value 2. Outputs are compared both
  with the built-in operation and with an independent finite mathematical oracle.
- Twelve additional lookup cases across the two operators: identity, cofinite
  holes, structural and guarded rules, returned empty values, and relation keys.
- All 256 operand pairs per operator checked for literal equality of the returned
  relation against eager built-in construction. Empty relations remain in
  expression position so the unmarked-empty declaration check cannot mask them.

Assertions compare public evaluator values as complete output sets. Failures
include operands, input where applicable, and expected/actual representations.
Stopped evaluation is an error in these complete concrete probes, never a proved
empty result. No required case is pending or an assertion that unsupported behavior
is desirable.

Run inside the pinned environment:

```sh
./scripts/dev shell --command cabal test library-operator-tests --offline
```

Current result: **1,036 examples, 262 passing and 774 failing**.

- Composition passes all 256 finite lookup cases and all six broader lookup cases.
- All 256 composition materialization cases fail: the solver retains an
  application-bearing rule instead of producing the eager composed relation.
  For example, composing two empty relations returns
  `{ ?p0 => ({})(({})(?p0)) }`, whereas built-in composition returns `{}`.
- Overlay's 256 finite lookups, six broader cases and 256 materialization cases
  are blocked at builder construction: `outside requires a closed relation value
  as its first argument`. Supporting an enclosing relation parameter in the guard
  is a prerequisite to this experiment; these results do not disprove its proposed
  relational semantics.

The suite deliberately exposes missing capabilities as real acceptance failures.
`cabal test all` now includes this experiment and therefore does not pass. These
are new requirements, separate from regressions in the established supported
fragment. The experiment changes no evaluator semantics and does not establish
that the primitives can yet be removed.

## Scheduled follow-up

This is now [roadmap priority 8](roadmap.md#priority-8-infer-library-defined-relation-operators),
after ordinary sealed modules: explicit-table composition, scoped parameterized
absence guards, explicit-table overlay, then parity over the existing symbolic
fragment. The goal includes inference of the resulting relation, not only
observational equivalence through a wrapper. Both library and primitive forms may
retain unresolved work; unsupported symbolic data is a shared boundary, not an
additional burden imposed only on library definitions.

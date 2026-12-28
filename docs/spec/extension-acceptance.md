# Extension relationship acceptance matrix

Selected direction, 2026-12-27; prospective syntax, not implemented behavior. See [application contract](application-and-construction.md) and [issue #5](https://github.com/barendventer/exfol/issues/5).

## Sharing and types

Named constrained expressions preserve identity, regardless of whether their alternatives originate in a logical variable or a computation. No implicit per-reference instantiation.

```exfol
b = any {"true"; "false"};
[b,b]
```

Direct tuple construction accumulates alternatives at each index while preserving shared provenance. Explicit parameter selection yields only the two diagonal pairs. Separate introductions, not repeated references, permit independent choices. Defer commitment to both fresh and sealed until after module implementation; fresh remains reserved. Investigate association-local scope and module instantiation then. Types no longer motivate new freshness syntax.

```exfol
typeFrom = ?inhabitants =>
    (?candidate : (any candidate from inhabitants)) =>
    candidate;
Boolean = typeFrom {"true"; "false"};
```

Types are ordinary inhabitant relations. Constraint-position any tests membership without introducing a second association constructor.

| Expression | Required observation |
| --- | --- |
| any ?x from {"true"; "false"} | Either string |
| Boolean "true" | "true" |
| Boolean 5 | Refutation |
| Boolean ?x | Either Boolean string |
| [Boolean,Boolean] | Pair of the same type relation, not pairs of inhabitants |
| [Boolean ?x, Boolean ?y] | Independent logical introductions; preserve joint constraints, no implicit tuple distribution |
| [Boolean ?x, Boolean x] | Shared logical introduction; preserve correlation, no implicit tuple distribution |
| [b,b] | One indexed relation with both alternatives at both indices, preserving shared provenance; explicit parameter selection gives diagonal tuple alternatives |
| [any {1;2}, any {1;2}] | One indexed relation with both alternatives at each index; no implicit distribution |

## Original matrix translated

| Expression | Expected observation |
| --- | --- |
| all (any {1;2}) | {1;2} |
| (?x => all x) (any {1;2}) | {1;2} |
| (?x => [x,x]) (any {1;2}) | [1,1] or [2,2] |
| (?x => [x,all x]) (any {1;2}) | [1,{1;2}] or [2,{1;2}] |
| (?x => [all x,x]) (any {1;2}) | [{1;2},1] or [{1;2},2] |
| (all ?x => all x) {1;2} | {1;2}; input reversal design target |
| (any ?xs => xs) (any {1;2}) | {1;2}; input reversal design target |
| (any ?xs => xs) (any {}) | {}; input reversal design target |
| all {1;2} | {{1;2}} |
| all (any {}) | {} |
| any {} | No results |
| any 5 | Refutation |
| (?x => 5) (any {}) | 5 |
| [5, any {}] | No results |

Definition-site any: f = any {1 => 2; 2 => 3}; f 1 returns 2; all f returns the association cloud. Bare cloud application refutes.

## Constraint propagation

For dupCollect = ?x => [x,all x], applied to any {1:c;2:not c;3}, the result extension is {[1,{1;3}]:c;[2,{2;3}]:not c;[3,{1:c;2:not c;3}]}.

For any {1:c;2:not c;3:d;4:not d}, the collected extensions for selected 1,2,3,4 respectively are {1;3:d;4:not d}, {2;3:d;4:not d}, {1:c;2:not c;3}, {1:c;2:not c;4}. Preserve corresponding outer guards.

Test discovery order, aliases, joint constraints, duplicate/permutation invariance, later refinement of finite and intensional extensions, importer refinement, exact inverse coverage (extra/missing members), unknown completeness, independent siblings surviving refutation, nominal allocation counts, stable reconstruction and termination. Incomplete enumeration is not emptiness.

## Formalization and additional acceptance

Specify hygienic binder/domain elaboration, captured identity scope, precedence and nested variance. These are formalization obligations, not a reopening of the selected design. No special host type machinery.

```exfol
f = (any (?x : odd x) from ?S) => S;
```

| Expression | Expected observation |
| --- | --- |
| f 1 | {1} |
| f 2 | {} |
| f (any {1;2;3;4}) | {1;3} |
| f (any {}) | {} |
| (all ?x from {1;2;3}) => x, applied to {1;2} | Refutation: incomplete coverage |
| Same association applied to {1;2;3;4} | Refutation: extra member |
| ({?x} => x) {1;2} | Refutation: ordinary exact singleton pattern |

Independent odd/even comprehensions over S={1;2;3;4} return {1;3} and {2;4} without changing S outside either comprehension. Test arbitrary expression heads: all (square ?x) from {1;2;3} gives {1;4;9}; with f = any {1=>10;1=>11;2=>20;2=>21}, all (f ?x) from {1;2} gives {10;11;20;21}. These examples assume the intended domain binding of the introduced x; formalize that rule rather than inventing an evaluator heuristic.

Test exact successful coverage as well as rejection for contravariant all and explicit extension equality. Test known collection targets, nested variance and candidate duality equations in both positions. Do not impose exact input coverage on plain any as a special case. Compare `any S` with `any ?x from S` for fresh x, including known sources, empty input and unmatched inhabitants. Test `(?x : eq (all x) {1;2;3}) => 5` for exact extension equality, rejecting proper subsets, supersets and empty input. Nested collection inside clouds and indexed associations remains an independent formalization obligation. Retain non-reducible any/all expressions as valid intensions where justified, distinguish them from suspensions, and test later refinement and reconstruction without premature enumeration or false emptiness.

## Non-strict application and monotonic refinement

| Expression | Expected observation |
| --- | --- |
| ((?x : any {}) => x) 5 | Refutation; explicit impossible constraint |
| ([?x, any {}] => x) [5,6] | Refutation; impossible completeness guard and missing index |
| ((?x : eq x 3) => x) 5 | Refutation |
| ((?x : eq x 3) => x) 3 | 3 |
| (?x => x) (any {}) | No results |
| (?x => all x) (any {}) | {} |
| (?x => 5) (any {}) | 5 |
| (?x => ?ignored => x) 5 (any {}) | 5 |

Preserve lexical identities and independently supported constraints; no successful bindings from refuted contexts. Test reconstruction, resumption, scope and allocation counts. A distinguishing positive case for a binder introduced inside a failing expression remains open.

## Complete tuples and explicit distribution

| Expression | Expected observation |
| --- | --- |
| [any {1;2},3] | {0 => 1; 0 => 2; 1 => 3} |
| [5,any {}] | No results |
| [5,{}] | {0 => 5; 1 => {}} |
| [5,?x] | {0 => 5; 1 => ?x}; known index domain, underspecified output |
| [5,all (any {})] | {0 => 5; 1 => {}} |
| {0 => 5; 1 => any {}} | {0 => 5} |
| (?x => [x,3]) (any {1;2}) | [1,3] or [2,3] |
| (?x => [x,x]) (any {1;2}) | Diagonal alternatives only |
| (?x => ?y => [x,y]) (any {1;2}) (any {3;4}) | Four independent tuple alternatives |

Reject old partial tuple syntax in the migrated parser; preserve grouping. Test jointly incompatible field guards, unresolved and intensional fields, exact matching, shared identities and hygienic elaboration without replay. No primitive arrays or special indexing syntax. Explicit distribution cases are application acceptance targets, not an enumeration algorithm.

Check tuple lookup: (any [5,6]) 0 returns 5; [5,6] 0 and {0 => 5; 1 => 6} 0 refute. all [5,6] returns {{0 => 5; 1 => 6}}. With at = ?i => ?a => (any a) i, at 0 [5,6] returns 5. Derive contravariant tuple observations by comparing each pattern with its hygienic elaboration, including missing and extra indices, incompatible literals and successful complete inputs. Probe `([?x,?y] => x) {0 => 5}`, `([?x,?y] => x) [5,6]`, `([?x,?y] => x) [5,6,7]`, `([1,?x] => x) [2,5]` and `([1,?x] => x) {1 => 5}`. These are derivation probes, not independent tuple-specific acceptance requirements. Preserve explicit impossible-guard refutation. Do not change any/all or ordinary matching to enforce tuple ergonomics; tuples have no implicit exposure. Strengthened library indexing constraints remain a future investigation.

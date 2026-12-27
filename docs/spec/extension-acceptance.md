# Extension relationship acceptance matrix

Selected direction, 2026-12-27; prospective syntax, not implemented behavior. See [application contract](application-and-construction.md) and [issue #5](https://github.com/barendventer/exfol/issues/5).

## Sharing and types

Named constrained expressions preserve identity, regardless of whether their alternatives originate in a logical variable or a computation. No implicit per-reference instantiation.

```exfol
b = any {"true"; "false"};
[b,b]
```

Only the two diagonal pairs are permitted. Separate introductions, not repeated references, permit independent choices. Defer commitment to both fresh and sealed until after module implementation; fresh remains reserved. Investigate association-local scope and module instantiation then. Types no longer motivate new freshness syntax.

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
| [Boolean ?x, Boolean ?y] | Four independent inhabitant pairs |
| [Boolean ?x, Boolean x] | Two diagonal inhabitant pairs |
| [b,b] | Two diagonal pairs |
| [any {1;2}, any {1;2}] | Four pairs from distinct introductions |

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

Test exact successful coverage as well as rejection, known collection targets, nested variance and candidate duality equations in both positions. Retain non-reducible any/all expressions as valid intensions where justified, distinguish them from suspensions, and test later refinement and reconstruction without premature enumeration or false emptiness.

## Non-strict logical introductions and partial matching

Required observations for the redesign, not current evaluator behavior. Assume eq is the ordinary equality constraint.

| Expression | Expected observation |
| --- | --- |
| ((?x : any {}) => x) 5 | 5; independently justified binding survives enclosing failure |
| ([?x, any {}] => x) [5,6] | 5; unrelated failed field does not erase x |
| ((?x : eq x 3) => x) 5 | Refutation; demanded restriction contradicts input |
| ((?x : eq x 3) => x) 3 | 3 |
| (?x => x) (any {}) | No results; no invented inhabitant |
| (?x => all x) (any {}) | {} |
| (?x => 5) (any {}) | 5 |
| [5, any {}] | No results; explicit complete-product construction remains strict |

Also exercise repeated references to surviving binders, nested partial patterns, order of discovery and refinement, capture-safe beta reduction, reconstruction and resumption. Verify that bindings supported only by failed alternatives do not leak, that independently required contradictory constraints still refute, and that comprehension-local binders do not escape their scope. Preserve identity and allocation counts. Formalize the distinction between enclosing definedness and demanded restrictions before implementing dependent rules; do not implement this as unconditional guard removal.

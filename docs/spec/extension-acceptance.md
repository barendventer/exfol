# Extension relationship acceptance matrix

Selected direction, 2026-12-27; prospective syntax, not implemented behavior. See [application contract](application-and-construction.md) and [issue #5](https://github.com/barendventer/exfol/issues/5).

## Sharing and types

Named constrained expressions preserve identity, regardless of whether their alternatives originate in a logical variable or a computation. No implicit per-reference instantiation.

```exfol
b = match {"true"; "false"};
[b,b]
```

Only the two diagonal pairs are permitted. Separate introductions, not repeated references, permit independent choices. Defer commitment to both fresh and sealed until after module implementation; fresh remains reserved. Investigate association-local scope and module instantiation then. Types no longer motivate new freshness syntax.

```exfol
typeFrom = ?inhabitants ->
    (?candidate : (inhabitants => candidate)) ->
    candidate;
Boolean = typeFrom {"true"; "false"};
```

Types are ordinary inhabitant relations. The binary extension relationship itself is the result of successful evaluation, not an implicit projection. Its satisfiability can serve as a constraint; the body explicitly returns the candidate. Unary match and collect are intended hygienic projections of the right and left operands respectively; exact elaboration remains open.

| Expression | Required observation |
| --- | --- |
| {"true"; "false"} => ?x | Extension relationship with candidate constrained to either string; not the bare strings |
| Boolean "true" | "true" |
| Boolean 5 | Refutation |
| Boolean ?x | Either Boolean string |
| [Boolean,Boolean] | Pair of the same type relation, not pairs of inhabitants |
| [Boolean ?x, Boolean ?y] | Four independent inhabitant pairs |
| [Boolean ?x, Boolean x] | Two diagonal inhabitant pairs |
| [b,b] | Two diagonal pairs |
| [match {1;2}, match {1;2}] | Four pairs from distinct introductions |

## Original matrix translated

| Expression | Expected observation |
| --- | --- |
| collect (match {1;2}) | {1;2} |
| (?x -> collect x) (match {1;2}) | {1;2} |
| (?x -> [x,x]) (match {1;2}) | [1,1] or [2,2] |
| (?x -> [x,collect x]) (match {1;2}) | [1,{1;2}] or [2,{1;2}] |
| (?x -> [collect x,x]) (match {1;2}) | [{1;2},1] or [{1;2},2] |
| (collect ?x -> collect x) {1;2} | {1;2}; input reversal design target |
| (match ?xs -> xs) (match {1;2}) | {1;2}; input reversal design target |
| (match ?xs -> xs) (match {}) | {}; input reversal design target |
| collect {1;2} | {{1;2}} |
| collect (match {}) | {} |
| match {} | No results |
| match 5 | Refutation |
| (?x -> 5) (match {}) | 5 |
| [5, match {}] | No results |

Definition-site match: f = match {1 -> 2; 2 -> 3}; f 1 returns 2; collect f returns the association cloud. Bare cloud application refutes.

## Constraint propagation

For dupCollect = ?x -> [x,collect x], applied to match {1:c;2:not c;3}, the result extension is {[1,{1;3}]:c;[2,{2;3}]:not c;[3,{1:c;2:not c;3}]}.

For match {1:c;2:not c;3:d;4:not d}, the collected extensions for selected 1,2,3,4 respectively are {1;3:d;4:not d}, {2;3:d;4:not d}, {1:c;2:not c;3}, {1:c;2:not c;4}. Preserve corresponding outer guards.

Test discovery order, aliases, joint constraints, duplicate/permutation invariance, later refinement of finite and intensional extensions, importer refinement, exact inverse coverage (extra/missing members), unknown completeness, independent siblings surviving refutation, nominal allocation counts, stable reconstruction and termination. Incomplete enumeration is not emptiness.

## Open gates

Exact collection versus membership, empty relationship versus witness demand, binder and quantification scope, precedence, hygienic projection and input reversal remain to be specified. Input reversal cases above are targets, not a license to invent semantics. Investigate association-local and module ownership without implementing fresh/sealed. No special host type machinery.

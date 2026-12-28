# Application, construction and successful argument requirements

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Selected redesign and current implementation

## Selected extension redesign (2026-12-27)

Proposed consolidated contract for review; not implemented behavior. Retain ordinary `=>` associations, non-strict application and noncallable clouds. Withdraw the second association constructor and the proposed `->` migration. Use `any` and `all` for variance-sensitive exposure and collection, with optional `from` supplying a cloud. Use `expression as name` for identity-preserving aliasing. Reserve `anything` and `infallible` without selected semantics.

| Form | Covariant | Contravariant |
| --- | --- | --- |
| any S | Expose inhabitants | Collect supplied alternatives into S |
| all e | Collect exact extension | Exact, refutable cloud matching |
| any e from S | Expose comprehension results | Collect through the comprehension |
| all e from S | Collect comprehension results | Exact, refutable comprehension matching |

These are dual operations, potentially realizable with one underlying operation and variance reversal. Reversal is not arbitrary mathematical preimage inference. Retain both spellings for this proposal; formalize nested variance and hygienic composition, including the candidate equations `all e from S = all (any e from S)` and `any S = any ?x from S` (fresh local x).

The left operand of from is an ordinary Exfol expression, not a restricted pattern. It may filter, transform, refute or return multiple values per source inhabitant. The resulting cloud can be larger than the source. The right operand is a cloud, not a constraint context. Refinement of that source is confined to the comprehension; it does not narrow the source in its outlying scope. This is not wholesale freshening of captured identities. Specify local binder ownership and interactions with captured constraints explicitly.

```exfol
f = (any (?x : odd x) from ?S) => S;
f 2
```
Returns the empty cloud, not refutation. Applied to any {1;2;3;4}, f returns {1;3}; applied to any {}, it returns {}. Contravariant any collects successful matches even when none exist. Contravariant all requires exact coverage, not membership or subset matching. Ordinary singleton cloud patterns remain exact. Preserve the identity-comprehension law in both variances: plain `any S` has no special exact-input-coverage rule. A specified source can filter supplied inhabitants; precise known-source collection and nested variance remain formalization obligations. To require exact equality of a supplied extension, use an explicit constraint such as `?x : eq (all x) {1;2;3}`. Retire the old `...` spelling in the coordinated migration. Collection does not promise termination of enumeration; incomplete evidence is not emptiness.

Idiomatic definitions expose association clouds at definition sites: `f = any {1 => 2; 2 => 3};` then `f 1` returns 2 and `all f` returns the association cloud. A bare cloud is not callable. `all {1;2}` returns {{1;2}}, not {1;2}.

Collection includes satisfying assignments of logical variables and computational alternatives in one shared symbolic solution space. Ordinary selection alone does not narrow the collected extension; constraints established by selection can. Preserve externally refinable dependencies, including joint module exports, imports and reconstruction. Named expressions preserve sharing; no implicit per-reference instantiation. Defer fresh/sealed until modules are implemented; fresh remains reserved.

Non-reducible any/all expressions can be valid representable intensions, not necessarily suspensions. They may become extensional under further refinement. Distinguish symbolic characterization from unfinished evaluator work; preserve resumable obligations when work really is unfinished.

Types are ordinary inhabitant relations. A prospective definition is `typeFrom = ?inhabitants => (?candidate : (any candidate from inhabitants)) => candidate;`. Constraint-position exposure tests membership; exact extension equality uses ordinary equality with all. No special host type machinery or second association constructor is required by the examples so far.

### Non-strict application, logical identity and monotonic refinement

Discover lexical introductions independently of evaluation success; preserve identity, scope and independently supported constraints through substitution, suspension and reconstruction. This does not establish a successful binding in a refuted context. Refinement is monotonic: if the presence of a binding implies an impossible constraint, that binding cannot contribute a successful result. Never discard explicit LHS constraints or weaken exact structural matching because a field or variable is unused by the RHS.

Both `((?x : any {}) => x) 5` and `([?x, any {}] => x) [5,6]` refute. The latter has an impossible completeness guard and its unguarded sparse relation also lacks the second index. Non-strict application permits unused absent arguments, not impossible required matches. Preserve independently supported results outside refuted contexts, without leaking conditional bindings, inventing inhabitants, replaying allocations or exporting local binders. Unknown obligations are not proven failures. A distinguishing example of a logical introduction inside a failed expression supporting an independent successful result remains to be established; do not infer a general partial-match rule from this objective.

### Selected tuple syntax

Remove comma-separated parenthesized partial tuples (including empty and singleton tuple forms); parentheses remain grouping. Retain bracket tuples as hygienic sugar over ordinary indexed association clouds and a joint existence constraint:

```exfol
[a,b] = {0 => a; 1 => b} : not (any {not a; not b})
```

Here the equation describes elaboration, not source equality syntax. Repeated field expressions share the original computations and context, without replay. Completeness requires at least one successful result at each index in a jointly satisfying context, not uniqueness. Multivalued fields accumulate associations locally; no implicit Cartesian distribution, primitive array category, or special indexing syntax. Unknown fields retain their obligations; no enumeration is required merely to represent symbolic fields. Tuples are noncallable clouds. For example, [5,?x] elaborates to {0 => 5; 1 => ?x} once completeness is established: the index domain is known even though the second output is underspecified. The primary use of complete tuples is covariant construction, particularly conjunction of constraints. Contravariant behavior follows solely from the elaboration, ordinary structural matching and guard semantics; no special tuple matching rule is selected. Do not insert an outer any or alter any/all, equality, matching or constraints to obtain intuitive tuple patterns. Document derived contravariant observations once justified; if necessary reconsider tuple sugar rather than change underlying semantics. Explicit nested collection (for example `{0 => any ?X; 1 => any ?Y}`) is an independent formalization question, not a selected tuple behavior. Index via (any a) i or a library relation at = ?i => ?a => (any a) i. A library relation can additionally constrain its arguments to aid solving; its strengthened contract is not yet selected.

Sparse indexed relations remain expressible explicitly, e.g. `{0 => f x; 1 => g x}`; consumers can explicitly expose the cloud with any and apply the exposed associations to an index. Partial tuple sugar was useful covariantly but misleading contravariantly, where apparent arity did not guarantee index coverage. Do not introduce variance-specific syntax restrictions instead.

Explicit parameter selection, e.g. `(?x => [x,3]) (any {1;2})`, is the intended way to obtain separate tuple alternatives. Preserve shared selections and correlations; formalize this with the non-strict application rules, rather than silently distributing tuple fields.

See [acceptance matrix](extension-acceptance.md) for concrete observations, including sharing, guards, exact matching, empty arguments and relational comprehensions. Formalization obligations (not competing design choices): precise binder/domain elaboration for arbitrary expressions, captured identity scope, nested variance, precedence, exact coverage and symbolic reconstruction. Do not silently settle these through implementation heuristics. Coordinate #3, #6 and #8; issue #5 will be reconciled after review.

The laws and examples below describe the **currently implemented strict
prototype**, not the selected redesign. Update their acceptance expectations in
the coordinated syntax/evaluator migration; do not silently reinterpret them now.

## Current prototype relational application law

Application consumes value alternatives supplied by its function and argument
expressions. Schematically, under a shared context:

```text
results(F(A)) = combine applicable lookups f(a)
               for f in results(F), a in results(A)
```

The combination preserves joint constraints and correlations, not an independent
Cartesian product when variables are shared. This equation specifies meaning,
not an eager evaluation schedule or a requirement to enumerate unknown domains.
If either expression has no successful alternatives, the application has none.

A constant relation cannot bypass this argument-existence requirement merely
because it ignores its input. In particular:

```text
constant = ?ignored => 5;
constant(...{}) has no results
constant({}) returns 5
```

The second call supplies an empty choice as an ordinary successful value. The
first supplies no value. A missing argument must not be replaced by a fresh
variable, quoted computation or other invented value.

An unresolved argument computation retains its existence obligation. A body result
may be described conditionally, but cannot be reported as unconditional merely
because the formal parameter does not occur in it. The obligation may be discharged
only by justified reasoning about the actual computation. Caller restrictions
remain attached wherever needed; a witness must not replace the whole solution space.
An unrestricted logical variable already supplied as a value is not by itself an
unresolved argument computation and need not be made concrete before application.

Compilers may change evaluation order or avoid unused work only when they preserve
these observations. This is strictness with respect to absence of argument results,
not a decision about bottom propagation, runtime demand or quoted expression execution.
A quotation explicitly supplies computation as data rather than demanding its result.

## Parameter strictness: explicit constructions, no annotations

Do not add parameter strictness annotations or replace `?` with a non-strict
binder and an implicit forcing protocol. Parameter introduction retains its
existing meaning. Use the existing constructions instead:

- Partial tuples permit independent field contributions; complete products
  require every field computation to succeed.
- Guards can require selected indexed lookups, for example
  `(?args : [args(0), args(2)]) => body`. Unresolved requirements remain
  obligations rather than being treated as absence.
- Curried parameters may receive clouds as ordinary values, preserving absence
  and alternatives as data until explicit precipitation:

```text
keep = ?a => ?unused => a;
keep(5)(...{})       has no results: no second argument exists
keep(5)({...{}})     returns 5: the second argument is the successful value {}
consume = ?choices => ...choices;
```

Cloud packaging does not itself defer computation or guarantee lazy evaluation;
its construction can still retain unresolved work. Use quotations or symbolic
requests with an explicit interpreter/evaluator to represent deferred computation.
The pattern `{?b}` requires a singleton cloud, so it is not a non-strict binder.
Variadic alternatives do not remove the successful-argument requirement either.

There is no universal preference for currying over partial tuples: choose currying
for convenient partial application and tuples for independently available indexed
fields. These explicit conventions avoid adding demand-sensitive matching rules
and obligations for reverse solving, capture and reconstruction. Reconsider sugar
only when a concrete use case demonstrates that the existing forms are inadequate
or consistently cumbersome; no new annotation or force primitive is planned.

## Curried library argument order

Prefer verb–object–subject (VOS) order for curried library APIs: supply the object
or configuration first and the subject being operated on last. This is an API
convention, not a change to application syntax or relational semantics. For example,
`isSubCloudOf objectCloud subjectCloud` tests whether the subject is a subcloud of
the object; `isSubCloudOf objectCloud` is then the useful partially applied selector.
The island example's `subcloudOf permittedCloud island` follows this ordering.

Subject-last APIs accommodate explicit piping if provided by a library or later
syntax. Exfol has no Haskell-style infixization or sections to rearrange curried
arguments at the use site. Do not invert this convention merely to follow the
subject-first reading of an English predicate. Exceptions should have a concrete
usability or semantic reason.

There is currently no established reason that piping itself is unsuitable for
Exfol. A pipeline would need to preserve ordinary application's alternatives,
joint constraints, absence requirements and reusable stopped work; it cannot
silently lift atoms into relations or change relation composition into value
application. This convention neither adds a pipeline primitive nor claims general
pipeline normalization or reverse-solving support. Revisit it if evidence shows
a general tractability problem, rather than assuming one in advance.

## Pipeline decision and alternatives

Settled decision (2026-12-22): non-strict application by default is selected for
the coordinated extension redesign (updated 2026-12-27). Contravariant any now supplies the selected collection boundary; the two pipeline forms remain retained alternatives.
Workflow builders and symbolic programs remain planned independently. VOS remains
the default library convention; no new pipeline or capture syntax is selected.
The recovery example below still describes current strict prototype behavior.

A recovery relation can be expressed with existing cloud values:

```exfol
otherwise = ?fallback => ?primary => ...{
  ...primary;
  (...fallback): not (...primary);
};
```

`otherwise {bar} {foo}` contains failure before application. This packages results;
it does not promise delayed evaluation or suppress symbolic unresolved work.

Retain these alternatives for reconsideration:

| Alternative | Benefit | Trade-off / current disposition |
| --- | --- | --- |
| Two explicit pipeline forms | Ordinary flow and empty-result recovery without changing application | Retained alternative; may address only a symptom of general application strictness |
| Infallible parameter/computation capture form | Callable interface can request the whole argument result space | Retained alternative; prefer an expression within ordinary associations, with application/matching and reverse-solving rules |
| Non-strict application by default | Unused failing arguments do not eliminate results; supports ordinary curried recovery | Selected for redesign; revises absence propagation, preserving shared choices and joint constraints |
| Workflow builders or symbolic programs instead of pipelines | Explicit composition, demand and recovery policies | Planned independently; not a substitute for deciding application semantics |

Contravariant `any` supplies the collection boundary described above, including empty arguments. The previous separate infallible parameter and association-constructor proposals are superseded. The evaluator must recognize collection before absence eliminates a call, preserve caller correlations and retain unresolved completeness obligations rather than inventing witnesses or replaying allocations.

### Implementation policy before migration

Implement and test the current strict semantics until the coordinated migration.
Keep argument evaluation, matching, context ownership and reconstruction boundaries
explicit where useful in their own right. Do not add speculative mode switches or
two parallel semantic engines. The selected non-strict redesign requires revised
acceptance tests and may require a substantial evaluator/solver refactor. Existing
strictness tests record current behavior, not a compatibility commitment.

Strictness is a semantic choice, not an instruction to evaluate every argument
first or enumerate every alternative. Demand-guided scheduling, existence proofs,
shared evaluation and early contradiction detection remain allowed when the
argument-existence obligations and complete solution space are preserved.
Non-strict semantics can avoid argument searches that strict semantics still
requires to establish existence. It can also leave a projected result available
while unrelated work is suspended. Conversely strict semantics can prune a whole
application when argument absence is proved, even if the body ignores it. Neither
is a general performance theorem: measure the demanded work and relevant domains,
not merely the number of early failures.

Needed narrowing provides a precedent for efficient demand-driven solving under
non-strict functional-logic semantics, with optimality results for inductively
sequential rewrite systems. Those hypotheses do not establish optimality for
Exfol's overlapping, higher-order, constraint-carrying relations. See
[Antoy, Echahed and Hanus, A Needed Narrowing Strategy](https://www.informatik.uni-kiel.de/~mh/papers/JACM00.pdf).

## Array relation sugar (historical prototype; partial tuple syntax removed in redesign)

Tuple/array syntax has the semantics of a sum of indexed associations. Using
mathematical index names pending the numeric/array prelude:

```text
(a, b) means { 0 => a; 1 => b }
() means {}
(a,) means { 0 => a }
```

No independent length/extent metadata is implicitly added by this sugar. Thus an
absent trailing field and a shorter array can denote the same value. An API that
needs an intended extent can store it explicitly through ordinary relations.

Association construction accumulates alternatives rather than selecting one
complete array per combination of fields:

```text
(...{3; 6}, ...{1; 2; 4}) means
{ 0 => 3; 0 => 6; 1 => 1; 1 => 2; 1 => 4 }
```

A field whose expression has no results contributes no association. Other fields
survive. A field returning `{}` contributes an association whose output is that
empty value. Unresolved fields retain construction work and its restrictions;
they are not proved absent. Concrete literal representation and inspection obey
the chosen array/choice protocol, rather than retaining source arity as hidden data.

## Complete-product sugar (prototype spelling; selected redesign above)

Brackets require every field computation to have a successful result. They are
sugar over the same indexed array relations, not a new value category:

```text
[a, b, c] means (a, b, c) : not ...{ not a; not b; not c }
[a, b, c] : d means
    (a, b, c) : not ...{ not a; not b; not c; not d }
```

These are hygienic elaboration equations: repeated field expressions denote
shared original computations and their joint contexts, not repeated execution.
`not` observes definedness in the constraint context. Selection exposes the
alternative failure tests; constructing their choice without `...` would itself
succeed and would not implement disjunction. An attached constraint `d` is an
additional conjunct, not a field in the resulting array. Existing precedence
makes `[a, b, c] : d` a guard on the entire complete product.

The constraint filters the whole constructed value. Guarding each indexed
association separately would instead leave a successful empty relation when all
fields were eliminated, and does not implement this sugar. A missing field
therefore eliminates the complete product's result. An unresolved field retains
the obligation and its correlations; it cannot silently disappear. A field
returning `{}` is present and satisfies the existence requirement. Neither an
already partial field value nor its contents are recursively checked.

```text
[] returns {}                         # vacuous conjunction
[5] returns { 0 => 5 }
[5, ...{}] has no results
[5, {}] returns { 0 => 5; 1 => {} }
[5, 6] : ...{} has no results
```

The sugar does not independently select one alternative per field. Under a
shared satisfying context, successful field alternatives accumulate at their
indices just as in parenthesized array construction. Use curried construction
below to obtain separate arrays for combinations of field alternatives.
Evaluation and solving must preserve correlations between field existence, field
outputs and `d`. In particular, witnesses from incompatible assignments cannot
jointly discharge the conjunction. Elaboration must not replay `new`, `free`,
or other effects, nor replace shared output variables with fresh copies.
Inspection can reconstruct the resulting relation with ordinary association
syntax; retaining brackets in the printed representation is not required.

### Product-aware solving

Keep the programmer-facing semantics as sugar over indexed relations. A solver
may discover product structure and use product-shaped internal representations
or specialized solving rules, provided they preserve the desugared meaning,
shared contexts and reconstruction laws in both input and output positions.
Bracket syntax may provide a hint; equivalent hand-written relations must not
acquire different semantics. Prefer recognizing the underlying structure rather
than requiring the hint for useful solving. Operational budgets can still limit
which structures an implementation discovers.

Distinct primitive product semantics are a last resort if inferring and solving
these structures proves impractical in actual programs. They are not introduced
by this decision. Pointwise application/fan-out does not by itself require a new
primitive value category or application operator.

## Curried construction of complete alternatives

A curried constructor first obtains each argument result, then builds an array
from those supplied values:

```text
makePair = ?a => ?b => (a, b);
```

Using the argument-existence law, these are required observations:

```text
makePair(...{})(5) has no results
makePair(5)(...{}) has no results
makePair({})(5) returns ({}, 5)
makePair(...{3; 6})(...{1; 2; 4}) returns six complete array alternatives
```

The six alternatives are (3,1), (3,2), (3,4), (6,1), (6,2), (6,4), in an unspecified
order. They must not be merged into one array with multivalued fields. This differs
from directly placing the selection expressions inside array sugar.

Curried application must retain the intermediate association's captures and the
existence conditions of earlier arguments. Inlining, substitution or subsequent
constraint solving must not erase these requirements when a parameter becomes unused.

This guarantees successful presence of each supplied value, not recursive
completeness of that value. If an argument is itself a partial array relation,
it remains a valid supplied value. Validate its required fields explicitly, for
example through the [inductive allOf selector](structural-recursion.md).
No new primitive strict-product category is required for these construction laws.

## Conformance examples

Test both constant and capturing bodies with empty, successful-empty, symbolic
and multivalued arguments. Retain cross-argument correlations, output identity and
reconstructible residual requirements. Verify the array-sugar expansion and the
curried alternatives separately. A correct implementation must not pass one test
by incorrectly assuming either that every tuple field is required or that every
unused argument can be skipped without preserving its existence obligation.

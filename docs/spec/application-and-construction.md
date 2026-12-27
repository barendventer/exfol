# Application, construction and successful argument requirements

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Selected redesign and current implementation

## Selected extension redesign (2026-12-27)

Supersedes the December 22 unary any/all proposal. Non-strict application and noncallable clouds remain selected. Use `->` for ordinary associations and `=>` for the proposed binary extension relationship (cloud on the left, constrained expression on the right). Use unary `match` and `collect` as ergonomic forward/reverse forms of that one relationship, not independent primitives with separately imposed duality laws. Use `expression as name` for aliasing existing identity without replay or copying. Reserve `anything` and `infallible` without selected semantics.

Idiomatic definitions expose extensions at definition sites:
```exfol
f = match {1 -> 2; 2 -> 3};
f 1
collect f
```
The call returns 2; collection exposes the association cloud. A bare cloud is not callable; explicit `(match cloud) 1` remains legal but is not the normal API convention. `collect` of a bare cloud is a singleton containing that cloud, not flattening. Higher-order consumers use ordinary application.

The intended relationship `xs => x` supports exposure (`xs => ?x`), exact collection (`?xs => x`), constraint use and symbolic unknowns on both sides. A known noncloud left operand is incompatible. Unary forms should elaborate hygienically without introducing programmer-visible spurious names. Input-position matching must inherit reversal: match gathers supplied alternatives including absence; collect matches exact coverage, not subset membership.

Collection includes satisfying assignments of constrained logical variables, not just computational alternatives. Preserve dependencies on externally refinable identities, including across joint module exports, freshening, import and reconstruction. An unknown extension can be a valid intensional cloud-valued atom/constraint, not necessarily a suspension; genuine unfinished obligations remain resumable. Do not mistake incomplete enumeration for emptiness. No semantic branching into separate worlds is required: constraints restrict one symbolic solution space. Ordinary selection alone must not narrow a collected extension, but constraints established by selection can.

Acceptance target (schematic new syntax):
```exfol
dupCollect = ?x -> [x, collect x];
dupCollect (match {1: c; 2: not c; 3})
```
Result extension: `{[1,{1;3}]: c; [2,{2;3}]: not c; [3,{1:c;2:not c;3}]}`.
Also test independent guards c and d on members 1:c, 2:not c, 3:d, 4:not d: selecting 1 eliminates 2 but retains both d-guarded members. Test unconditional shared selection, independent match occurrences, repeated alias/argument demands, named expression sharing (no implicit per-reference instantiation), later refinement of a collected variable and imported collection, duplicate/permutation invariance, exact inverse coverage, empty and unknown extensions, ignored absent arguments and explicit strict products. Preserve nominal identity, guard locality, negative resumption, reconstruction and termination.



Named constrained expressions preserve sharing; no implicit per-reference instantiation. Use `b = match {"true"; "false"}; [b,b]` for the two diagonal pairs. Types are ordinary inhabitant relations: `typeFrom = ?inhabitants -> (?candidate : (inhabitants => candidate)) -> candidate; Boolean = typeFrom {"true"; "false"};`. `[Boolean,Boolean]` contains the same type twice; `[Boolean ?x, Boolean ?y]` permits four independent inhabitant pairs. The binary `=>` returns the extension relationship itself, whose satisfiability can constrain the input; the body projects the candidate. Defer commitment to `fresh` and `sealed` until modules are implemented; `fresh` remains reserved. See the [full acceptance matrix](https://github.com/barendventer/exfol/blob/master/docs/spec/extension-acceptance.md).

Open design gates before dependent implementation: compositional matching rule distinguishing exact collection from ordinary membership (including singleton against larger cloud); empty extension relationship versus demand for a witness; binder/alias and quantification scopes; precedence of the binary form; precise hygienic unary elaboration and input reversal. Do not infer these from operand groundness or silently settle them in the evaluator. Coordinate #3 scope-preserving reduction, #6 guard correctness and #8 retirement. These are selected directions and proposed acceptance observations, not claims of implemented syntax. Independent migration work may proceed.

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
the coordinated extension redesign (updated 2026-12-27). The infallible parameter expression and two
pipeline forms are retained alternatives, not competing active proposals.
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

`collect` contains successful assignments as a cloud (or retains unresolved
collection work), but a collection pattern does not intercept an absent argument
before ordinary application. It is not an infallible parameter binder.

### Infallible parameter expression: design obligations

Prefer an explicit expression interpreted within ordinary associations over a
second association constructor. It captures all results of an argument computation
as a cloud before ordinary application distributes its results: zero results become
an empty cloud, multiple results become members, and unresolved completeness stays
symbolic. “Infallible” does not promise that collection finishes or that budget
exhaustion establishes emptiness. It must preserve correlations with caller variables
and the scope of captured alternatives, not merge unrelated caller worlds.

This is more than an ordinary cloud pattern or `collect` pattern. The evaluator
must recognize capture before argument absence eliminates the call. If recognition
requires reduction, follows a binding, or remains unresolved, reduce or retain
resumable dispatch work rather than silently choosing strict behavior. Expression
placement and permitted nesting remain design questions; no spelling is selected.
Inspection and callable transformations must preserve the capture contract.
Reverse solving must retain obligations about the complete result cloud, including
proof of absence for an empty cloud, when those obligations cannot yet be solved.

A distinct association constructor, provisionally illustrated as `?=>`, is a fallback
if concrete semantic or implementation obstacles justify it. Advantages include
immediate dispatch, explicit transformation domains, and separately enforceable
matching/converse restrictions. Its cost is another callable category that matching,
inspection and transformations must handle. Do not introduce it merely in anticipation
of implementation difficulty.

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

## Array relation sugar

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

## Complete-product sugar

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

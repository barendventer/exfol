# Application, construction and successful argument requirements

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Relational application law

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

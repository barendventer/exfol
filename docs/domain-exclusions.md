# Domain exclusions and guarded associations

A successful lookup counts as defined regardless of its output. In particular,
false, the empty relation, and symbolic values do not allow `else` to fall back.
`unless f` preserves inputs outside f's domain, while `if f` preserves inputs
inside it. The [domain-exclusions example](../examples/domain-exclusions.exfol)
illustrates both tests and their interaction with overlay.

The evaluator already constructs finite/cofinite table operations eagerly. This
pass adds symbolic-input lookup for those constructed tables, including global
identity with finite exceptions. It does not store unevaluated `then` or `else`
operators in relations or change their table semantics.

## Representing the complement

`Constraint.outsideFiniteDomain keys input` means the conjunction of
`input != key` for every supplied key. It does not enumerate the complement or
choose a representative input. Keys can be arbitrary admitted closed values,
including tuples and relations. The scoped kernel represents each disequality
explicitly, supports substitution and fresh import across the entire formula,
and preserves joint correlations.

For a table with an identity background, lookup constructs two kinds of branch:

- The explicit nonempty rows, with their input-equality restrictions.
- The unchanged input, restricted to differ from every exception key, including
  keys whose explicit output set is empty.

Empty exception rows therefore remove inputs from the background, while explicit
nonempty rows replace its outputs. For a finite relation's negative guard, the
background excludes exactly its defined keys. Returned false and empty-relation
values still count as defined rows.

For example, with `primary = { 1 => false; 2 => {} }` and
`fallback = primary else yes`, inspecting `fallback(unknown)` retains:

```text
false                 where unknown = 1
{}                    where unknown = 2
unknown               where unknown != 1, unknown != 2
```

The `!=` clauses are inspection notation, not new Exfol source syntax. These
branches cover the whole input domain without overlap. Combining `(if primary)`
and `(unless primary)` on the same unknown proves a contradiction, rather than
accepting two independently satisfiable branches.

## Solver behavior and existence

Positive unification runs first; each resulting substitution propagates into all
negative constraints. A proved equal pair makes the branch inconsistent. A proved
unequal pair discharges its disequality. Undecided restrictions remain in the
branch formula. Finite occurs-check reasoning also proves `x != [x]` universally
true over finite values.

To establish existence for remaining structural disequalities, the solver builds
a finite witness using distinct tuple arities greater than every existing tuple
arity in that branch. This separates unrestricted parameters from each other and
from existing constructors without manufacturing new atoms or executing `new`.
It then validates all retained disequalities under that witness. Only successful
validation establishes satisfiability; an undecided atom comparison leaves the
branch undetermined. Undecided positive atom equalities also prevent a proof of
satisfiability.

The witness is proof machinery only. Returned roots and restrictions stay
symbolic, describing every permitted assignment. In particular, excluding finitely
many atoms does not restrict the unknown to the remaining atoms in some implicit
finite universe. A finite universe must be supplied explicitly as positive
constraints or relations.

`solutionBranches` exposes each scoped branch and its satisfiability status.
`solutions` still returns every surviving branch, including undetermined ones.
A satisfiable branch can have retained negative restrictions; a nonempty residual
formula does not imply stopped work. The evaluator decodes only proved branches
as constrained results and preserves undecided obligations in stopped work.

## Propagation and limits

Constrained results retain both equalities and disequalities. Tuple products and
subsequent operations conjoin them. A later equality to a forbidden value removes
the branch; an equality to an allowed value discharges the exclusion. Unknown
joint equations/exclusions remain attached to stopped work, never flattened into
independent candidate sets. Diagnostics remain nonsemantic. Source bindings
retain proved-satisfiable contexts and let subsequent required uses refine earlier
names and aliases. Inspection does not mutate those bindings. Strict value-only
APIs and assertions still reject conditions they cannot retain or discharge from
the established module context; see [binding inference](binding-inference.md).

Finite/cofinite domains use the exact disequality machinery above. General
first-order rule domains use the guarded associations described below; undecided
absence remains stopped work and never licenses fallback.

Termination follows from finite formula traversal, occurs-checked variable
elimination, and one finite witness/validation pass per branch. Each witness arity
is bounded by the maximum existing arity plus the finite number of parameters.
No assignment search, fixed-point retry, domain enumeration, or recursive program
execution is introduced. Expansion can still be large. Tests compare symbolic
lookup after refinement against the existing concrete table evaluator across
multiple value categories, alongside scope, disequality, and contradiction cases.

## Symbolic association domains

General first-order `else` and `unless` now construct finite guarded associations.
A guard `outside(r, argument)` means that there exists **no** successful output of
`r` at that argument. This includes successful false, empty, and symbolic outputs.
This notation is an inspection description, not accepted explicit-constraint syntax.

Input, output, and all guard arguments share one normalized local binder scope;
each excluded relation has its own independent binders. Composition freshens that
whole scope, unifies intermediate terms, and substitutes through every guard.
Converse exchanges input and output without moving a guard out of its scope.
Overlay keeps the left associations and adds the left-domain exclusion to each
right association. Finite/cofinite tables retain their existing canonical kernel.
When combined with symbolic rules, an identity background becomes one symbolic
identity association excluding its finite exception keys.

Construction removes exclusions proved irrelevant and associations proved
impossible. It stores the resulting associations and conditions immediately,
not a suspended composition or overlay AST. Unresolved conditions are exact data.
A source relation definition still needs a proof of nonemptiness: a finite witness
pass can establish that at least one guarded association has a solution. Its
failure to find a witness is **unknown**, not empty. Witnesses never specialize
the stored relation or substitute for its symbolic lookup results.

For example, `primary = {[?x, ?x] => {}}` covers equal pairs. In
`primary else {?input => "different"}`, the second association excludes precisely
those inputs. A lookup on an unrestricted input retains the primary's conditional
result and a complementary stopped absence test for the fallback. Neither branch
is selected speculatively. Supplying `[1,1]` or `[1,2]` through explicit resumption
settles that absence test. See [the executable example](../examples/symbolic-domains.exfol)
and [the resumption interface](resumption.md).

Concrete domain membership descends through finite rules and their already
constructed exclusions. Output-only variables inside an excluded relation may
leave membership unresolved; they are existential witnesses, not values the
absence test may choose arbitrarily. These cases stop conservatively. There is
no complete first-order quantified-negation solver in this pass.

Guard construction traverses finite rules and finite products. Unification uses
its existing occurs check. Membership follows a strictly smaller excluded
relation; definitions cannot form cyclic value graphs. The witness pass tests a
finite list of structural candidates once and checks each one. Resumption visits
a finite saved computation once. No automatic fixed-point search occurs.

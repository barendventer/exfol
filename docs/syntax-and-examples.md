# Syntax and semantic examples

A parser implements the syntax slice described below. Examples state intended
semantics; [the evaluator](evaluation.md) implements a finite/cofinite slice with
checked definitions. First-order symbolic patterns and unification are supported; general residual
constraints remain planned. Complete parsable
fixtures are in `examples/*.exfol`, tested by the parser suite. Mathematical laws,
lookup observations, and set-builder notation in this document are explanatory,
not standalone source programs.

## Parser contract

- Source files contain ordinary definitions, `empty` declarations/assertions,
  equality assertions (`assert left == right`), output-emptiness assertions
  (`assert empty expr`), and named module blocks. Definitions need no separator; an optional semicolon may
  follow one. `==` separates assertion operands and is not an expression operator.
  Whitespace, including newlines, separates tokens; `#` starts a line
  comment. A bare lookup is an expression, not a file-level declaration.
- Relation entries use `=>` and are separated by semicolons, with an optional
  trailing semicolon. Tuples use comma-separated elements; `[]` and `{}` are valid.
- Identifiers start with an ASCII letter or underscore and continue with ASCII
  letters, digits, or underscores. Qualified names use dots. Parameters have an
  adjacent `?` prefix; a parameter cannot use a reserved keyword.
- Integers use ASCII decimal digits with an optional leading minus. Strings use
  double quotes with escapes for quote, backslash, newline, carriage return, and
  tab (`\"`, `\\`, `\n`, `\r`, `\t`). Unicode character escapes `\u{HEX}`
  with one to six hex digits are also supported. Raw line breaks and other escapes
  are rejected.
- From tightest to loosest: postfix single-input calls, prefix `if`/`unless`/
  `converse`, left-associative `then`, left-associative `else`. Parentheses override
  grouping. Calls take one expression; multiple inputs use a tuple, as in
  `and([true, false])`. Chained calls such as `curried(a)(b)` are supported.
- Parsing consumes the complete input and reports filename, line, and column on
  failure. Source ranges are retained in the syntax tree. Name resolution,
  capture validation, fresh-tag allocation, empty assertions,
  and constraint solving are separate passes.
- `function { … }`, `injective { … }`, `functions` and `injections` are implemented;
  see [functional relations](functional-relations.md). `this` has no evaluation semantics.
  `this` is reserved for possible lexical self-reference, not as a payload key. Quotation,
  quasiquotation are not implemented. Ordinary `import Alias from "file.exfolm"`
  declarations instantiate compiled artifacts; the CLI compiler can select exports.
  Generative imports use `import new Alias from "file.exfolm"`, freshening owned
  tags while preserving dependency tags. Nonrecursive `let name = initializer in body` expressions are supported. Symbolic builders use ordinary relation syntax, not special forms.

Attached `where` clauses follow an association or declaration initializer and
contain comma-separated `left = right`, `left != right`, `value in relation`, or
`outside(relation, argument)` constraints. Membership requires at least one output
at that input, without returning or selecting the domain relation’s outputs. Association binders scope over input,
output and clauses together. In a declaration clause, its name refers to the
initializer's result; the initializer itself cannot refer recursively to that
name. `where` binds more loosely than relation composition/overlay.

`tag "UUID"` restores an existing nominal identity without running `new`.
`tag` and `outside` are contextual, so ordinary bindings with those names remain
valid. `./scripts/dev source FILE EXPRESSION` prints a complete reusable expression
for supported results, including joint restrictions, captures and tag identities.
Diagnostic inspection wrappers remain separate. See
[the syntax decision and round-trip laws](inspection-round-trip.md).

## Syntax forms

```text
"ready"                         # textual label, equal by contents
Tags { ready = new }            # fresh tag declaration
Tags.ready                      # retrieve that tag value
free                            # fresh unrestricted logical variable
?x                              # association-local bound parameter
true => false                   # association
{ true => false; false => true } # relation literal
f else g                        # left-biased overlay
f then g                        # relational composition
converse f                      # relation reversal (provisional name)
f(value)                        # immediate lookup
["a", "b"]                      # tuple value (including an empty tuple [])
{}                              # empty relation value
```

Tuples are values; a relation applied to a tuple has one input. All builder calls
below use explicit argument values; application builders receive one tuple input. Variadic matching remains future work.
Literal `true` and `false` are distinguished values; `"true"` is a string.
Names such as `f` and `Tags.ready` resolve lexical bindings. Strings do not resolve
names. There is no colon-prefixed literal-symbol syntax in the first pass: use
strings for textual labels and declared `new` tags for constructor identity.

Relation literals list associations as a mathematical set, not as ordered fallback
clauses. Ground entries with the same input contribute all their outputs. The
evaluator also accepts a symbolic identity row alongside ground entries, combining
them as a set. First-order tuple and repeated-variable patterns are also supported. General
constrained patterns and exclusion analysis remain planned. Use explicit `else` to express precedence. Semicolons separate associations. The
`function { … }` adds input exclusions against earlier rows; `injective { … }`
adds output exclusions. Combined modifiers share one ordered row boundary.
Neither checks whole-relation uniqueness; use explicit property constraints. Empty declarations are specified
below; other syntax remains provisional.

## Anonymous free variables

`x = free` introduces an unrestricted logical variable. Each `free` occurrence is
independent; referencing `x` or assigning `alias = x` shares its variable. Fresh
variables are not nominally unequal: subsequent requirements may identify them.
`[free, free]` therefore has two independent variables, while `[?x, ?x]` shares one
expression-local variable. No UUID source or entropy is involved. Allocation is
performed once per occurrence before visiting alternative module contexts, using
structural occurrence paths rather than diagnostic spans.

Inside an association, each `free` is an anonymous local parameter, freshened on
application just like a named output-only parameter. `{free => free}` has two
independent parameters and is not identity; use `{?x => ?x}` for identity.
Anonymous variables do not enable parameterized rule-body execution beyond the
existing structural-pattern fragment. See [the executable example](../examples/free-variables.exfol).

Declarations support `x = free where x != 0` to pre-restrict the new variable.
The name denotes the result within its clause. Retain the full joint restriction,
and apply ordinary required-binding checks if it is inconsistent or unproved.
This does not introduce a value representing an empty solution space. See
[the executable constraints example](../examples/explicit-constraints.exfol).

## Empty declarations and prelude names

```text
yes = { ?x => ?x }
empty no
empty impossible = { "a" => "b" } then { "c" => "d" }
```

`empty no` names the empty relation. `empty name = expr` requires the analyzer to
prove expr returns the empty relation value. Failed lookup is not that value;
use `assert empty expr` to check absence of outputs. Neither form accepts an
unproved obligation.

Reject these definitions:

```text
no = {}                                    # unlabelled empty definition
bad = { "a" => "b" } then { "c" => "d" }     # unlabelled empty result
empty bad = { "a" => "b" }                   # false assertion
```

An unproved assertion receives a terminating diagnostic, not acceptance as proved.
`yes` and `no` are proposed prelude relations, distinct from literal booleans.
Declare them explicitly as above; the evaluator does not load a prelude. Future
prelude documentation should explain why `yes` is global identity rather than a
singleton success token; see [domain guards](#positive-and-negative-domain-guards).

## Named free variables and absence of values

```text
x = free
alias = x
accept = { 2 => true }
ok = accept(alias)
assert x == 2
assert ok == true
local = accept(?fresh)           # fresh for this expression; no module name
assert empty accept(3)          # checks no outputs, without introducing a name
empty no                        # instead names one value: the empty relation
```

Repeated parameter spellings outside associations share an expression-local
variable; separate expressions allocate fresh ones. An escaped result retained by
a name keeps its logical identity across later uses. Association binders still
have their own scope. Failed lookup is not a value that can be named; use
`assert empty` to check its absence of outputs. See
[the binding contract and limitations](binding-inference.md).

## Output-emptiness assertions

```text
yes = { ?value => ?value }
eq = { [?x, ?x] => yes }
assert empty eq([3, 5])
assert empty ({ 1 => 2 } then { 3 => 4 })(1)
```

`assert empty expr` requires proved absence of successful outputs. It binds no
name. A successful output of `{}`, `[]`, `false`, or a free variable makes the
assertion fail; unresolved evaluation or ordinary errors cannot establish
emptiness. A required operand still uses strict evaluation and never drops
pending alternatives. Assertions work at file or module scope with an optional
semicolon. This form tests failure, while `empty name = expr` checks and names
an actual empty relation value.

## Equality assertions

```text
assert { 1 => 2; 1 => 2 } == { 1 => 2 }
assert ({ 1 => 2 } then { 3 => 4 }) == {}
```

Assertions literally compare complete nonempty sets of successful operand value
representations. They do not bind names, interpret symbolic requests, invoke a
semantic prover, or choose substitutions. A representation mismatch is an error;
failed lookup is not a comparable empty value. Existing eager construction and
alpha-normalization occur before comparison. Diagnostic partial equalities and
strict/permissive assertions are separate planned facilities. See
[equality support](evaluation.md#equality-assertions).
The `assert` keyword is reserved. Assertions work inside modules and may use an
optional trailing semicolon. Files containing only assertions can be run through
`./scripts/dev verify FILE` without a `main` exit.

## Symbolic builders and module tags

Builders are ordinary relations returning structured values. Calling a builder
executes that relation, not the symbolic expression it returns.

```text
Expr {
  application = new
  selfRequest = new
}
Maybe { some = new }

applyExpr = {
  [?target, ?arguments] => [Expr.application, ?target, ?arguments]
}
selfExpr = { ?arguments => [Expr.selfRequest, ?arguments] }
makeSome = { ?value => [Maybe.some, ?value] }
getSome = { [Maybe.some, ?value] => ?value }
```

`applyExpr([not, [true]])` builds an application targeting the relation value
`not`; it does not return `false`. `makeSome(5)` returns `[Maybe.some, 5]`.
Exported tags allow direct construction and structural matching; private tags
require an exported interface. Export/import syntax has not been selected.

A target parameter forwards its supplied value or explicit reference. Lexical
binding-reference capture will have separate syntax rather than an overloaded
value-level `symbol-of`. Quotation and quasiquotation will provide expression
construction syntax with explicit insertion; their punctuation is still open.
The ordinary `selfExpr` builder only constructs a tagged value: the recursion
scheme/evaluator must supply its self-reference meaning. It does not magically
capture the defining relation. The implemented `reduce` scheme binds it to the
explicitly supplied program relation and retains that target in refused requests.

## Boolean relations

```text
not = { true => false; false => true }
and = {
  [false, false] => false;
  [false, true]  => false;
  [true, false]  => false;
  [true, true]   => true
}
```

The calls below are lookup observations, not standalone definitions. Binding a failed
lookup as an ordinary definition would be a static error.

Expected observations:

```text
not(true)                         # succeeds with false
not("other")                      # fails
and([true, false])                 # succeeds with false
(not then not)(true)               # succeeds with true
```

## Predicates as relations: truth through definedness

Alongside literal boolean results, explore predicates as restricted identities:
they return the input when accepted and have no output otherwise. These are
semantic examples, not a commitment to predicate declaration syntax.

```text
P = { "a" => "a"; "b" => "b" }
Q = { "b" => "b"; "c" => "c" }

P("a")                         # succeeds with "a"
P("c")                         # fails; does not return literal false
(P else Q)("c")                # succeeds with "c": relational OR
(P then Q)("b")                # succeeds with "b": relational AND
(P then Q)("a")                # fails
```

For this restricted-identity fragment, relational TRUE is global identity and
relational FALSE is the empty relation. They are distinct from literal `true`
and `false`. Overlay agrees with union, and composition agrees with intersection;
both are commutative and idempotent here, although not on arbitrary relations.

The following are mathematical laws, not declarations; a definition whose result
is empty must use `empty name = expr`:

```text
P else no = P
P then yes = P
P else yes = yes
P then no = no
P else P = P
P then P = P
```

### Positive and negative domain guards

`if f` and `unless f` are relations that test definedness and preserve the input:

```text
if f     = { x => x | x in dom(f) }
unless f = { x => x | x outside dom(f) }

if f = unless (unless f)
if no = no
unless no = yes
if yes = yes
unless yes = no
```

The set-builder notation above specifies semantics, not executable syntax. A
successful output of literal false, an empty relation value, or a symbolic
recursion request all make `if f` succeed and `unless f` fail at that input.
`if f` discards f's outputs; it is a domain predicate, not f itself.

For example, this finite relation has three successful inputs despite the different
kinds of outputs:

```text
f = { 1 => "a"; 2 => false; 3 => {} }
assert (if f) == { 1 => 1; 2 => 2; 3 => 3 }
```

Thus `if f` tests whether at least one output exists, not whether that output is
literal true, nonempty as a relation, or eventually evaluable as a symbolic request.
At an input outside f's domain it fails. `unless f` tests the complementary domain
and also returns the unchanged input.

This explains the proposed prelude definition `yes = { ?x => ?x }`: global
identity is truth everywhere, so `if yes` succeeds on every input. It is also the
identity for `then` on either side of any relation.

The alternative `{ {} => {} }` is identity restricted to the single value `{}`.
It is a concrete singleton table and can represent truth over a unit domain,
using the empty relation as its sole token. Its converse is itself and composing
it with itself leaves it unchanged. However, `if ({ {} => {} })` succeeds only on
`{}`. Composing it before a relation restricts that relation's inputs to `{}`;
composing it afterward keeps only outputs equal to `{}`. It is therefore not a
general composition identity or an everywhere-successful domain guard.

Either relation could serve as the value returned by a successful equality test;
existence of that returned value is independent of its own domain. In particular,
calling `{ {} => {} }` on `{}` successfully returns `{}`. That returned empty
relation is a value, not failure. A unit-domain truth relation is useful when an
interface deliberately uses that token; global identity remains the intended
prelude `yes` for general relational control flow. Both are distinct from literal
booleans.

Ordinary overlay after a guard permits fallback when the guarded body fails:

```text
((unless f) then g) else h
```

This tries g where f is undefined, but uses h wherever the entire left branch is
undefined, including when g fails. A conditional committed to the guard is:

```text
((unless f) then g) else ((if f) then h)
```

If f is undefined and g fails, this expression fails rather than trying h.
The positive counterpart is `((if f) then g) else ((unless f) then h)`.
No special ternary conditional syntax or precedence has been selected; parentheses
make these ordinary relational compositions explicit.

Start negation experiments with an explicit finite universe represented by a
restricted identity:

```text
U = { "a" => "a"; "b" => "b"; "c" => "c" }
U then (unless P)             # expected { "c" => "c" }
```

This composition denotes identity on `dom(U) \\ dom(P)`. Test that `"c"` succeeds,
`"a"` fails, and values outside U fail. The evaluator supports global complement for finite tables and finite
modifications of identity. First-order symbolic complements construct guarded
associations, retaining undecided absence as stopped work; see [domain exclusions](domain-exclusions.md). Do not implement negation by an unbounded search for failure.

Also test the separation between acceptance and literal truth:

```text
returnsFalse = { "a" => false }
returnsFalse("a")               # succeeds, returning literal false
returnsFalse("b")               # fails
```

A symbolic recursive request likewise counts as successful output, not negative
evidence. Failure-driven fallback must not execute that request to decide whether
to select an alternative. Ordinary relations that transform inputs are not
automatically predicates; restricting these boolean laws to subidentities matters.

## Symbolic identity and alpha-equivalence

```text
identity = { ?x => ?x }
renamedIdentity = { ?value => ?value }
```

Expected: both definitions are alpha-equivalent. Identity returns its input,
including a relation or symbolic expression, without interpreting it. The prelude `yes` is the same identity definition. Both
`identity then not` and `not then identity` denote `not`.

## Overlay and commitment

```text
f = { "a" => "b" }
g = { "a" => "c" }
h = { "c" => "d" }
fallback = { ?x => "default" }
```

Expected: `(f else fallback)("a")` returns `"b"`; lookup at `"z"` returns
`"default"`. `(f else g) then h` is empty, while
`(f then h) else (g then h)` contains `"a" => "d"`. Empty-result examples must
use `empty name = expr` when expressed as accepted definitions.

## Multiple outputs and failed intermediate matches

```text
r = { "a" => "b"; "a" => "c"; "z" => "missing" }
s = { "b" => "answer"; "c" => "answer" }
```

Expected: `r then s` contains exactly `"a" => "answer"`. The failed intermediate
match contributes nothing, and duplicate successful paths do not duplicate an
association. The library returns a list of distinct output values; the CLI prints each
alternative on its own line. The semantic test checks the set of outputs.

## Constrained parameters

Parameters are symbolic logical variables, not independent bags of values:

```text
duplicate = { ?x => [?x, ?x] }
choices = { "a" => 1; "b" => 2 }
```

`duplicate(5)` produces `[5, 5]`. Its output components cannot vary independently.
Matching against `choices` yields the joint constraint (mathematical notation):

```text
(x = "a" AND y = 1) OR (x = "b" AND y = 2)
```

It must not admit `"a" => 2`. Conjunction combines simultaneous requirements;
disjunction combines alternative matching associations. Inconsistent constraints
remove only their branch. An ordinary independently checked parameter or let
binding with no solutions is a static error. `assert empty expr` checks absence
without a binding; an `empty` declaration instead names a returned empty relation.
Nonrecursive lexical `let` expression bindings are implemented; separate parameter declaration syntax remains open.

Test these separately: a variable constrained to equal `{}` has a satisfying value;
a variable constrained to equal both `1` and `2` has none. A relation with one
inconsistent branch and one surviving branch remains nonempty. Solving and
diagnostics must terminate, including for rejected unsupported constraints.

### Eliminated branches and explanatory records

For inconsistent parameters, test joint constraints such as `x = 1 AND x = 2`.
The solver may retain the conflicting refinements and their origins for an error
message. The solution space remains empty with or without this record; later
constraints cannot revive it. Explanations may describe a contradiction rather
than manufacture a concrete value satisfying an impossible constraint.
Run the same cases with provenance enabled and disabled, requiring identical
semantic results and static acceptance decisions.

```text
source = { "a" => 1; "b" => 2 }
acceptOne = { 1 => "accepted" }
result = source then acceptOne
expected = { "a" => "accepted" }
```

The intermediate constraint for the `"b"` branch requires `2 = 1` and is
unsatisfiable. The final result has exactly the associations of `expected`.
This must hold whether the compiler discards the branch or retains an eliminated
record as diagnostic metadata. The record is not a relation member and cannot
affect domains, equality, cardinality, association iteration, `if`/`unless`,
`else` precedence, reversal, or later composition.

An optional explanatory view can show the eliminated source association, the
failed intermediate match, and the input `"b"` as a witness that the expected
path does not survive. Such explanations are separate from association iteration.
For richer symbolic constraints, retain conflict evidence where available without
promising a concrete witness for every supported diagnostic.

## Relation reversal

`converse` is a provisional prefix operator that swaps inputs and outputs:

```text
forward = { "a" => 1; "b" => 1; "c" => 2 }
backward = converse forward
# backward contains { 1 => "a"; 1 => "b"; 2 => "c" }
```

The following are mathematical laws, not declarations:

```text
converse (converse f) = f
converse (f then g) = (converse g) then (converse f)
converse yes = yes
converse no = no
```

Reversal does not generally distribute over `else`: its domain-based precedence
becomes precedence by the original outputs after reversal.

Symbolic reversal exposes a representation requirement:

```text
constant = { ?x => "fixed" }
reversedConstant = converse constant
# Symbolic result: { "fixed" => ?x }
```

The symbolic output parameter describes every possible original input. It must
retain its binding scope even though lookup does not determine a concrete value
for it. The result is not an undefined name, a fresh atom, or one arbitrarily
chosen value. Its lookup/enumeration interface remains to be designed, with
analyzer termination required. Parameters have constrained logical-variable
semantics, including when they occur only in outputs. Reversing identity yields
identity.

## A defined symbolic recursion step

```text
loop = { ?x => selfExpr([?x]) }
```

Under a recursion scheme interpreting self requests relative to `loop`,
`loop("a")` succeeds with a self-application request with argument `"a"`.
No second step occurs automatically. Identity preserves
this expression as a value. Matching symbolic structure must permit another
relation to inspect and transform the request without executing it.

The enclosing recursion scheme must associate the self request with the defining
relation, not a spelling-dependent name. The builder itself does not capture it.
The generic reducer retains this target and its saved argument bound as ordinary
data. Broader recursion schemes remain open.

## Failure, empty values, and syntax values

```text
returnsEmpty = { "a" => {} }
returnsSyntax = { "a" => applyExpr([not, [true]]) }
```

Expected: `returnsEmpty("a")` succeeds with the empty relation; lookup at `"b"`
fails. `returnsSyntax("a")` succeeds with symbolic data, not `false`.
`not(true)` succeeds with `false`, which is also distinct from lookup failure.

## Freshness and variadic expressions: later test obligations

- Module tag declarations may use `Maybe { some = new; ... }`. `Maybe.some`
  resolves an ordinary fresh tag value, not its spelling. Distinct declarations,
  including in different modules, must compare unequal; importing or aliasing a
  tag must preserve equality. A tag and a builder relation using that tag are
  distinct values. Exported tags permit direct structural construction/matching;
  private tags require an exported interface for external access.
- Do not conflate declaration-time `new` with runtime allocation requests.
  Persistent identity and module-instantiation behavior remain open.
- Building two fresh-allocation request expressions does not allocate two atoms.
  A selected evaluator executes allocation using an explicit supply or effect
  protocol; its outputs have distinct fresh identities.
- Symbolic constructors support finite argument sequences of different lengths.
  Define sequence-pattern binding before adding variadic relation rules.
- Quote/quasiquote examples must cover fresh tags, strings, bound references, embedded
  relation values, and insertion without accidental variable capture.

## Returned relations and enclosing references

Inner input parameters bind locally and shadow outer parameter spellings. An
output reference otherwise resolves to the nearest enclosing parameter.
`^(expression)` explicitly uses the immediately enclosing association scope,
including in an input. Nonrecursive `let name = initializer in body` expressions
provide supporting lexical names; they have the lowest expression precedence.
See [captures](captures.md) and [the executable example](../examples/captures.exfol).

See [reusable stopped computations](residual-source.md): a refusal must expose
ordinary reconstructible source with saved operands, scope, constraints and
resolved effects. Single residuals and per-alternative output are implemented;
a single expression combining mixed completed/stopped alternatives remains open.

## Built-in kind domains

`kinds [relation]` is an identity restriction accepting only relation values.
Other names are `boolean`, `integer`, `text`, `tag` and `tuple`; lists denote
allowed sets. Applying such a domain to a free variable retains a constraint,
without selecting a value. `unless kinds [relation]` accepts nonrelations.
Use `where r in kinds [relation]` for an explicit attached clause.
Primitive usage infers the same restrictions on unknown operands. See
[kind constraints](kind-constraints.md) and the
[executable example](../examples/kind-constraints.exfol).

## Optional symbolic reduction

The generic expressions `reduce([applyTag,selfTag,quoteTag,program,input])` and
`reduce([applyTag,selfTag,quoteTag,expression])` select a terminating interpreter
for ordinary tagged request data. `reduce` is reserved; `foldList` is an ordinary
identifier used by the [Exfol-defined fold](../examples/inductive-lists.exfol).
See [protocol, scope and refusal behavior](inductive-evaluation.md).

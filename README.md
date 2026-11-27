# Exfol

The first Haskell representation skeleton is in [Exfol.Core](src/Exfol/Core.hs).
See [development instructions](docs/development.md) for the Nix/Cabal environment,
tests, and current validation limitations. A source-located parser, `.exfol` syntax highlighting, and a finite/cofinite
relation evaluator and first-order symbolic matching/composition are implemented. Run
`./scripts/dev eval examples/evaluation.exfol` to evaluate the named `main` exit.
See [evaluation interfaces and support limits](docs/evaluation.md); general symbolic
constraint solving remains incremental. Guarded first-order domains and explicit
saved-work resumption are available; see [the contract](docs/resumption.md).
Use `x = free` for a fresh unrestricted logical variable; aliases share it and
later required uses refine it. Try `./scripts/dev eval examples/free-variables.exfol`
for independent variables and inferred equality.
Try `./scripts/dev eval examples/parameters.exfol` for parameter examples, or
`./scripts/dev inspect examples/residuals.exfol 'accept(x)'` to inspect stopped work.
See [residual results](docs/residual-results.md) for the completion/existence distinction. Fresh nominal tags are supported through an
injectable UUID source; try `./scripts/dev eval examples/fresh.exfol`.
Run `./scripts/dev eval examples/binding-inference.exfol` to see later uses refine
earlier named variables and aliases. See [binding inference](docs/binding-inference.md)
for call-local parameters, constraints, absence checks, and current limitations.

For a small logic puzzle, run
`./scripts/dev eval examples/knights-and-knaves.exfol`. Three free variables are
refined by the speakers' statements; the program does not enumerate candidate
assignments or use recursion. Alice and Carol are knaves, and Bob is a knight.

With Nix installed, run `./scripts/dev editor` to open the configured VS Code
environment, `./scripts/dev build` to build, or `./scripts/dev test` to run tests
and doctests. `./scripts/dev verify examples/assertions.exfol` checks source
assertions such as `assert not(true) == false` without requiring an exit binding.
Run `./scripts/dev help` for all tasks. The higher-order acceptance
suite currently includes deliberate failing tests for missing features; see
[validation status](docs/development.md#validation-status).

- `empty no` declares a name for the empty relation. `empty name = expr` is a statically checked assertion that `expr` is empty. Ordinary `no = {}` is a static error. Proposed prelude declarations are `yes = { ?x => ?x }` and `empty no`.

The first pass omits literal-symbol syntax: strings supply textual labels, while
module-bound `new` tags supply distinct identities.

Open questions and candidate solutions are recorded in [the design notes](docs/open-questions.md).
The [data and codata notes](docs/data-and-codata.md) explain finite relational
constructor encodings and the separate interpretation needed for infinite behavior.
Planned implementation phases are recorded in [the roadmap](docs/roadmap.md).
The [implementation approach](docs/implementation-approach.md) selects Haskell and
records readability, documentation, doctest, and teaching expectations.
See also [requirements and extension boundaries](docs/requirements.md) and the
[syntax reference and semantic examples](docs/syntax-and-examples.md).

The following bullets describe the design, including planned features. The
[evaluator support boundary](docs/evaluation.md) identifies what runs today.
`yes` and `no` below are explicitly declared names, not automatically loaded.

- Exfol is an experimental programming language whose basic building block is an association between two values.
- Associations compose through an overlay operator, `else`, to form relations that serve as functions.
- `f else g` has all of `f`'s behavior at any input where `f` is defined. Only where `f` is undefined does it have `g`'s behavior. Where neither is defined, the overlay is also undefined.
- Equivalently, `f else g` contains all associations in `f`, together with the associations in `g` whose inputs are outside the domain of `f`. This precedence applies to `else` itself, independently of the `function` keyword.
- The empty function is a two-sided identity for `else`: `no else f = f` and `f else no = f`.
- Functions compose through inner joins using the `then` operator.
- Built-in nonrelational values remain distinct from relations. `then` never
  implicitly pipes a primitive value; any future piping syntax is separate.
  Programmer-defined data families use relations over the fixed built-in value
  categories. `this` is reserved for possible self-reference, with no semantics yet.
- Primitive reversal, provisionally `converse f`, swaps every association's input and output. It is involutive and may turn a function into a multivalued relation; it does not undo effects.
- In the first pass, `then` and `else` execute immediately at compile time to construct their resulting inspectable relations. Compile-time expansion and binary-size consequences are deferred concerns; runtime deferral is not part of the initial plan.
- `f then g` is relational composition: it contains `(x, z)` exactly when some intermediate value `y` satisfies `(x, y)` in `f` and `(y, z)` in `g`. Equivalently, `(f then g)(x)` is the union of `g(y)` over all outputs `y` of `f(x)`.
- The composition is defined at an input exactly when at least one intermediate value reaches an output in `g`. Undefined intermediate lookups contribute no outputs, and duplicate paths to the same association do not duplicate that association.
- `then` is associative: `(f then g) then h = f then (g then h)`.
- The empty function is a two-sided annihilator for `then`: `no then f = no` and `f then no = no`. An entirely empty composition must still be explicitly labelled `empty` under the static-analysis rule.
- Exfol must be able to express the identity relation `identity`, associating every value with itself. Its first-pass symbolic definition is given below. It is a two-sided identity for `then`: `identity then f = f` and `f then identity = f`.
- The accepted first-pass representation for identity is a single symbolic association `{ ?x => ?x }`, with `?x` bound locally to the association. Matching and substitution give it meaning; alpha-equivalence makes parameter names irrelevant to definition equality. Concrete-instance enumeration is separate from inspecting the symbolic definition.
- The empty tuple `[]` is the preferred unit value; `{ [] => [] }` describes its singleton domain. Global identity is the unit of relational composition, which is a separate notion.
- Composing two functions with `then` yields a function: its lookup is `g(f(x))` when both lookups succeed, and is otherwise undefined.
- There is no primitive recursion. Recursive computation must produce symbolic expressions through an explicit recursion scheme; the runtime may or may not evaluate those expressions.
- A recursive relation can return a symbolic self-application through a builder such as `selfExpr([p, ...])`, with self-binding details still to be determined. This is a successful one-step result: symbolic expressions are values that can be matched on, consumed, and transformed without evaluating the computation they describe.
- Definedness concerns whether that step produces an output, not whether repeated evaluation terminates. Even a symbolic request whose repeated evaluation recurs forever is a defined output. It is distinct from an undefined lookup/failure and from the empty relation, which may itself occur as a returned value.
- Different evaluators may attach different execution semantics to Exfol expressions, potentially including concrete, abstract, and partial evaluation. Whether and how these evaluators can themselves be defined as Exfol relations, supported by a small set of runtime primitives, is an open question.
- Functions are extensional maps, so their definitions and properties can be inspected and discussed instead of treating them as black boxes.
- Composing functions should produce an understandable definition, and safe lookup should always be available.
- Static analysis should be possible without a type system that classifies values.
- Parameters are symbolic logical variables refined by constraints, preserving shared occurrences and correlations. Unsatisfiable branches disappear; an independently checked binding with no satisfying value is a static error (`assert empty` checks absence without a binding, while `empty` names a returned empty relation). Equality to the empty relation is a valid constraint, distinct from having no satisfying value. Solver extensions, including experiments with inductive structures, must preserve termination.
- Associations eliminated by constraints are absent from the final relation's behavior. Optional diagnostic records may explain eliminated branches and provide witnesses or counterexamples where available, but are not associations and cannot affect relational operations.
- Static analysis must terminate on every input. Definitions do not execute recursion; they can only represent it symbolically. The analyzer does not run symbolic recursion to completion. Termination does not by itself promise complete answers to every semantic question; handling unsupported or unknown cases remains a design question.
- Definitions that yield an empty function must be explicitly labelled `empty`. A composition that would yield an empty function is a static error unless explicitly labelled `empty`.
- A planned `function` keyword designates a relation that maps each input to at most one output. It also changes evaluation so that the first match on an input short-circuits further matching.
- Functions can be considered total over the domains implicitly encoded by their definitions.
- The programming paradigm emphasizes failure-as-negation: invoking a function on a value outside its domain fails, and this failure can guide control flow.
- `if f` is identity restricted to the domain of `f`; primitive `unless f` is identity on its complement. Both preserve the input on success. `if f` is a programmer-friendly equivalent of `unless (unless f)`. Guards test one-step output existence without evaluating returned symbolic expressions.
- The initial demo will establish a simple basis of boolean logic and boolean operators, showing the static analyses possible without a conventional type system.
- Effects, polymorphic functions, and related features will be explored after that basis is established.
- Module declarations can use `new` to introduce practically unique tag symbols, deliberately forcing inequality despite structural similarity. Qualified names resolve these values; aliases and imports preserve their identity. Declaration-time tag creation is distinct from runtime fresh-allocation requests.
- An alternative interpretation is that types are descriptive: they follow naturally from a value's definition rather than being imposed separately.

A mobile CodeMirror playground runs the same Haskell evaluator through WebAssembly.
Build it with `./scripts/dev playground-build`, then preview with
`./scripts/dev playground-serve`. See [the playground guide](sites/exfol-playground/README.md).

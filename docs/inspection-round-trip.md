# Reusable inspection: attached constraints and round trips

Attached `where` clauses are implemented for associations and declarations.
The first-order source renderer handles finite/cofinite/guarded relations and
joint solution spaces, including lexical captures and their shared contexts.
Bounded parameterized application and output mapping are covered too. The examples
below are runnable syntax.

```text
x = free where x != 0

nonzero = {
  ?v => ?v where ?v != 0
}

restrictedOutputs = {
  ?input => ?output where ?output != ?input
}
```

## Whole-association scope

Derive an association's implicit local binders by traversing its input, output,
and constraints together. Repeated parameter names share a binder. Include
parameters occurring only in the output or constraints; renaming local parameters
cannot change the represented value. Constraint failure removes the association;
unresolved constraints cannot silently be treated as satisfied or impossible.

This supplies the scope an explicit `bind` would otherwise introduce, without
repeating the parameter list. Nested associations introduce their own local
scopes. Equal parameter spellings in separate associations do not establish
sharing. Captures must remain distinguishable from local parameters. Any values
or logical variables shared across associations need explicit lexical supporting
bindings, included in the emitted source. Explicit `^(expression)` references
and nonrecursive `let name = initializer in body` bindings implement this distinction.
See [capture scope and reconstruction](captures.md).

In `x = free where x != 0`, `x` names the initializer's result only in the
clause. It is unavailable in the initializer, so this does not permit recursive
execution. The clause follows the entire initializer, including `then`/`else`.
Use comma-separated conjunctions of `left = right`, `left != right`,
`value in relation`, and `outside(relation, argument)`. `=` refines structural variables; it is distinct
from bare assertion comparison `==`. `outside` requires a closed relation value
and means that no output exists at the argument, including returned empty values.
Membership requires some output instead, retaining any inferred joint restrictions.
Kind masks print as positive membership in both nested associations and saved work.
Neither spelling turns an unproved requirement into success.

Association equations specialize input, output, and guards together with an
occurs check. Disequalities become exclusions from structural equality; undecided
atom equations remain guarded obligations. Declaration clauses use the existing
joint solver and required-binding checks. Unknown obligations remain stopped
work, never proof of success or failure. Nested symbolic literals retain their
local and enclosing scopes during construction and specialization.

The parser descends through finite syntax. Each equation uses finite occurs-checked
unification; each clause folds a finite alternative product and terminating context
merge. Guard values are already constructed finite data, and no constraint clause
unfolds program recursion or starts an unbounded search. Expansion can be large,
but there is no fixed-point or retry loop.

## Required Show/Read guarantee

Show/Read for relation values is a core language requirement. Inspection must
produce a complete, directly reusable source definition, not a description the
programmer must manually translate. The guarantee includes relations produced
through higher-order operations such as composition and map; those operations
must preserve reconstructible data rather than introduce opaque closures.
This is an invariant for ongoing development, not a claim that current
`renderValue` already satisfies it. The first-order acceptance cases pass;
higher-order extensions must preserve this guarantee. Extend coverage when admitting new values or
transformations rather than weakening either law.

Let `read` mean parsing and constructing the printed value, and define
`N(v) = read(show(v))`. Require both:

1. **Meaning preservation:** `N(v) ≅ v`. Preserve relational behavior, complete
   alternatives, domains and exclusions, joint constraints, captures, logical
   sharing, and nominal tag identity.
2. **Representation stability:** `N(N(v)) = N(v)` in the canonical scoped
   representation. One round trip reaches a stable serialization form.

The second law alone is insufficient: printing every relation as `{}` would be
idempotent while destroying meaning. The first law allows a different internal
representation, while the second prevents repeated round trips from continuing
to change that representation. Canonical binder numbering handles alpha-renaming;
raw allocation IDs from separate evaluator sessions are not the equality criterion.
Logical sharing must be preserved without treating those IDs as nominal tags.

This is a stable serialization form, not a complete semantic normal form.
Semantically equivalent relations may have different stable representations.
Neither law requires deciding arbitrary function equality or interpreting
symbolic recursion. Stability is within a specified serialization/encoding
version; byte/hash compatibility across versions remains a separate policy under
[the normalization contract](normalization-contract.md).

## What implementation must provide

- Express every semantic component of a constructed relation in source, including
  restrictions introduced by composition, overlay, and converse. `where` provides
  a place for these restrictions; its constraint language must actually represent
  them, including joint alternatives and symbolic domain exclusions.
- Serialize nested relation values and lexical captures with their complete
  scopes. Include any necessary local supporting bindings in the emitted
  expression/definition; the user must not supply missing captures manually.
- Provide an identity-preserving source encoding for nominal tags. Printing `new`
  allocates another identity and violates the guarantee. The source form `tag "UUID"` restores that identity without an allocation
  effect. `tag` is contextual; ordinary bindings and calls with that name work.
  Restored identities are recorded so the injected generator cannot return them
  later as fresh. This is an identity reference, not an authenticity certificate.
- Keep diagnostic provenance outside the reusable value. If stopped computations
  are printed for reconstruction, preserve their stopped status and resolved
  effects; they must not turn into successful values or execute recursion merely
  by being read.
- Test print/parse/construction round trips and second-round representation
  stability for ground and constrained values, finite/cofinite/guarded relations,
  output-only and constraint-only parameters, sharing, captures, nominal tags,
  and higher-order results. Structural canonical-scope checks can validate the
  reconstruction without a general extensional equality decision procedure.

## Using reusable inspection

`./scripts/dev source FILE EXPRESSION` prints only a reusable expression, also
available as `renderSourceOutcome` in the library and the browser response's
`source` field. For example, inspecting `x` from `x = free where x != 0` produces
an expression like `({ [] => ?s0 where ?s0 != 0 })([])`. It can be pasted after
`result =`. Complete alternatives become rows of a single relation, preserving
correlation rather than independently selecting each tuple component. Variables
in that source are locally scoped; reconstruction does not alias the original
session. Nominal identities are preserved.

`renderValue` supplies source for closed values; logical values need their whole
solution context and must use `renderSourceOutcome`. The diagnostic `inspect` and
`explain` wrappers are not source expressions. Stopped results return a source
rendering error, including when other outputs are known; unknown work is never
silently dropped. Proved failure renders an expression with no outputs, which
can be used in `assert empty` but cannot initialize an ordinary required binding.

Cofinite tables render using eager `unless` and `else`; the finite exception domain
removes every exceptional key before explicit outputs are added. Holes stay holes.
Nested local scopes print distinct parameter namespaces. Strings use ordinary
characters and source escapes, including `\u{HEX}` for control characters.

## Active integration coverage

`round-trip-tests` reads programs from `test/round-trip/` and reconstructs rendered
values through the real CLI. Behavioral probes cover successful outputs, failed
lookup, returned empty values, exclusions, and repeated output parameters. A
second reconstruction must preserve the scoped representation and rendering.
The nominal case also compares against the original allocation and reconstructs
with fresh-symbol generation disabled. Solution-space tests exercise the CLI
`source` command, correlations, declaration restrictions and normalization of
hidden existential equations. Finite probes are regression evidence, not a proof
of arbitrary extensional equality.

First-order and capture coverage passes, including hidden variables shared across
alternatives and later calls. Bounded parameterized application and output mapping
also have round-trip coverage, including refused direct and growing self-application.
This is not unrestricted higher-order execution.

See [reusable stopped computations](residual-source.md): a refusal must expose
ordinary reconstructible source with saved operands, scope, constraints and
resolved effects. Single residuals and per-alternative output are implemented;
a single expression combining mixed completed/stopped alternatives remains open.

The completed bounded higher-order regression matrix also transports kind domains
and operation builders inside compound values, uses those values as keys after
converse/composition, and reconstructs a registry keyed by compose/map/concordance
builders. Explicit enclosing computations preserve refusal on read, including
when their saved operands are now closed. All admitted forms retain the same
meaning-preservation and canonical-second-round-trip requirements.

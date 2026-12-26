# Inferring relations from constraints

Next supports finite relation-template inference with shared logical holes.
This is not unrestricted program synthesis.

## Encoding experiment

[Next example](../examples/next/relation-synthesis.exfol) supplies four input
associations with free outputs, constrains encoding to commute with the cyclic
successor relation, and supplies one observed pair A=>C. The result explicitly
depends on all four commutation constraints and the clue. Without the clue,
the four cyclic rotations are admissible; no complete candidate relations are
enumerated by the programmer.

Observed on 2026-12-26 using the uploaded WASI binary, SHA256
`4579b0e007ec8e8c4d04e0697b687278832e49083a92687d54f3ba6323d22364`,
Node 22.16.0, default next-probe allowance (source commit unknown):
- Direct port querying encode alone: constrained, A=>C, remaining outputs free
  under retained constraints; stepA separately establishes A=>C and B=>D.
- Explicit joint result: success, A=>C, B=>D, C=>A, D=>B with joint constraints.
- Matching result against the expected complete table succeeds; result "B"
  returns D with constraints.
- Removing the clue declaration and guard returns exactly four rotations.
- A separate collect query over the direct port stopped with unsupported_matching.

These are observed probes, not integrated annotation checks or proof of current
master conformance. The explicit dependency version is the preferred port.
General unknown-relation synthesis and arbitrary higher-order inference remain
research questions; do not infer their absence from this finite experiment.

## Accepted direction: constrained symbolic remainders

When inference determines only part of a relation, retain the remainder as
unresolved symbolic associations with constraints. Do not require the mandatory
solver to enumerate a finite set of complete candidate relations or choose a
minimal completion. This is the agreed approach to the remainder problem, not
implemented general relation synthesis.

For example, solving the composition equation `P.then(f, g) = h` (a mathematical equality obligation, not Next declaration syntax; `P` denotes an explicitly imported `Standard.Prelude`) with
`f = {1 => 2}` and `h = {1 => 3}` requires `2 => 3` in `g` and forbids other
outputs at input `2`. The proposed solution description is schematically (using Next guard notation,
with `eq = ?x => x => {};`):

```text
{ 2 => 3; (?a => ?b): not (eq a 2) }
```

Here the last association describes an unresolved remainder of the solution
space. It does not assert that every permitted pair is present in a completed
relation. Its inability to determine which permitted pairs belong to the final
subset is precisely why it remains unresolved. Different admissible subsets
include the empty remainder and remainders containing multiple associations.
This is explanatory notation; evaluating this text as an ordinary rule today
does not implement those solution-space semantics.

Association-local anonymous parameters are fresh per lookup. They must not be
mistaken for two captured existential variables that choose exactly one pair
for the lifetime of the relation. Consequently, requests for both `4 => 7` and
`5 => 8` do not conflict merely because they use the same symbolic remainder
association. Nevertheless, freshness alone is not an implementation of unknown
subset semantics: an ordinary completed rule admitting every allowed pair is
not the intended unresolved solution space.

The reasoning is that the known fragment records established associations while
the constrained remainder retains every completion not excluded by the evidence.
For the composition example, associations outside input `2` cannot affect the
composition because `f` never produces those inputs. They therefore cannot be
chosen or excluded on the basis of this equation alone. Further observations
may narrow the remainder without requiring the solver to resolve it completely.

Implementation obligations:

- Keep possible membership distinct from proved membership and proved absence.
  A permitted pair is not automatically present. Failure to establish membership
  is not proof of absence; `unless` must retain unresolved work in that case.
- Retain joint restrictions across lookups, aliases and transformations. Fresh
  match parameters must not discard facts about the same unknown relation.
- Preserve zero, one and many additional associations, correlations, negative
  requirements and nominal identities. Do not replace the space by one witness.
- Membership observations alone do not justify the exclusion above: requiring
  `g(2)` to include `3` still permits other outputs at `2`. The exclusion follows
  from the complete composition equation, not an existential `eq` call.
- Inspect and reconstruct the unresolved constrained space without changing its
  meaning, and preserve its canonical representation on a second round trip.
- Use finite symbolic descriptions and terminating refinement passes. Return
  unresolved data when further proof is unavailable. The precise subset and
  membership representation and its soundness/termination argument remain work
  for the synthesis implementation; this design record is not that proof.

This direction builds on the existing separation of successful constrained
solution spaces, pending lookups and concrete values. It does not change bare
assertion equality into extensional equality or claim that the current solver
can invert composition.

## Future higher-order use case: deriving a conversion

Explore recovering a curry-like operation from the definition of `uncurry`
through general higher-order solving, rather than recognizing those library
names or hardcoding a pair of conversions. This remains deferred to relational
synthesis work; it does not expand the current implementation milestone.

The general converse of a conversion describes its preimages. For `uncurry`,
that means all curried relation values which flatten to the requested relation.
Empty inner relations and different groupings of relation-valued alternatives
can erase information when flattened. The solver must retain the resulting
family of preimages rather than invent a unique inverse.

A selector could restrict that family to a specified canonical representation.
Alternatively, a proposed adjoint can be constrained by an explicit adjunction
law after the relevant order or category has been chosen. Neither a preferred
representative nor that additional structure follows from `uncurry` alone.
Bare representation equality remains distinct from any semantic equality used
by such a law. Finite-domain demonstrations can exhaustively check their declared
domain; unresolved general obligations must remain unresolved.

The nearer-term demo supplies the candidate operations and checks a finite
adjunction under cloud inclusion. Later synthesis could reuse those laws as
constraints on unknown candidate operations. This is intended to demonstrate
general code-as-relation inference without a host implementation of the desired
conversion.

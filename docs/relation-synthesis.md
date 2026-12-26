# Inferring relations from constraints

The original prototype solver supports filling shared logical holes inside a constructed
relation. This is template-based inference, not unrestricted function synthesis.
[The encoding example](../examples/relation-synthesis.exfol) demonstrates the
supported capability without enumerating complete candidate relations.

The relation-key example does something narrower: looking up a free key in a
registry unifies that key with an already supplied relation value. It selects
existing data rather than inventing an implementation from observed behavior.

## Original prototype encoding example

The programmer supplies four input associations and leaves all four outputs free:

```text
a = free
b = free
c = free
d = free
encode = {"A" => a; "B" => b; "C" => c; "D" => d}
```

A known `next` relation defines the cycle A, B, C, D, A. Four required uses of
structural equality impose `encode(next(letter)) = next(encode(letter))`, once
for each letter. Using `next` constrains the output holes to its finite domain;
no separate declaration of their allowed values is needed. These constraints
leave four rotations. One observation, `encode("A") = "C"`, selects this relation:

```text
{"A" => "C"; "B" => "D"; "C" => "A"; "D" => "B"}
```

Only that one observed pair is supplied. The remaining outputs follow from the
successor constraints. The programmer does not list the four candidate functions.
The constraints retain their joint alternatives until the clue refines them;
the evaluator does not choose an arbitrary satisfying witness. Contradictory
clues make a required definition fail. Bare assertions verify the inferred result
and do not add solving constraints. The constructed result can be inspected,
called, reversed and reconstructed as ordinary relation data.

This is a complete behavioral check over the supplied finite input domain. It
makes no claim about an infinite domain or inputs outside the four associations.
Finite tables and rule matching supply finite alternative products; existing
occurs checks and structural constraint simplification terminate. There is no
new solver algorithm, recursive search or external prover in this demo.

## Original prototype limits

- Relation shape is supplied: the solver fills known association slots. It does
  not decide how many associations to introduce or infer a recursive algorithm.
- A completely unknown target, `f = free`, does not yet gain a required association
  merely from `f(input)`. That call remains stopped work with reusable source.
- Relations containing unresolved captures remain opaque atoms to the first-order
  equality solver in some contexts. This example refines their shared output
  variables through ordinary lookups instead of decomposing arbitrary relation values.
- Arbitrary higher-order rule-body calls and parameterized composition builders
  remain separate acceptance requirements. This demo uses supported module-level calls.
- In a multivalued relation, observing an output only requires membership; it does
  not by itself establish that it is the only output or that the domain is exact.
  General synthesis would need to preserve those distinctions, including negative
  requirements and any explicitly requested function policy.

The tests cover all four unconstrained rotations, the uniquely inferred relation,
contradictory clues, and reusable-source round trips. The playground example uses
the shared Haskell evaluator and the same source file.

## Accepted direction: constrained symbolic remainders

When inference determines only part of a relation, retain the remainder as
unresolved symbolic associations with constraints. Do not require the mandatory
solver to enumerate a finite set of complete candidate relations or choose a
minimal completion. This is the agreed approach to the remainder problem, not
implemented general relation synthesis.

For example, solving the composition equation `P.then(f, g) = h` (a mathematical equality obligation, not Next declaration syntax; `P` denotes an explicitly imported `Standard.Prelude`) with
`f = {1 => 2}` and `h = {1 => 3}` requires `2 => 3` in `g` and forbids other
outputs at input `2`. The proposed solution description is schematically:

```text
{ 2 => 3; ?a => ?b where ?a != 2 }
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

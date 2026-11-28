# Inferring relations from constraints

The solver currently supports filling shared logical holes inside a constructed
relation. This is template-based inference, not unrestricted function synthesis.
[The encoding example](../examples/relation-synthesis.exfol) demonstrates the
supported capability without enumerating complete candidate relations.

The relation-key example does something narrower: looking up a free key in a
registry unifies that key with an already supplied relation value. It selects
existing data rather than inventing an implementation from observed behavior.

## Encoding example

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

## Current limits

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

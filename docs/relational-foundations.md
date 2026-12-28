# Relational foundations and a specialized intermediate language (historical research)

This discussion records earlier models, not current implementation instructions. The [selected application contract](spec/application-and-construction.md) supersedes conflicting value and application assumptions. Cloud foundations remain open; preserve useful research without treating earlier set or tuple models as settled.

This records the design discussion, not an implemented change to value semantics.
The prototype still has distinct Boolean, integer, text, tuple, tag and relation
values. No implicit constant-function lifting or ground-value piping is proposed.

## Semantic interface and runtime representation

A programmer-visible relation need not be stored as an expanded table. Packed
words, arrays, Unicode storage and specialized arithmetic are legitimate runtime
representations only when all observable operations respect the public relational
definition. Lookup, converse, composition, literal equality, constraints and
inspection must agree with that definition. Reflection cannot simply expand
billions of associations: compact representations need ordinary reusable source.

The intended investigation is a smaller foundation of relations and fresh nominal
symbols, with binding and symbolic expression construction. The present multi-kind
implementation is a candidate intermediate language and execution platform, not
something to discard. Specialized values could lower recognized relational
encodings. This requires an explicit correspondence, not merely renaming existing
primitive semantics. Differential tests should compare specializations against
relational reference definitions, including manually constructed equivalent values.

## Decisions and candidates

- Put `yes` and `no` in a prelude as identity and empty relation definitions.
  Boolean values should also be prelude definitions; Church selectors are the
  leading candidate: `{ [?a, ?b] => ?a }` and `{ [?a, ?b] => ?b }`.
  Selection and success/failure remain distinct. Selecting between relation
  values and then applying the result bridges them without running both bodies.
  Construction-time effects are not thereby deferred.
- Use finite bit arrays for bounded numeric representations, and relations
  describing bit-level operations. Word32 arithmetic can have compact bounded
  circuit definitions instead of tables over every pair of words. Concrete
  execution is bounded; inverse solving may stop with retained constraints.
  Bit values need not use the general Boolean encoding. Bit ordering, sequence
  structure, width, constructor identities and numeric literal sugar remain open.
- Characters denote Unicode scalar values, excluding surrogate code points.
  UTF bytes are an encoding, not characters. Grapheme clusters are a separate
  sequence-level concept. Strings, normalization and indexing remain to be
  designed after character and sequence representations.
- Fresh symbols retain nominal inequality. A restricted identity interface
  `{ t => t }` is a candidate for a symbol, with `new` as a special constructor.
  Its self-reference, enumeration, equality and identity-preserving reconstruction
  require a precise specification; this is not yet an accepted complete encoding.
- Tuple-as-index-map is a candidate, not a settled representation. Numeric index
  bootstrapping, empty structure collapse, family tags and metadata participating
  in composition must be resolved. Inductive encodings can avoid numeric indices.
- Fixed point can be specified by integer representation, scale, rounding and
  overflow policy. Floating point can use a selected IEEE format over bits, with
  explicit rounding and exception results. Literal bit equality must remain
  separate from numeric comparison, particularly for signed zero and NaNs.
  These are later library/specification candidates, not implemented arithmetic.
- Retain symbolic algebra. One expression language can have several arithmetic
  interpretations. Rewrites need the laws of the selected interpretation: integer
  reassociation does not automatically justify floating-point reassociation.
  Polynomial normalization is a candidate fragment, not a committed universal
  strategy. Bare equality and the comparison stability contract remain unchanged.

## Interpreters versus evaluators

An **interpreter** is relation data describing interpretation or reduction. It
can be defined, inspected and transformed in Exfol. An **evaluator** is the
execution mechanism deciding which reductions to attempt, repeat and stop.
Repeated application of a terminating relation need not terminate.

The core evaluator aggressively precomputes and checks wherever its supported
reasoning establishes terminating execution. It is not intended to be the most
restrictive evaluator. Both execution and the reasoning that authorizes execution
must terminate. Structural descent, bounded algorithms and checked decreasing
measures are useful techniques; inability to establish termination leaves reusable
symbolic work and is not proof of divergence. Practical resource bounds can also
stop work. Eager/lazy scheduling still affects cost and partial results.

A more permissive evaluator may be attached at an entry point and permit execution
without a termination guarantee. Explicit fueled evaluators can impose tighter
budgets. Interpreter relations can be written in Exfol; executing an evaluator
policy needs meta-level machinery or a selected execution facility with its own
termination obligations. Results from untrusted execution do not automatically
certify core static checks. See [effects and self-hosting](effects-and-self-hosting.md).

## Representation obligations before migration

1. Give a finite, reusable expression for compact compositions/circuits and their
   constraints. Specify observation and enumeration without mandatory expansion.
2. Resolve bootstrap structure: bits, finite sequences, symbols and binders,
   without silently relying on unexplained primitive numeric indices or tuples.
3. Specify canonical literal equality and source round trips for that structure.
   Optimization must not distinguish specialized and general representations of
   the same public value. This does not require complete behavioral equality.
4. Demonstrate Word32 and scalar validation, plus a small exhaustive reference
   width, and backward constraint propagation without unsound witness selection.
5. Only then migrate primitive categories individually. Preserve the working
   implementation, public behavior where specified, and clearly version intentional
   semantic changes. Prelude availability and nominal identity must be specified
   before primitive literals become library references.

See [the revised roadmap](roadmap.md), [normalization compatibility](normalization-contract.md)
and [inspection round trips](inspection-round-trip.md).

## Paper note: a variable-free Boolean foundation

Even without symbols or free variables, let F be `{}` and T be `{ {} => {} }`.
These are distinct closed values constructed using only empty relations and
association formation. T is identity restricted to the singleton domain whose
only value is F. Testing T on F succeeds and returns F; testing F on F fails.
The returned empty relation is a successful value, not failed lookup.

On the two-element family {F,T}, both `then` and `else` stay within the family:
composition implements conjunction and overlay implements disjunction. The
relative complement inside T implements negation (global `unless` instead has
its ordinary broader domain). This gives a minimal Boolean algebra without
parameterized identity, nominal tags or Church selectors. It does not change the
prelude direction: `yes` remains unrestricted identity and `no` empty, while
explicit Boolean values may use selectors.

There is a set-theoretic connection, but not an identification with ZF or its
usual Boolean coding. Under a graph interpretation, F is the empty set and T is
{(empty,empty)}, rather than the von Neumann ordinal 1 = {empty}. Finite nesting
of associations suggests a hereditarily finite relational universe; relating it
formally to hereditarily finite sets is a possible paper investigation, not an
established equivalence or a model of all ZF axioms. See the standard
[set-theoretic ordered-pair construction](https://plato.stanford.edu/entries/set-theory/basic-set-theory.html).

## Version boundary and prototype exit criteria

Primitive atoms remain distinct from relations in both the prototype and the
accepted next-version direction. The earlier ambition to make every value a
relation is superseded: a selector wrapper still requires an atomic identity and
does not eliminate the distinction. This document's relational representations
are experiments and comparisons, not a requirement to remove primitive kinds.
Interpreter relations describe computation; evaluator execution policies remain
a separate meta-level concern.

Before retiring the prototype, demonstrate:

- Inductive list/tree operations and reconstructible results when reduction stops.
- Separately compiled module artifacts preserving joint contexts, captures,
  nominal identities and obligations; independent imports can be refined
  independently without replaying declaration effects.
- Basic concrete arithmetic, small fixed-width bit operations checked against an
  exhaustive reference, and useful conservative backward arithmetic solving.
- Unicode scalar validation and basic finite string processing, including
  concatenation and a traversal. Independently specified host implementations are
  acceptable; full Unicode normalization and floating point are not prerequisites.
- Source round trips across these features and one combined imported program
  exercising text, arithmetic and inferred constraints.

Architectural extraction can support this work now; wholesale primitive removal
waits for these demonstrations. Preserve the prototype as a differential reference
and migrate incrementally in the next version, rather than rewriting in place.

## Variables, constraints and sealed solution contexts

Scoped variables remain a distinct core concept: a variable stands for the
relation it is refined into, not a descriptor record describing that variable.
Ordinary `converse(x)` therefore concerns x's possible relational value, not
metadata fields. Internal variable representation is free to differ across
pipeline stages. Public reflective descriptions may be ordinary relations but
must not silently substitute for the described value.

Constraints are a distinct logical concept as well. Constraint expressions can
be encoded as ordinary relation data using library-owned constructor tags;
imposing a formula restricts assignments in an explicit scope. Merely constructing
a formula does not impose it. Equality, disequality, membership, conjunction and
disjunction are the initial vocabulary; complement requires an explicit universe.
Scoped references and literal operands must be distinguishable. Unsupported
reasoning remains unresolved, never assumed true or false.

Filtering associations can impose restrictions without dedicated constraint
syntax. Keep `where` as a direct declarative interface to the same joint context.
Where both formulations express the same restriction, test equivalent solution
spaces; diagnostics may differ. Arbitrary syntactic formulas need not have an
implemented filtering translation in the current prototype.

A constraint context has a relational semantics: restricted identity on its
satisfying joint assignments. Finite allowed sets, finite excluded sets relative
to a universe, and symbolic restrictions are alternative internal descriptions.
An unrestricted context is universe identity; an inconsistent context has empty
solution relation. Individual domains are derived projections and must not lose
cross-variable correlations. Neither a symbolic description nor an unsuccessful
contradiction search proves nonemptiness.

Within a fixed scope/assignment vocabulary, refinement monotonically narrows the
solution space. Exact finite candidate spaces can subsequently be filtered;
undecided row conditions must remain attached. Cofinite domains accumulate
exclusions. Complement and union construct new spaces, not widening refinements.
There is no planned operation for retracting restrictions from an active context.

Module boundaries close refinement scopes and serialize complete joint contexts,
including hidden binders, captures and remaining obligations. Each ordinary import
instantiates independent logical variables while retaining ordinary nominal symbol
identities. Descriptions are immutable and freely copyable; interpreting a sealed
description instantiates its binders, rather than reconnecting to a live session.
This requires scope/freshening rules, not substructural ownership, and introduces
no exception to reusable inspection.

Public constructor tags confer no authority or evidence. Hand-built descriptions
must be checked for structure, scope and supported meaning at interpretation;
malformed input is an error and unproved claims remain unproved. Contradiction
explanations, proof status and provenance stay outside semantic solution relations.
An absurd variable contributes no assignments, not a special inhabitable value.

Converse of a solution restricted identity is itself. Converse of an assignment
projection maps a proposed value back to compatible assignments, and composition
with another projection expresses their compatibility. These are explicit domain
operations, distinct from converse of the unknown relation value itself.

The resulting proposed foundation comprises relation values, scoped variables,
constraint formulas, primitive freshness/binding mechanisms, and separate evaluator
policies. This supersedes the tentative proposal to make active variables into
ordinary descriptor relations; it does not change the prototype's value kinds.

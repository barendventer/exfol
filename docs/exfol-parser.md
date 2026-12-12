# Exfol-written parser milestone

The parser in [expression.exfol](../examples/next/parser/expression.exfol) is an
Exfol program. Its character classes, whitespace/comments, literal recognition,
Unicode escape validation, grammar productions, precedence, alternatives and
tree construction are all Exfol relations. It parses expressions and declaration
files. Parsing its own source remains a required regression; the expanded grammar
currently exceeds the existing reduction budget in the latest validated snapshot.
The latest bounded native run has 133 cases with one failure: self-parsing reaches
the reduction cap; the other 132 cases pass. See the
[measured resource capability request](agents/work/self-parser-budget.md).
There is no host parser operation on its input.

The Haskell bootstrap parser loads this Exfol program. The loaded program then
receives text through stdin and parses it with ordinary relations and an explicit
recursive-request interpreter. This is a bootstrapping milestone, not a claim
that the compiler, evaluator or complete development system is self-hosted.

## Run it

The first input line selects an entry point; remaining input is the source.

~~~sh
printf 'expression\n?x => {x; [5, {}]}' |
  ./scripts/dev next-run examples/next/parser/expression.exfol
printf 'program\nidentity = ?x => x;' |
  ./scripts/dev next-run examples/next/parser/expression.exfol
./scripts/dev next-test
~~~

The output is ordinary Exfol relation data representing a syntax tree. Arrays
use indexed associations. Lists use {} for Nil and (head, tail) for Cons, so a
tree has a reusable relation-valued representation. Reconstructing the returned
closed data preserves its representation.

## Runtime substrate and ownership

The program uses these general facilities:

- [Array desugaring](next-desugaring.md) into ordinary indexed associations,
  with general unordered relation/association matching.
- Ordinary relation lookup, lexical captures, and repeated-name matching.
- Positive definedness guards and complement over complete pure observations.
- Symbolic recursive requests interpreted under one shared finite budget.
- Marshalling between the temporary host string representation and inspectable
  character-list relations.
- Generic closed-data source rendering and external stream I/O.

The pure implementation is in Exfol.Next.Evaluation, separated from the I/O
driver. The host's Text.characters and Text.fromCharacters merely expose and
reassemble the current host string representation. Neither contains character
classes, escape handling, token recognition or grammar rules. Data.source renders
closed values and supported captured rules; it refuses legacy symbolic operations
and nominal values lacking the required extraction scope. The complete plan retains its original source.

## Symbolic recursion and induction

These names denote bootstrap expression protocols, not new syntax keywords:

| Description | Meaning |
| --- | --- |
| Rec.return(value) | A completed answer |
| Rec.call(entry)(argument) | A symbolic request to a relation in the supplied machine |
| Rec.bind(request)(continuation) | Feed every answer into a continuation |
| Rec.or(cloud) | Explore the request alternatives |
| Rec.run(machine)(entry)(argument) | Interpret requests within the shared default budget |
| Rec.runWith(fuel)(machine)(entry)(argument) | Request a smaller explicit budget |

Machine entries are ordinary string-keyed associations returning relations.
Definitions themselves are nonrecursive. Calls remain descriptions until an
explicit interpreter runs them. A list-copy fixture demonstrates ordinary
structural induction independently of the grammar; another demonstrates
nondeterministic answers and duplicate elimination.

Expression evaluation, lookup, matching and recursive-request transitions consume
the shared finite budget. Individual host operations traverse finite values; the
budget is not a wall-clock or memory bound. An explicitly requested budget is capped by the remaining
outer allowance; nested calls cannot reset it. The current default is 20 million
steps per pure evaluation stage, up from the former small I/O-only limit. A
nonproductive loop is tested under 25 steps. Exhaustion is refusal, not failed
matching or permission to take a fallback.

This establishes terminating mandatory evaluation by fuel, not by proving every
grammar call structurally decreasing. A richer structural scheme checker and
resumable scoped residuals remain future work. The strict console boundary
currently reports refusal rather than printing a fabricated answer.

## Trees and supported syntax

Node tags are strings. Examples include name, qualify, parameter, number, string,
apply, associate, guard, cloud, array, complete, module, import, annotation,
binding, namespace, spread, quote, embed, splice and collect. A collection node is
`("collect", head, conditions)`, with conditions represented as a cons list.
Children and declaration lists
are ordinary cons relations. Number/string payloads retain literal spelling for
later elaboration; Unicode escape hexadecimal letters are canonicalized lowercase.
The parser validates escape syntax/scalar ranges but does not hide literal
interpretation inside a host conversion routine.

The implemented grammar covers the family expression/declaration forms, including
right-associated arrows, left-associated application and constraint chains, precipitation adjacency,
tuple/complete-product distinctions, comments, qualified names, reserved words,
modules, generative imports, annotations, quotation and escapes. Scoped collection
uses `collect HEAD from { CONDITION; ... }`, including empty bodies and arbitrary
expression heads. Every condition requires a semicolon. Only `collect` and `from`
are added to the reserved words; `for` and `where` remain ordinary names. A `from`
keyword also delimits an unparenthesized `let` head without matching name prefixes
such as `fromage`. Scope checking and evaluation remain separate from parsing.
Whitespace
recognition currently uses the explicit ASCII table in the program. Additional
Unicode whitespace is a library/grammar decision, not a hidden host predicate.
Reserved-word recognition first selects a spelling table using the input's initial
character, then checks the complete word. This ordinary relation dispatch avoids
trying every reserved spelling for every identifier while preserving keyword
boundaries and identifiers beginning with other characters.
Fixed punctuation prefixes similarly select atom parsers before constructing
recursive requests. Ordinary relation alternatives still handle names, numbers
and keyword atoms; the dispatch changes request construction, not precedence or
the set of successful trees.
Whitespace and comment transitions also dispatch directly on character patterns,
so each consumed character creates only its applicable recursive request rather
than a choice containing failed transitions.
Word and digit tails use complementary guarded rows for continuing or ending the
token; their mutually exclusive transitions do not require a recursive choice.
Application returns only at expression delimiters or lower-precedence operators,
rather than returning every incomplete application prefix. Association and guard
tails similarly continue when their own operator is present. These grammatical
boundaries preserve precedence while reducing incomplete intermediate trees.

Tests check expected trees, malformed syntax, Unicode scalar boundaries, the
existing next-iteration examples, and parsing the grammar program's own source.
The host parser in tests reads only the output data representation to compare
expected values; it never substitutes for the runtime parser.

## Limits discovered and next priorities

The first small reduction allowance could not parse the grammar's own source.
The larger shared allowance supported self-parsing before collection syntax was
added; the expanded grammar has reached that allowance in validation. The
nondeterministic combinators still construct many intermediate answers. This is
a resource gap, not proof that the source has no parse. The latest run is recorded
in `/tmp/exfol-comprehensions-self-parser-boundaries.log` (90.6784 seconds).
The next step is a phase/reduction profile separating grammar loading, parser
execution and output reconstruction. Profiling and memoization should follow
measured examples; do not add grammar-specific host shortcuts.

This is forward parsing, not parser synthesis by conversing a serializer.
Finite structural inverse lookup now supports the prelude converse, but general
reverse calls with unknown parameters, output-only variables, joint refinement
and general higher-order relation equality still need the new scoped solver.
Fixed-row cloud patterns now use exact unordered set matching, including
multivalued indexed relations when the pattern describes those associations.
There is no tuple-specific arity or single-valued-field restriction.

Literal elaboration, source locations and farthest-failure diagnostics are not
implemented by this parser. Invalid input yields no parse; the console driver
reports that it received no result. The syntax trees are not yet consumed by an
Exfol-written resolver/compiler. Those are next steps toward self-hosting.

I/O and new application adapters are no longer the priority. In particular, the
Haskell XML editor is a legacy runtime harness, not an Exfol application example.
Do not extend host application logic to bypass missing language facilities.

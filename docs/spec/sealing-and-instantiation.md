# Sealing and module instantiation

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

## Contract and notation

This formalizes the agreed sealed-context model for the language family. Notation
such as `seal`, `instantiate` and tuples below is mathematical specification
notation, not a choice of source syntax. A namespace interface is an ordinary
relation; a sealed definition carries the additional compilation information
needed to reconstruct an independent instance. The prototype implementation is
separately described in [module boundaries](../module-boundaries.md).

Write a sealed definition as:

```text
S = (E, C, O, D)
```

`E` is the complete exported interface. `C` is its retained joint logical context,
including hidden bindings, captures, constraints, correlated alternatives and
unresolved obligations. `O` identifies the nominal identities owned by this
module's declarations. `D` records the dependency identities/interfaces and their
ownership information needed for checking and reuse. This decomposition describes
semantic responsibilities, not required storage fields or an artifact format.

## Sealing

All bindings of a namespace are exported. An explicit interface selector specifies
the supported interface at the boundary; sealing may be performed by the import
operator using that selector. The interface operation may impose requirements
and, where requested, restrict exposed keys. A predicate alone does not perform
projection. Selector applications and ordinary/generative import spellings are specified in
[declaration syntax](declaration-syntax.md).

`seal(N)` closes a namespace's public interface and the context required to give
that interface meaning. The sealing boundary must be explicit, including when established by an import
operator; ordinary namespace construction or qualification does not establish one.
Every import uses a sealed context. There is no unsealed import mode that allows
an importer to add constraints to dependency compilation: that would remove the
boundary needed for separate checking and require cross-module analysis.

1. Resolve lexical names to their established bindings. Retain dependencies on
   enclosing values explicitly; no name may later resolve against an importer's
   lexical environment.
2. Finish the module's required checking according to its language profile.
   Reject proved inconsistent required definitions and obligations whose contract
   requires proof not available at this boundary. Legitimate symbolic constraints
   and stopped expressions remain represented, rather than being accepted as
   proved or silently removed.
3. Retain the exported roots and their complete dependency context. Follow
   constraints and captures transitively, including variables appearing only in
   constraints. Retain joint alternatives rather than separately projecting each
   export and taking their Cartesian product.
4. Record established nominal identities, their ownership and consumed dependency
   interfaces. Close the result against further mutation from the defining scope.

Sealing does not pick a satisfying assignment, resolve every variable, flatten an
unbounded relation or execute represented runtime effects. The exported interface
may be empty or contain empty-choice values. It must retain the distinction
between successful symbolic solution spaces and pending work.

A sealed definition is immutable. Subsequent uses in either the original scope
or an importer cannot retroactively refine it. Aliases of an unsealed namespace
retain sharing before the boundary; an explicit sealed instance is a separate
context. Whether the defining source receives an automatic instance is a later
surface-language decision.

## Logical instantiation

Let `V(S)` be all free logical variable identities retained in `E` and `C`,
including hidden captured variables. These are distinct from formal parameters
bound inside associations.

For each instantiation `i`, choose a fresh injective renaming:

```text
rho_i : V(S) -> fresh logical variable identities
```

The image is disjoint from the importer's existing variables and from independent
instances. Apply the same renaming simultaneously throughout `E` and `C`, respecting
nested binders. Freshen a free variable once, not once per occurrence or export.
Association-local binders remain correctly scoped and are not confused with
captured variables. All alternative branches retain their correlations.

An ordinary instance has initial state:

```text
I_i = (rho_i(E), rho_i(C))
```

Nominal symbols are unchanged. Thus ordinary instances are logically independent
while sharing the same constructor identities.

Required uses refine only `I_i`. If its context describes assignments `Sol(C_i)`,
a further requirement `P` restricts them to:

```text
Sol(C_i and P) = Sol(C_i) intersect Sol(P)
```

This is a semantic equation, not a requirement to enumerate assignments. A solver
may retain the conjunction symbolically. Refinement specializes every dependent
export and captured relation, not merely the export named in the requirement.
No refinement propagates into `S`, another instance or the compiled dependency.
Inspection refines an immutable copy, not the source program's required context.

## Lightweight modules as explicit logical copies

Use ordinary module instantiation as the initial programmer-facing mechanism for
copying a sealed logical context. Reusing a binding preserves its variables and
correlations; importing a module again creates an independent instance of its
retained definition context, subject to explicit caller relationships below.
The new instance retains the sealed restrictions: freshening does not reset a
constrained variable to an unrestricted one. Existing nominal symbols remain
shared under ordinary import.

Eta expansion introduces a new parameter scope but does not copy captured logical
variables or their constraints. A callable factory can instead create variables
inside each invocation. Neither construction changes the ordinary import laws.

No separate general expression-freshening operator is required at this stage.
Revisit it only if examples demonstrate that small local or parameterized modules
are impractical or insufficient. An implementation may share immutable structure
between logical instances whenever separate refinement behavior is preserved;
logical independence does not require a deep physical copy. These are design
requirements, not a claim that every module/context acceptance case is implemented.

## Explicit parameters and caller identity

A parameterized import distinguishes the definition's retained variables from
arguments supplied by its caller. First freshen the sealed definition's logical
context, then bind its fresh formal slots to the supplied argument values in the
importer's context. Equivalently, specialization may be implemented in another
order only if it preserves this identity and joint-constraint behavior.

The renaming of retained definition variables must not freshen a caller variable
inside a supplied argument into an independent copy. If a caller supplies logical
`q` as the element parameter, the instance's element parameter remains related
to that same `q`. References within the instance retain that relationship.
Two instances supplied the same caller variable intentionally share it; independent
imports do not override an explicit relationship supplied by the caller.

This qualifies the independence law: automatic context freshening introduces no
hidden sharing between instances, but explicit arguments and subsequent requirements
may relate them. Formal slots and argument binding are specification machinery,
not a requirement for an additional source-level parameter syntax.

## Generative instantiation

A generative instance also chooses a fresh injective nominal replacement:

```text
sigma_i : O -> fresh nominal identities
```

Its image is disjoint from all existing nominal identities. Extend `sigma_i` by
identity on symbols not in `O`. Using capture-respecting simultaneous substitution:

```text
I_i = ((rho_i, sigma_i)(E), (rho_i, sigma_i)(C))
```

One owned identity receives one replacement throughout the instance, including
relation keys, outputs, nested captures, guards and hidden context. Distinct
owned identities stay distinct. Variables and nominal symbols are separate
categories; the two substitutions must not confuse them.

Dependency-owned symbols are fixed by `sigma_i`, including symbols allocated by
a generative import already captured in the sealed module. Reachability is not
ownership. Generatively instantiating a wrapper does not recursively instantiate
its dependencies again. Full dependency-tree generativity is not selected here.
Fresh identities introduced by a dependency do not become declarations owned by
its importer merely because they appear in its exports.

Without sufficient ownership information a generative instantiation must report
that it cannot establish the operation; it must not guess by replacing every
reachable symbol. The initial contract requires ownership information to be
established before admitting generative instantiation.

## Aliases, exports and repeated use

Referencing or aliasing an existing instance does not apply either renaming.
Both references retain the same logical context and nominal values. Qualification
and ordinary member lookup do not create instances. Rechecking, inspection and
loading a cached instance do not allocate replacements again.

Sealing a re-export records a closed description of its joint dependencies. Each
later import freshens that whole description. If a consumer imports two separately
sealed wrappers around one dependency, their logical contexts are independent;
the dependency's nominal symbols remain shared unless explicitly regenerated at
an owning instantiation boundary. Exports retained together must retain any
intentional sharing within their wrapper.

## Relating imported contexts and re-exporting

To coordinate dependencies, a wrapper imports each sealed module and constrains
the resulting instances within its own boundary. For example, let A export `x`
and a relation capturing `x`, and B export `y` and a relation capturing `y`.
Their imported variables are initially independent. The wrapper can require
`A.x = B.y` and expose both namespaces or selected members.

This requirement constrains the fresh imported variables, not A's and B's sealed
definitions. Calls through the captured relations reflect the joint restriction.
When the wrapper is sealed, that shared requirement becomes part of its retained
context. A later import of the wrapper freshens the entire context together:
its A.x and B.y remain related. A second independent wrapper import can refine
the related pair differently. Neither path requires recompiling A or B using
information from the wrapper or its consumers.

This provides cross-component relational configuration with a closed boundary
at every import. Freshening is isolation from earlier scopes, not a prohibition
on subsequent refinement or on explicit relationships established in the new scope.

## Examples and observable requirements

Suppose a sealed namespace exports logical `x`, product `(x, x)`, a relation
`read` that returns `x`, and owned constructor symbol `tag`. It also exposes a
constructor symbol `protocol` obtained from a dependency.

| Observation | Required behavior |
| --- | --- |
| Ordinary instances A and B | Independent variables; A.tag equals B.tag |
| Refine A.x to 5 and B.x to 6 | A's product is (5, 5); B's is (6, 6); their read relations agree with their own x |
| Alias A as Alias | Refining Alias.x refines A.x |
| Generative instances G and H | Independent variables; G.tag differs from H.tag and from the original tag |
| Inspect constructor and recognizer within G | Both use the same replacement tag |
| Compare G.protocol and H.protocol | Dependency identity is preserved |
| Seal a wrapper that imported G | G's tag remains dependency-owned in the wrapper |
| Load the same established instance again | No new allocation or changed identities |

If exports instead have joint alternatives `(x, y) = (1, 2)` or `(3, 4)`, import
must preserve those two alternatives. It must not admit `(1, 4)` or `(3, 2)` by
freshening or reconstructing exports independently.

## Compilation, termination and reconstruction

A module is checked against sealed dependencies, without consulting importers.
The initial dependency graph is finite and acyclic. Closing contexts, renaming
and ownership substitution traverse finite retained representations; cycles in
host data must use explicit binding references rather than unbounded traversal.
The mandatory solver terminates and retains unsupported work symbolically.
Sealing introduces no cross-module fixed-point search.

A fresh explicit instantiation is distinct from restoring an established compiled
instance. Cache reuse must preserve established identities; rebuilding changed
source may establish new ones and invalidate consumers. Dependency versioning
and persistent identity across edited-source builds remain deferred.

Inspection reconstructs values within their extraction scope, preserving nominal
identities, logical sharing and constraints. Independent imports remain independent,
but round-tripping one instance must not accidentally turn it into a new one.
Durable serialization is a separate deferred contract.

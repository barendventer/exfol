# Next iteration: frontend and executable bootstrap

The next iteration starts beside the prototype rather than changing its syntax
in place. Choice values, explicit selection, indexed array sugar, complete
products and introduction/reference syntax differ enough that translating them
through the old evaluator would silently change meaning. The prototype remains
a reference for reusable algorithms and regression cases, not the semantics of
the new language. No final public language name has been chosen.

See [parity, transition gates and the desktop review guide](next-transition.md).

## First slice: syntax and reconstruction

`Exfol.Next.Syntax` and `Exfol.Next.Parser` implement the family expression and
declaration grammar, including namespaces, module/import forms, quotation,
interpolation and splicing. Parsing retains source multiplicity and order:
these are syntax trees, not semantic sets. Numeric and string literals denote
opaque built-in atoms, distinct from clouds and relations. Library numeric or
text interpretations do not implicitly make literals callable.
`Complete` retains original field computations until `Exfol.Next.Core.lower`
shares them safely with guards. Arrays and complete products are now eliminated
before execution and pattern matching; see [desugaring](next-desugaring.md).

The renderer emits unambiguous source with stable parse/render reconstruction.
This tests syntax reconstruction only. It does not establish scope validity,
alpha equality or the evaluator's meaning-preserving value round trip.
The parser reports located syntax errors; source spans for subsequent semantic
diagnostics remain work for the elaborator.

```sh
./scripts/dev next-parse examples/next/higher-order.exfol
./scripts/dev next-test
```

The adapted examples in `examples/next/` cover choices and absence, partial and
complete arrays, captures, nested associations, reverse applications, modules,
quotation and candidate higher-order combinators. Many remain parser fixtures rather than executable solver claims; closed module
and prelude examples now execute in the tested fragment. Existing examples remain
prototype programs so their regression coverage is retained. Further examples
will be migrated with executable expectations as their semantics are implemented.

The `next-tests` suite checks precedence, lexical boundaries, Unicode scalars,
all adapted examples, bounded constructor reconstruction and CLI exit behavior.
The pinned Nix environment has now compiled and run the frontend suite. Nix is
installed outside the default PATH; access to the daemon requires the tool
sandbox override. No global-toolchain substitution was used.

## Quantified cloud comprehensions

Next implements `collect head from { condition; ... }`, with all-satisfying-local-
assignment semantics and ordinary conjoined constraints. Only `collect` and
`from` are added keywords; no `for` clause or hidden iteration is introduced.
Finite closed images materialize as clouds. Universal/incomplete images retain
reusable quantified source rather than an empty cloud or an arbitrary witness.
See the [contract and supported fragment](proposals/cloud-comprehensions.md) and
[validation record](agents/work/cloud-comprehensions.md). Try:

```sh
./scripts/dev next-probe examples/next/comprehensions.exfol intersection
./scripts/dev next-probe examples/next/comprehensions.exfol 'collect x from { ?x; }'
```

The first yields `{1;3}`; the second remains stopped with a reusable comprehension.
`next-test` includes the dedicated comprehension suite. CodeMirror and GtkSource
highlight the new keywords; probe protocols remain unchanged. The sandbox build
contains an example, but building locally does not publish the hosted Site.

## Exfol-written parser (implemented)

The [parser milestone](exfol-parser.md) adds an Exfol grammar program and a
separate pure evaluator with indexed matching, guards, complement and explicitly
fueled recursive requests. It parses its own source. This is not a host grammar
adapter. Closed modules, finite inverse matching and scoped closure reconstruction now
pass the prelude acceptance cases. The next work includes literal elaboration,
diagnostics and joint logical contexts;
new I/O application adapters are paused.

## Remaining implementation slices

1. Resolve lexical names and association-local introductions into a scoped core;
   keep quotation stages distinct, reject accidental rebinding, and preserve
   nested captures. Add semantic diagnostic spans alongside this traversal.
2. Complete general set-valued construction, successful-argument requirements,
   joint constraints and reusable scoped residuals. Complete-array elaboration
   is implemented for the bootstrap executable fragment.
   Add value round trips immediately; do not call syntax reconstruction a proof
   of this invariant.
3. Establish nested association matching and reverse application sufficient for
   the prelude's converse and composition cases. Solving power is documented per
   implementation and can grow; soundness, terminating mandatory reasoning and
   preservation of unresolved obligations remain invariant.
4. Derive and test combinators against finite reference tables, including
   materialization as inspectable relations. Union is not left-biased overlay.
   Keep an explicit kernel operation until a replacement is demonstrated.
5. Extend closed modules to joint logical boundaries and separate compilation,
   and extend structural recursion protocols, then numeric
   and string interpretations. Discover the bootstrap kernel through these
   library definitions rather than freezing a speculative list.

Assertions observe the solution space without refining or filtering module
outputs. Diagnostics distinguish disproved from unresolved assertions; tools may
choose warning or build-failure policy. Pure parsing does not execute assertions.

## Annotation integration fixtures

The examples now carry `@check.equal`, `@check.empty` and expression annotations
under [the annotation protocol](spec/annotations.md). Parsing/rendering preserves
them; `Exfol.Next.Check` implements handler outcomes with injected observations.
Example assertions await evaluator integration. They are not treated as passed
merely because they parse, and unknown or unavailable checks are unexecuted.

## Terminal I/O driver

The [I/O prototype](terminal-io.md) adds pure request descriptions, injectable
native/simulated handlers and process-boundary tests. The next-run launcher
executes a top-level main; next-test now includes the I/O suite. This is an
explicitly bounded interpreter slice alongside the frontend, not implementation
of the general solver. The driver includes a transactional harness with native/simulated rollback
tests. Exfol application logic and the general solver remain separate work; the
legacy XML host harness is not an Exfol application.

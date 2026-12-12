# Exfol Playground

A mobile-friendly CodeMirror editor around the real Haskell parser and evaluator,
compiled to WebAssembly. No second JavaScript interpreter or hard-coded result
replays are used. Sites serves static assets; execution and draft storage stay in
the visitor's browser. The Site is owner-private by default.

The default **Next** mode uses Exfol.Next.Probe with cryptographic fresh-symbol
allocation and no external I/O handler. It has 9 examples, including actual
prelude imports, converse, nominal request construction and the Exfol-written
parser. **Original prototype** remains selectable. Saved drafts are separated by
mode, and the existing original draft is retained. The actual-Wasm suite checks
every ported demo query, query-local variables, dependency-scoped contradiction
elimination, structural continuations and importer refinement. Current validation
has **457 passing actual-engine tests**, including quantified comprehensions,
query-local variables and a 301-cut collection reconstruction matrix. The
allocation-free query checkpoint slice covers clouds/products, guards, negation,
shared variables and alternatives. Declaration/module/nominal source checkpoints
remain unfinished; see `docs/agents/work/solver-feedback.md` in the canonical
repository. The Exfol-written parser's new syntax cases pass, but native
own-source parsing currently exceeds its unchanged reduction budget; this remains
an open acceptance gap, not proved failure of the parsed program.
Visual interaction QA was unavailable in this environment. The stopped-lookup
preview displays saved computation source separately from successful values.
Pending calls, products, clouds and guards retain their surrounding computation.
Mixed outcomes show known previews and one residual for the whole computation;
the previews must not be added to that residual as independent alternatives.
Next annotations are
unexecuted and the old definition-check action is disabled in Next mode.

Features: editable examples, syntax coloring, lexical completion suggestions,
paired delimiters, undo/search, mobile insertion keys, local draft restoration,
source download, strict definition/assertion checking, and expression inspection.
Located source errors receive an editor diagnostic and a jump-to-line button.
Unconditional values, constrained values with their restrictions, proved failure,
and stopped work are separate displays.

The coloring/completion layer is editor assistance, not an alternative parser or
language server. It does not establish scope, membership, or validity. Next evaluation uses `Exfol.Next.Probe` and the shared next evaluator.
The following supported-fragment description concerns Original mode, which uses
`Exfol.Parser` and `Exfol.Evaluator`. The structural solver rejects impossible finite tuple equalities and retains
solved restrictions with inspected results. Subsequent lookups and tuple products
preserve their joint contexts. General resumption remains unimplemented, exactly
as in the native evaluator. Source bindings retain proved-satisfiable contexts;
later required uses refine earlier names and aliases. The Binding inference example
also demonstrates call-local parameters and checks for absence of outputs.
The Constrained results example demonstrates propagation
and correlated alternatives without mutating the original unknown.

## Build from the Exfol repository

```sh
./scripts/dev playground-build
./scripts/dev playground-serve
```

The first build downloads the pinned GHC wasm binary distribution and the signed
Hackage index. Nix provides GHC, Cabal, Node, and npm; the browser Cabal freeze file
and npm lock pin the remaining dependencies. The root Nix developer shell and
native toolchain remain separate. The build copies the actual evaluator sources
into `engine/` for the independently saved Sites source, then compiles/bundles and
runs the browser-engine tests. `dist/` and `engine/` are generated in the main
repository; both are saved in the separate Site repository for publication.

Frontend-only changes can be rebuilt with `npm ci --ignore-scripts && npm run build`
inside this directory, using the pinned browser toolchain. These changes still
need the existing `dist/exfol.wasm` from an engine build.

## Rebuild from the independently saved Site source

The Sites source repository includes `engine/` with the exact Haskell source,
adapter, and pinned toolchain lock used by the build. The snapshot includes the
private `Exfol.Evaluator.*` module tree; the native and browser packages compile
the same layers rather than maintaining parallel implementations. From this directory:

```sh
nix shell path:./engine --command bash -c 'cd engine/browser && wasm32-wasi-cabal update && wasm32-wasi-cabal build exe:exfol-browser && cp "$(wasm32-wasi-cabal list-bin exe:exfol-browser)" ../../dist/exfol.wasm'
nix shell path:./engine --command npm ci --ignore-scripts
nix shell path:./engine --command npm run build
nix shell path:./engine --command npm test
```

The copied engine is a publication snapshot; edit the canonical `src/` and
`browser/` files in the Exfol repository, then rebuild to update it. Its Cabal
source directories intentionally mirror the repository layout; use these commands
rather than Cabal `sdist` for the adapter package.

## Host contract and limits

Each request instantiates a fresh WASI command in a Web Worker. It retains shared
logical IDs within that run; no values or residual contexts cross between runs.
`new` uses WASI entropy supplied by `crypto.getRandomValues`. Missing cryptographic
entropy is an explicit allocation error; the shim's weak random fallback is never
used. Native `Exfol.Fresh.randomUUID` remains the native provider.

The browser entry point imports the platform-independent `Exfol.Fresh.Source`
contract; it does not pull the native UUID generator's OS/network dependencies into
Wasm. Built-in value representations and evaluator semantics are shared.

Host limits: 32,768 source characters, 4,096 query characters, eight seconds per
request, 96 MiB maximum Haskell heap, and 1 MiB rendered response. Cancellation,
resource exhaustion, and runtime exceptions establish no success/failure proof.
The heap limit does not cap all browser/JavaScript memory. Returning an incomplete
outcome is not permission to accept an unproved source binding or assertion.

The WASI shim's UTF-8 argv sizing/copying is overridden to implement the byte-based
ABI correctly for Unicode queries. A fresh command instance per request avoids
carrying runtime state across sessions. The UI displays source/errors as text,
never executable HTML. Source remains browser-local; opening an example replaces
the current draft, so download work you want to keep separately.

The browser adapter's Node tests instantiate the actual shipped Wasm module and
exercise every example/query, residual existence/completion, strict assertions,
Unicode, host limits, session isolation, and fresh-tag uniqueness.

Toolchain reference: [GHC wasm binary distributions](https://github.com/haskell-wasm/ghc-wasm-meta)
and [the GHC wasm backend](https://downloads.haskell.org/ghc/latest/docs/users_guide/wasm.html).
Third-party browser notices are bundled at `dist/licenses.txt`.

The symbolic-domain example exercises guarded first-order overlay and complement.
The adapter returns nonsemantic `eliminated` records alongside values and residuals.
Explicit residual refinement/resumption is currently a native library API; the
browser does not preserve sessions between requests or offer assignment controls.

## Reusable result source

In Original mode, complete first-order results include a `source` expression separate from diagnostic
output; the UI shows it in a Reusable expression card. Paste it into a definition
to reconstruct the joint solution space, including restrictions and restored tag
identities. Single stopped results also return ordinary computation source. Mixed outcomes
provide one reusable expression per alternative in `sources`; no branch is silently
converted to success or dropped. The explicit constraints example demonstrates
`where` equations, disequalities and domain exclusions. Native users can run
`./scripts/dev source FILE EXPRESSION` for the same expression renderer.

## Deferred repository updates

A Git-based update workflow is planned so examples and evaluator builds can reach
the hosted playground without manual source uploads. No remote-fetch mechanism
or automatic deployment is configured yet. See `docs/roadmap.md` in the canonical
Exfol repository for the enhancement and version-compatibility requirements.

## Bundled sealed module demonstration

The independent-import example supplies a precompiled artifact through the
per-request virtual filesystem. The shared Haskell evaluator decodes and imports
it; JavaScript does not implement freshening or constraints. The example preserves
nominal tags and independently refines its two logical instances. Inspection keeps
the joint refinements visible alongside the specialized outputs. Module source is
not replayed. A general module file editor/upload interface remains future work.

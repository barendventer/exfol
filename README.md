# Exfol

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

Exfol is an experimental family of inspectable relational programming languages.
Associations are the building blocks; relations are values that programs can
construct, match and inspect. Mandatory evaluation must terminate, preserving
unknown work rather than claiming that it failed. The family has a
[shared specification](docs/spec/README.md); no final public language name has
been chosen.

## Current development: the next iteration

The next iteration has a separate frontend and a small executable bootstrap core.
It is the focus of new development, but **does not yet replace the original
prototype**. See [feature gaps and the review guide](docs/next-transition.md).

Implemented in the executable slice:

- Clouds and precipitation, associations, forward application and lexical captures.
- Partial arrays `()` and complete products `[]`, desugared to indexed relations
  and shared whole-value constraints.
- Unordered concrete relation/association patterns, finite inverse lookup and definedness guards.
- Closed modules, explicit imports, nominal tags and scoped closure reconstruction.
- Shared logical variables, aliases, joint refinement and constrained source reconstruction.
- Bounded symbolic recursive requests, native/simulated I/O and a pure JSON probe.
- An [Exfol-written parser](examples/next/parser/expression.exfol) that parses
  expressions, declaration files and its own source.

Quotation evaluation and generative imports remain unsupported. Reusable stopped
inspection supports structural continuations, including products, guards and
mixed results, with remaining reconstruction gaps tracked in the transition guide.
Reverse solving covers a finite structural fragment; it is not general synthesis.
Ordinary module imports retain and freshen exported logical contexts and stopped
work; generative imports and separate compilation remain migration work.
Annotations are not integrated assertion checks. Parsing an example does not
certify execution.

```sh
./scripts/dev editor
./scripts/dev next-probe test/next-probe/scope.exfol 'identity(5)'
./scripts/dev next-probe test/next-probe/scope.exfol '{}'
./scripts/dev next-probe test/next-probe/scope.exfol '...{}'
printf 'hello\n' | ./scripts/dev next-run --standard-io examples/next/io/echo.exfol
./scripts/dev next-run test/next-evaluation/induction.exfol
printf 'expression\n?x => {x; [5, {}]}' |
  ./scripts/dev next-run examples/next/parser/expression.exfol
./scripts/dev next-test
```

Commands use the pinned Nix environment. The probe returns versioned JSON and
never runs external effect handlers. It distinguishes successful empty values,
no outputs and refused evaluation; unavailable reconstruction is explicit.
The VS Code task **Exfol Next: Probe expression (pure JSON)** uses the current
source file. See [authoring tools](docs/agent-tooling.md),
[desugaring](docs/next-desugaring.md) and [the parser milestone](docs/exfol-parser.md).
Many files directly under `examples/next/` are still syntax/semantic targets;
the transition guide identifies working review examples.

The standard library will use [explicit prelude imports](docs/spec/standard-library.md).
Run `./scripts/dev next-prelude-test` for required `then`, `else` and `converse`
acceptance cases, including explicit imports, reconstructed relations and
exhaustive finite reference comparisons. Required acceptance gaps remain;
see the transition guide rather than assuming the whole suite passes.

## Original prototype and browser

The original prototype remains the implementation with richer constraint solving,
source reconstruction and sealed modules. Its commands retain their existing
names: `eval`, `verify`, `inspect`, `source`, `sources`, `explain` and `compile`.
They accept the original syntax, not next-iteration syntax. For example:

```sh
./scripts/dev eval examples/binding-inference.exfol
./scripts/dev source examples/explicit-constraints.exfol 'apart'
```

See [prototype evaluation](docs/evaluation.md), [module boundaries](docs/module-boundaries.md)
and [validation limits](docs/development.md#validation-status).
The original representation skeleton in `Exfol.Core` is distinct from the
next iteration's `Exfol.Next.Core`.

The [CodeMirror playground](sites/exfol-playground/README.md) offers explicit next-version and original modes, both running shared Haskell
through WebAssembly. Next mode includes the new syntax and eighteen examples; the
original mode and its saved drafts remain available. Build with `./scripts/dev playground-build` and preview with
`./scripts/dev playground-serve`. Migration must change the shared backend,
editor assistance, example catalog and tests together; changing highlighting
alone does not make next-iteration programs executable.

## Contributing and design

Follow [agent responsibilities and capability handoffs](docs/agent-workflow.md).
Application algorithms belong in Exfol; missing language facilities are separate
runtime tasks.

Start with [requirements](docs/requirements.md), [the roadmap](docs/roadmap.md),
[implementation guidance](docs/implementation-approach.md) and
[next-iteration support](docs/next-iteration.md). The
[original syntax reference](docs/syntax-and-examples.md) concerns the prototype;
use the [family grammar](docs/spec/grammar.md) for the new design.

## License

Exfol is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 2 of the License, or (at your option) any later
version. See [LICENSE](LICENSE) for the full text.

SPDX-License-Identifier: GPL-2.0-or-later

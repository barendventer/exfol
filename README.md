# Exfol

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

Exfol is an experimental family of inspectable relational programming languages.
Associations are the building blocks; relations are values that programs can
construct, match and inspect. Collections are called clouds; their mathematical
relationship to sets and types remains an open research question. Mandatory evaluation must terminate, preserving
unknown work rather than claiming that it failed. The family has a
[shared specification](docs/spec/README.md); no final public language name has
been chosen.

## Why Exfol?

Conventional programming separates computing values, describing their possible
forms, and reasoning about programs. Exfol investigates whether these activities
can share a relational foundation, reducing the need to express the same
knowledge in several specialized forms.

The vision is to express knowledge about computation once and exploit it in
many ways: forward and backward computation, constraint refinement, type
inference, analysis, transformation and program synthesis. Relations remain
inspectable values, and underspecified values can be meaningful results in
their own right. Mandatory evaluation terminates; unfinished computations
remain available to evaluator components for further evaluation rather than being mistaken for failure. Programs can constrain the possible results of suspended computations, but cannot observe their residual representations or the fact of suspension. Explicitly quoted expression data can be matched and transformed.
Extensible reasoning components could progressively increase what can be
derived from existing definitions without restricting what the language can
express to what a particular implementation can decide.

Exfol need not replace existing programming languages to be useful. Relational
descriptions could serve as a common foundation from which implementations in
other languages are derived, from JavaScript snippets and SQL expressions to
native code or hardware circuits. Compilation, transpilation, specialization
and synthesis could become related forms of evaluation, producing artifacts
suited to particular environments and constraints. The ambition is to express
what is known about a computation independently of where, when or how it will
ultimately be performed.

Exfol is a research project first and a prospective programming language
second. Whether necessarily terminating evaluation with intrinsic partial and
abstract computation can realize this vision usefully is an open question.
These are research ambitions, not established capabilities or commitments to
specific backends. Discovering their practical and theoretical limits,
including negative results, is itself a worthwhile outcome.

## Current development: the next iteration

The next iteration has a separate frontend and a small executable bootstrap core.
It is the sole active implementation. Original is retired as a supported target;
removal of its remaining integration is tracked in [#8](https://github.com/barendventer/exfol/issues/8). See [feature gaps and the review guide](docs/next-transition.md).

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

## Prototype retirement and browser

Next is the sole active implementation (decision 2026-12-27). Original is retired as a supported development target; physical removal is tracked in [#8](https://github.com/barendventer/exfol/issues/8). Current semantic contracts, not Original behavior, govern acceptance. Preserve useful algorithms, shared utilities, research examples and outstanding capability requirements before removing obsolete code, tests and documentation. Adapt inherited algorithms to current semantics; do not reintroduce obsolete tuple, combinator, equality or control-flow assumptions. Record immutable Git references and relevant capability issues; Git history is the archive, not a second maintained engine. Retirement does not wait for feature equivalence. Required gaps remain visible. Coordinate removal with #5/#6, including CLI, browser, editor, packaging and CI; preserve user drafts without silent reinterpretation.

The [CodeMirror playground](sites/exfol-playground/README.md) currently retains
both modes over shared Haskell/Wasm. Original mode and legacy CLI/build paths
remain pending removal; their presence is not a support commitment. Build with
`./scripts/dev playground-build` and preview with `./scripts/dev playground-serve`.

## Contributing and design

The [artifact runner](docs/artifact-runner.md) documents repository-managed
rootless Podman builds, commit-addressed packages, evidence and retrieval.
Trusted pushes to `master` and manual dispatches build artifacts; language test
failures remain visible. The queue controller provisions disposable runners for
trusted pushes. Its optional user timer requires separate installation.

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

# Implementation proposals

These documents explore candidate implementations and choices left open by the
[language-family specification](../spec/README.md). They are not normative additions
to that specification or claims of implemented features. Selected implementation
plans are identified explicitly and linked to the roadmap; other proposals remain
exploratory.

- [Execution drivers and nonproductive divergence](execution-drivers.md): initially
  return ordinary symbolic values for explicitly contracted divergence classes,
  distinguished by proof method, kind and semantic provenance. Normal matching
  and equality apply; no automatic hang propagation is imposed. Incremental
  recognition, immediate certificate verification/cache reuse, and selective
  finite closure materialization are accepted planned recursion-solver work.
  Recognition contracts are observable and their identity encoding remains open.
  Skip/error policies are deferred alternatives, alongside observation of
  infinite results.

- [Observable divergence literature review](observable-divergence-literature.md):
  formal and implemented precedents for contracted recursive-failure detection,
  certificate systems, and the costs for optimization, recursion and observation.

- [Sparse binary numbers](sparse-binary-numbers.md): a candidate representation
  view to compare using successor/predecessor, symbolic solving and reconstruction.
  It is not the mandated public numeric encoding.

- [Arithmetic lowering feasibility](arithmetic-lowering-feasibility.md): primary-source
  investigation of algebraic kernels, reversible operations, circuit optimization
  and explicit symbolic arithmetic, with a recommended bounded experiment.

- [Finite-fold scheduling](fold-scheduling.md): depth-first traversal selected as
  the initial implementation default; fair and adaptive strategies remain options.

- [Next-system readiness audit](next-system-readiness.md): feature inventory,
  small semantic blockers, library/sugar boundaries and a recommended first slice.

- [Literal values as erasable modules](literal-modules.md): compare ordinary
  literal/module interfaces against distinct base values with blessed protocol
  modules. Structural canonical keys avoid a required global interning registry;
  revisit during module synthesis, keeping erasure downstream of core correctness.

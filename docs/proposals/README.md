# Implementation proposals

These documents explore candidate implementations and choices left open by the
[language-family specification](../spec/README.md). They are not normative additions
to that specification, commitments to the prototype roadmap, or implemented features.

- [Execution drivers and nonproductive divergence](execution-drivers.md): a common
  conservative engine with candidate skip/error policies for proved nonproductive
  divergence, plus incremental observation of potentially infinite results.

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


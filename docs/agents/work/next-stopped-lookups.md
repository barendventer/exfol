# Next parity: reusable stopped lookups

## Assignment

Coordinator: integration, protocol/UI changes and acceptance tests. Runtime owner:
`joint_solver`, `src/Exfol/Next/Evaluation.hs` and `Probe.hs`. Independent conformance:
`joint_review`, driver/allocation boundary tests. No application algorithm belongs
in this work. Baseline is the reviewed joint-context/example commit `d3c7534`.

## First executable slice

Represent an unresolved application as stopped work with its evaluated operands
and immutable joint context. Reconstruct an ordinary application under one shared
logical-variable scope and existing nominal bindings. Keep it distinct from a
successful constrained result and from proved absence. Reading and inspecting
that source must stop equivalently and preserve the second representation.

Start with a direct top-level unresolved callable. Retain explicit refusal for
surrounding computation whose continuation cannot yet be represented; never return
an inner lookup as if it represented the entire outer expression. An ignored
argument must still establish argument existence. Source preparation and strict
I/O must not accept a stopped lookup as a value.

## Acceptance evidence

- `f=free;` queried with `f(5)` has reusable stopped source.
- Shared unknown function/argument identity and retained negative constraints
  survive reconstruction.
- An already evaluated nominal argument is referenced, not regenerated; an
  injected provider observes no replay during reconstruction.
- Stopped work has a distinct versioned probe status. Proved no outputs and
  successful `{}` remain distinct.
- Nested/argument-position stopped computations cannot silently disappear or
  become successful values.
- Structural source reconstruction terminates without resuming saved work.

## Later slices

General continuations and mixed completed/stopped alternatives, checkpoints for
budget exhaustion and module-context integration remain separate increments.
A catch-all conversion of diagnostic strings to the original query source cannot
satisfy this contract: it would lose specialization and replay resolved effects.

## Delivered initial slice

Structured stopped inspection now saves evaluated lookup operands and immutable
contexts, with tail rule/guard/sharing traversal for reconstruction. The probe
returns a separate residual object. The active residual suite and nominal allocation/reinspection checks cover this
slice; independent conformance review passes. Product/guard-condition and mixed
checkpoints remain open.

## Delivered increment: application continuations

Runtime ownership remains `joint_solver` for Evaluation/Probe, conformance
`joint_review` for independent allocation/hygiene boundaries, and coordinator for
NextResiduals, browser tests and documentation. Pending effects/diagnostics policy
edits predate this increment and must be preserved.

Saved work now has finite application structure and evaluated-value leaves,
without adding a suspension to admitted values. Function-position and
argument-position pending computations retain the enclosing application and its
existence obligations. Reconstruct the entire tree in one logical/nominal scope.
Tests cover both canonical read/show and behavior after narrowing a saved unknown
to a concrete relation. Later refinements resume changed work using cached value
leaves. The established allocation-sharing gate under multiple required contexts
is preserved. Independent conformance and 18 residual/30 nominal checks pass.
Guard/product/mixed-result continuations remain separate work.

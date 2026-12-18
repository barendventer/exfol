# Profiling evaluator work

The opt-in native profiler calls the shared pure probe once and returns its
ordinary semantic report alongside bounded cost counters. It never executes
external effect requests. Profiling does not add semantic reductions or change
which branches/constraints survive. Instrumentation still costs host time and
allocation, so profiled wall time is not an uninstrumented benchmark.

```sh
./scripts/dev next-profile test/next-profile/basic.exfol 'identity(7)'
./scripts/dev next-profile --limit 1000 examples/next/parser/expression.exfol 'parseProgram("")'
./scripts/dev next-profile examples/next/parser/expression.exfol '0' \
  +RTS -s -RTS > profile.json 2> runtime-statistics.txt
```

The launcher builds outside containment, then uses the existing bounded runner:
120-second wall timeout, aggregate 768 MiB cgroup ceiling, no swap and 256 MiB GHC
heap ceiling. See [resource controls](development.md#test-resource-limits) for
explicit overrides and the weaker opt-in fallback on hosts without user cgroups.
Direct `exfol-next profile` provides the same JSON but does not install those
host limits itself. A hard kill may prevent any final report; it never proves
absence. The ordinary `next-probe` command/schema is unchanged.

## Report and boundaries

`exfol.profile` version 1 is one JSON object on stdout. `result` is the unchanged
versioned ordinary probe report, including success/absence/stopped status,
diagnostics and reusable source where supported. Exit status follows the probe:
input/parse errors and refusals are nonzero; successful cooperative stops remain
stopped rather than failed. Logs, containment messages and RTS statistics use
stderr.

`profile` contains two independent partitions of the same consumed semantic
reductions:

- `phases`: `source_loading` (binding compilation, excluding the host parser),
  `query_preparation`, `query_evaluation` (including final normalization), and
  `reconstruction` (the existing source reconstruction actions).
- `operations`: selected existing tick sites for `lookup`, `matching`,
  `unification`, `request_execution`; all remaining ticks are `other`. These are
  direct, exclusive tick labels, not inclusive function costs, attempts or wall
  times. A ground row lookup can bypass general matching, for example.

Each axis sums to the same total until saturation. Fixed-cardinality strict
Word64 counters saturate and set `overflowed`; they retain no values, scopes or
source text. Their storage does not grow with alternatives. Consumed work remains
counted after failed alternatives/caught unsupported work, rather than being
rolled back with semantic state. The disabled path emits no observation events.

`limits.evaluationReductions` is the configured shared source/query allowance.
`limits.reconstructionReductionsPerAction` records the separate ordinary default
allowance used by each reconstruction action. Counter totals across these phases
can therefore exceed the source/query allowance. No fuel decrements are invented
for host parsing or rendering. `host.probeAndRenderNanoseconds` measures the
instrumented probe and forcing its rendered payload, excluding file reading and
stdout writing. It is whole-invocation timing, not phase timing. RTS `-s` covers
the whole process and reports host allocation/GC costs separately.

A profile ends at its completion/fault/cooperative pause. Its checkpoint can be
resumed using the ordinary shared API, preserving nominal allocations; profiled
resume and cumulative reports across multiple resumes are not implemented.
Binding/source attribution, branch/cache counters and an editor profile panel
remain later slices. No profiler-enabled GHC build or graphical viewer is
required for these first measurements.

## Comparisons

Keep the input, engine revision, grammar source, limits, host conditions and
outcome with a measurement. Compare fixed inputs across implementations and
separate loading from query execution; comparing two versions parsing different
own-source files confounds grammar changes and input growth. The pure probe
shares one source/query allowance; an I/O driver can have different stage
boundaries, so compare like invocations rather than treating their totals as
interchangeable. Required semantic acceptance remains separate from performance
observations. See [the active profiling record](agents/work/evaluator-profiling.md)
and [parser resource investigation](agents/work/self-parser-budget.md).

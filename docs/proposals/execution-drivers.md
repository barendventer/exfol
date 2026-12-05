# Candidate execution drivers and nonproductive divergence

These are implementation proposals, not requirements of the language-family
specification. They explore choices deliberately left open by the standard.
The names strict and non-strict are working labels for candidate implementations;
no language-wide behavior is established by this document.

The core now requires finite concrete branching. Productive infinite generators
mentioned below are therefore possible separate runtime extensions, not values or
enumeration facilities admitted by the core. Finite symbolic continuations and
symbolic infinite relations remain compatible with the core requirement.

## Common conservative engine

Drivers consume the values and residual expressions of the conservative engine.
They may resume work, interpret requests or generate executable code under an
explicit policy. Mandatory conservative analysis still terminates. Its outputs
must preserve the information a driver needs; a reduction valid only under one
interpretation must not be imposed unconditionally on all drivers.

This proposes two driver policies for handling proved nonproductive divergence.
The labels strict and non-strict identify these candidate policies; dropping a
divergent branch does not follow solely from the general definition of strictness.
The broader semantic profiles must still specify their bottom-propagation laws.

## Result production and completion

| Behavior | Meaning |
| --- | --- |
| Finishes without producing results | Empty enumeration |
| Produces finitely many results and finishes | Complete finite enumeration |
| Continues producing results indefinitely | Productive infinite enumeration |
| Executes forever without producing a result | Nonproductive divergence |
| Produces results, then never produces another or finishes | Known results with a nonproductive remainder |
| Returns symbolic work without deciding its outcome | Unresolved computation |

An infinite generator is not nonproductive merely because it never completes.
A nonproductive remainder does not invalidate results already produced. Neither
absence of a result so far nor slow production proves nonproductive divergence.

## Blessed nonproductive-divergence expression

The prelude provides a symbolic expression representing proved nonproductive
divergence under a specified interpretation. Call it `Hang` in this document;
this is specification notation, not adopted source spelling or a reserved word.
Its payload or retained scope must identify the computation and interpretation
when needed to preserve meaning. It is not a marker for arbitrary recursive syntax,
an exhausted allowance, cancellation or inability to prove termination.

The conservative engine may emit this expression when it has established that
the represented computation never produces a result. It need not detect every
such computation. A self request that may return remains ordinary request data.
The marker describes a computation, not proof that its originating constraint
problem has no satisfying assignment.

Like other symbolic expressions, the marker is inspectable and reconstructible.
Constructing or matching it as data does not itself execute its interpretation.
The proposed policies below apply when a driver interprets it as active computation; they
do not demand scanning quoted or inactive data for forbidden symbols.

## Non-strict driver's policy

When the driver encounters an active `Hang` branch certified by the conservative
engine, it treats that branch as contributing no results and proceeds to other
alternatives. It preserves prior results and their constraints. If the marker
represents only the remainder of a stream, only that remainder is discarded.
Productive infinite enumeration is not discarded by this rule.

This is an explicit execution interpretation, not an unrestricted solver rewrite.
It does not reopen sealed constraints or establish unsatisfiability of the original
symbolic problem. Negative observations such as `unless` use the resulting
execution interpretation only where that interpretation is explicitly selected.
A branching computation is not proved empty while other branches remain unresolved.

## Strict driver's policy

When the driver encounters the same active marker, it raises a distinguished
execution error or panic rather than skipping it or reporting logical failure.
The error should retain useful provenance. It is not a new successful result or
proof of an empty solution space. Prior results, if already delivered, are not
retroactively invalidated; the observation reports the error rather than successful
completion of the remaining computation.

## Actual runtime divergence

These rules primarily concern divergence already recognized and represented by
the conservative engine. If an unrestricted driver executes a computation that
actually loops without producing a result, the execution can remain stuck and
never return. No general runtime detection of that loop is required or promised.
The strict driver's panic is not a universal divergence detector, and the
non-strict driver's skip rule does not guarantee progress past unrecognized loops.

Scheduling can permit other branches to progress through interleaving, parallelism
or explicit bounds. Those are additional execution-policy guarantees, not automatic
consequences of either marker policy. Cancellation or a bounded driver returns
an interruption or residual status, not an invented `Hang` certificate.

## Observation interfaces

A driver interface should expose produced alternatives incrementally, with their
joint restrictions, and separately report exhaustion, pending work, interruption
or error. A terminating core may return a finite symbolic continuation for further
work rather than enumerate an infinite stream. A request for another result may
itself fail to return under an explicitly unrestricted policy.

Consumers must not infer completion from a finite prefix or treat a driver's
skipping policy as a static proof about all possible executions. Different driver
interpretations are explicitly named semantics, not silent implementation variation.
These drivers are implementation candidates, not specification requirements or
implemented prototype facilities.

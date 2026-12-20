# Scope-relative hidden shared capture reconstruction

## Assignment and boundary

Baseline `d1e8a54`, clean before this task. Runtime writer `branch_runtime` owns
only `src/Exfol/Next/Evaluation.hs`. Coordinator owns tests, docs, builds and
integration; `branch_review` independently reviews without edits/builds.

A returned callable may capture a logical variable that has no raw public value
path. Whole-value snapshots already preserve internal sharing. Ordinary scoped
inspection must also preserve sharing with the original value and its siblings;
it must not silently create an independent hidden variable. No new syntax,
primitive, evaluator search or new language semantics is proposed.

## Demonstrated gap

```text
pair=let{hidden=free;}in{
  "left"=>(?ignored=>hidden);
  "right"=>(?ignored=>hidden)
};
eq=?v=>v=>{};
```

After `selected=eq (pair.right 0) 3;`, original `pair.left 0` returns 3 and
rejects 5. Reconstructing `pair`, `pair.left` or `pair.left 0` instead introduces
a fresh private variable, losing that correlation. Native observations:
`.agent-logs/hidden-controls-8g0kvdl_/output.log`.
Initial five-test pre-fix run:
`.agent-logs/hidden-capture-baseline-9enwbob1/output.log`: constraints136/148,
eight existing failures plus four new scoped extraction failures. Explicitly
detached snapshot independence already passes.

## Acceptance and proof obligations

- Whole value, individual callable and individual result retain sibling
  refinement/refutation, with independent constants surviving.
- Same-scope second/third reconstruction preserves canonical source.
- Explicit snapshots remain detached; ordinary arbitrary string keys are not
  lexical binding names and must use faithful application syntax when needed.
- A captured local restriction can make a constant reader conditional. Such a
  reader is not an unconditional alias for an unrestricted sibling's identity.
- An identity reader whose parameter shadows a captured name is not a forwarding
  reader. Qualified accesses rooted at that parameter are also shadowed.
- Selection initializer boundaries must not generate recursive references to the
  binding being replaced; existing nominal and allocation behavior must remain.

## Implementation boundary

Reconstruction derives aliases from exact context-free constant readers behind
unique string keys. The generated source uses an ordinary delayed application to
an empty cloud. Raw public logical references take precedence. The certification
rejects captured semantic contexts, pending output bindings, conditional values
and shadowed parameters; it does not execute code or perform proof search.
Literal string selectors cover keys that cannot be dotted identifiers.

A narrow source reconstruction reduction recognizes the same certified reader
application. This avoids repeatedly inlining its captured object during later
round trips. All walks are over finite existing paths and captures; ordinary
source reconstruction retains its existing budget. No new syntax or value family
is introduced.

Do not bind the reader's result eagerly outside its enclosing callable: refuting
the hidden variable eliminates its outputs, but leaves the callable itself as
successful data. Tests preserve that distinction. Explicit snapshots remain
independent. Non-forwarding or conditional-only hidden paths and other key shapes
remain broader acceptance gaps; this bounded repair does not claim universal
hidden capture reconstruction.

## Validation

Initial focused run `.agent-logs/hidden-capture-focused-_4unfxgo/output.log`
exposed string-key canonical instability, now repaired. The old code-action
stop expectation advanced to a delayed reader; its replacement checks original
sharing after refinement and refutation. Broad bounded validation `.agent-logs/hidden-capture-final-ell7417r/output.log`
passes all eight new constraint cases (143/151); the 42 known acceptance failure
names are unchanged across ten suites. The sole additional failure was malformed
setup in the new code-action test, subsequently corrected and strengthened to
require explicit successful and refuted outcomes. The corrected code-action suite passes 22/22 in
`.agent-logs/hidden-capture-actions-8c8yrbde/output.log`, without warnings or
resource exhaustion. Combined final evidence is 1775/1817 passing, with the same
42 required acceptance gaps. The broad run's test-local shadowing warning was
also removed in the corrected test. No editor/browser rebuild or publication
is included in this slice.

Independent review found the source boundary sound and proportionate: the
certification predicate is shared, aliases are derived from current captures,
and static selector traversal does not execute user code. Review also required
unsafe reader candidates to precede valid candidates in regressions so candidate
ordering cannot mask eligibility errors. The main work costs were one canonical
string-selector correction and strengthening test evidence; no new interpreter,
public API or redundant persistent identity index was needed.

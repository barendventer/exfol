# Tooling annotations and bootstrap checks

Annotations attach diagnostic, hinting, testing and debugging metadata to a
single declaration, or to an explicitly grouped expression. They add no reserved
words. Names are qualified identifiers after `@` and resolve in a tooling
registry rather than as executable program bindings.

```text
namespace Examples {
  identity = ?x => x;

  @check.equal({5})
  answer = identity(5);

  @check.empty
  absent = [5, ...{}];

  @check.equal({{}})
  presentEmpty = {};

  standalone = (@check.equal({{}}) {});
}
```

Multiple annotations may precede a target and apply independently. The target
of declaration annotations may be a binding, namespace or export spread.
Expression annotations require parentheses: `(@debug.trace() (f x))` annotates
the whole application. A nullary annotation may omit `()`, except when its
expression target starts with `(`: a following parenthesis is always consumed as
an annotation argument list. Trailing argument commas are not admitted. There
are no bare expression statements; use a binding with annotated `{}` for a
standalone diagnostic target.

## Semantic isolation

Annotations do not filter outputs, add refinements or change nominal identity.
Arguments are syntax evaluated only by the tooling handler, in the target's
lexical scope on an immutable isolated analysis context. A handler must preserve
joint correlations and resolved effects. It must not replay allocations or I/O.
Hints may change implementation strategy only while preserving meaning. Explicit
requests for a different evaluator's semantics remain program expressions.

Declaration checks inspect the target's result alternatives. Their arguments can
refer to names visible in its scope. Namespace checking requires an observer of
its interface; a spread observer must distinguish contributed associations from
its containing namespace. Merely parsing a module body must not execute its
checks; they apply when that body is instantiated. Quoted annotations remain
expression data until that quoted code is interpreted. Tooling traversal must
not execute checks inside quotations as if they annotated the enclosing program.

Unknown names and invalid handler arguments produce diagnostics. They do not
change the annotated expression. A test runner reports unrecognized checks as
unexecuted rather than silently counting them as successes.

## Bootstrap checking protocol

| Annotation | Requirement |
| --- | --- |
| `@check.equal(expected)` | Complete output set equals the members of the one choice value returned by `expected` |
| `@check.empty` | No outputs exist |
| `@check.residual` | Evaluation retains unresolved work |

Equality is canonical literal value equality, not interpreted semantic equality.
Output order and duplicate generation are immaterial. `{5}` expects one output,
5. `{{}}` expects one output, the empty choice. `{}` expects no outputs. In
particular, `@check.empty` is about absence of results, not an empty relation
returned as a result. Expected expressions themselves must return exactly one
choice value; its members describe the expected result set.

Checks produce passed, disproved or unresolved outcomes. Handler absence, malformed
arguments or unavailable observation instead report that the check was unexecuted.
A suspended result prefix cannot establish complete output equality or absence.
One known successful result already disproves emptiness. A successful symbolic
variable by itself is not unresolved work; observers must distinguish it from
an actually pending computation.

Tooling may report disproved or unresolved checks as advisory warnings or use
an explicitly selected test/build policy that fails the command. Neither policy
changes the module's output values. Unknown and unexecuted checks must remain
visible in test reports. Assertions inspect; they are not solver constraints.

## Implementation status

The next frontend parses and reconstructs annotations. `Exfol.Next.Check` supplies
the pure check protocol with an injected observer and choice-member operation;
it does not interpret syntax as evaluated values. Tests exercise that protocol
with small supplied observations, separately from parsing the annotated examples.
The next evaluator does not exist yet, so the example assertions are executable
expectations for that future integration, not semantic checks currently run by
`exfol-next parse`. Hint and debug handlers likewise remain future tooling work.

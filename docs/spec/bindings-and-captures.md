# Parameter introduction and lexical references

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

`?name` introduces an association-local parameter. Subsequent occurrences use
ordinary lexical name references, including in input patterns:

```text
identity = ?x => x;
eq = ?x => x => {};
constant = ?x => (?ignored => x);
converse = ?f => (f(?x) => x);
```

Association-local scope includes the input, output and attached constraints.
An introduction in an executable input expression, such as `?x` in `f(?x)`,
belongs to that association. Matching must constrain the original input through
`f`; the output returns that same variable. Nested associations own their own
introductions and can reference enclosing parameters by ordinary names.

Introducing a parameter whose name is already visible in the relevant lexical
scope is rejected; choose a different name for an independent parameter. A
reference to an enclosing parameter retains its identity rather than introducing
a new local. Repeating `?x` is not how equality is expressed: use `x` after its
introduction. Diagnostic spelling is not binding identity. Alpha-renaming must
preserve references and sharing across nested relations and constraints.

Quotation is a staging boundary. Raw names, introductions and references are syntax, not resolved bindings. Only active `# Parameter introduction and lexical references

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

`?name` introduces an association-local parameter. Subsequent occurrences use
ordinary lexical name references, including in input patterns:

```text
identity = ?x => x;
eq = ?x => x => {};
constant = ?x => (?ignored => x);
converse = ?f => (f(?x) => x);
```

Association-local scope includes the input, output and attached constraints.
An introduction in an executable input expression, such as `?x` in `f(?x)`,
belongs to that association. Matching must constrain the original input through
`f`; the output returns that same variable. Nested associations own their own
introductions and can reference enclosing parameters by ordinary names.

Introducing a parameter whose name is already visible in the relevant lexical
scope is rejected; choose a different name for an independent parameter. A
reference to an enclosing parameter retains its identity rather than introducing
a new local. Repeating `?x` is not how equality is expressed: use `x` after its
introduction. Diagnostic spelling is not binding identity. Alpha-renaming must
preserve references and sharing across nested relations and constraints.

 and `~` operands participate in current-stage lexical binding. Embedded values preserve identity; quoted names compare literally, not modulo alpha-renaming. See [symbolic expressions](symbolic-expressions.md).

`free` remains an anonymous logical-variable expression, distinct from local
parameter introduction. `fresh` remains an import modifier. Namespace/module
`=` binders retain their separately specified lexical rules.

This is the family specification. The prototype retains its existing implicit
pattern binders and explicit enclosing-reference syntax.

## Local declarations

`let { declarations } in expression` introduces sequential nonrecursive lexical
bindings. Each declaration sees the enclosing scope and preceding declarations;
its own new binding and later declarations are unavailable. The body sees the
completed local scope. Existing duplicate-name and capture rules still apply.
Namespace, spread and annotation declarations retain their ordinary meaning.
Local names do not become bindings in the enclosing lexical scope.

Local declarations and their body share the enclosing refinement context.
Required uses can therefore refine a preceding logical binding and its aliases;
contradictions eliminate dependent contributions while preserving independent
alternatives. A local block is not a module sealing/import boundary and does not
refresh logical identities or grant module/root-program import authority.
Reconstruction must retain these dependencies, captures and resolved allocations;
a cloud-wrapped lambda or synthetic module is not an equivalent encoding.

The Next surface AST, parser and printer represent this form directly. Evaluator
and stopped-source support require their own semantic and reconstruction checks;
parser round trips alone establish neither.

## Selected collection and application scope

Named references and `expression as name` preserve logical identity; ordinary unused arguments impose no existence requirement, unlike explicit required matches and guards. Collection retains externally refinable dependencies; local source refinement must not freshen captured identities. Precise binder ownership and cancellation for arbitrary `any`/`all` expressions remain formalization obligations, not permission to adopt the legacy comprehension scope unchanged. See [selected application contract](application-and-construction.md) and [intensional cycle research](../proposals/cloud-self-membership.md).

## Legacy comprehension-local introductions (migration reference)

`collect head from { conditions; }` owns parameter introductions directly in its
condition expressions, including guards. A name is available in its introducing
clause, subsequent clauses and the head; a prior clause cannot refer to a name
introduced only later. Resolve the textually earlier head after the body scope
is established. Existing no-shadowing and no-reintroduction rules apply.

Nested associations, quotations, modules, local declaration scopes and nested
comprehensions keep their own binder/staging rules. Do not promote their formal
parameters into the enclosing comprehension. Outer logical variables remain
captured parameters; they are not quantified by this collection. The collected
image ranges over all joint satisfying local assignments, preserving correlations.
Names do not escape lexically; exported logical values and suspensions retain
their needed identities, restrictions and scopes. See the accepted
[contract](../proposals/cloud-comprehensions.md) and its implementation status.

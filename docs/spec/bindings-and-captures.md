# Parameter introduction and lexical references

> **Provisional:** Everything in this project, including the language design,
> specification, implementation and APIs, is experimental and subject to change.
> No stable standard or compatibility guarantee is currently offered.

`?name` introduces an association-local parameter. Subsequent occurrences use
ordinary lexical name references, including in input patterns:

```text
identity = ?x => x;
eq = (?x, x) => {};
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

Quotation introduces a distinct code stage. Quoted parameter introductions and
references follow these rules within the quoted code's environment. They are not
outer pattern holes. Explicit value/tree escapes cross the quotation boundary;
see [symbolic expressions](symbolic-expressions.md). A quoted binder need not
have a different spelling from an outer parameter merely because they occur at
different stages. Moving syntax must preserve binding identities.

`free` remains an anonymous logical-variable expression, distinct from local
parameter introduction. `fresh` remains an import modifier. Namespace/module
`=` binders retain their separately specified lexical rules.

This is the family specification. The prototype retains its existing implicit
pattern binders and explicit enclosing-reference syntax.

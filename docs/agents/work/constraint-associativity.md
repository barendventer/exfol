# Left-associated constraint chains

User-approved syntax change: `a : P : Q` groups as `(a : P) : Q`.
Explicit `a : (P : Q)` retains a nested condition; application remains left
associated and arrows remain right associated. The proposed implicit `it`
subject reference is not implemented by this change.

Root owns the runtime parser, evaluator scope fix, native/browser tests and docs.
`constraint_parser_application` owns the Exfol-written parser change in
`examples/next/parser/expression.exfol`; it uses a left-accumulating tail, not a
host application substitute. `guard_review` independently reviews the boundary.
Existing guard-existence, reconstruction and policy edits are preserved.

Independent review found the evaluator's single-guard association recognition
insufficient for a left-associated guard spine. A regression reproduced an
unresolved input name. The finite `guardedAssociation` view now retains the full
guard spine inside the association parameter scope. Construction, allocation
classification and deferred-allocation traversal use the same view. The walk
descends only finite syntax; parsing each tail consumes a colon and association.

Acceptance includes native and Exfol-written parser AST checks for both
groupings, quotation reconstruction, shared membership intersection in either
constraint discovery order, contradictory refinements, returned empty clouds,
association parameter scope and canonical reconstruction. Browser tests exercise
the same shared evaluator, including parsed grouping and callable guard chains. Native syntax tests cover
quotation AST reconstruction; runtime quotation evaluation remains a separate
parity gap and is not required by these parser checks.
Independent review passes. Verified under pinned Nix and bounded test runners:
825 Next examples, 582 prelude cases, 89 original round-trip cases, 93 doctests
and 412 actual WebAssembly tests. The browser was rebuilt locally; no commit or
publication is assigned for this change.

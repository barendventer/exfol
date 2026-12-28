# Cloud self-membership and correlated collection: proposed reduction traces

Research note for [#13](https://github.com/barendventer/exfol/issues/13), following the [selected extension redesign](../spec/application-and-construction.md). These are proposed symbolic reductions, not observations of the current evaluator or a proof of a complete cloud model.

## Definitions

```exfol
eq = ?a => a => {};
member = ?a => ?S => eq a (any S);
isSet = any {
    {} => {};
    ?S => any S;
};
C = all (?x : isSet x);
```

The experimental predicate name is retained. A successful result of isSet witnesses cloudhood; it need not be {}. The empty-cloud association handles the empty case, and the second association exposes inhabitants of a nonempty cloud. A guard requires a successful result, not a particular returned value.

## Identity convention

Let X denote the single logical identity introduced by ?x in C, and write E(X) for X : isSet X. In the traces below, X is metanotation for that identity, not a new Exfol binder or source variable. Every expansion of C denotes the same all E(X), including its dependencies. Expanding a name does not allocate a fresh X. Association parameter binders are renamed hygienically as necessary, independently of this shared identity.

Assume for this experiment that all retains this dependency even when represented intensionally, and that covariant any (all E(X)) exposes E(X) without freshening X. These are the precise proposed premises to validate; the existing sharing requirement alone does not settle all collection binder semantics.

## Trace A: member C C

```text
member C C
  -> (?a => ?S => eq a (any S)) C C
  -> (?S => eq C (any S)) C
  -> eq C (any C)
  -> (?a => a => {}) C (any C)
  -> (C => {}) (any C)
  -> ((all E(X)) => {}) (any (all E(X)))
  -> ((all E(X)) => {}) E(X)
```

Both occurrences of C are expanded with the same X. Matching the argument against the required LHS produces the joint obligations

```text
X ≡ all (X : isSet X)
isSet X
```

Here ≡ denotes a solver equality obligation, not source syntax. The equality contains X on the right through a retained collection dependency. Its essential cyclic shape is X ≡ all X. The proposed occurs check forbids that cyclic substitution, including through a guarded collection. Do not discharge the guard by independently finding a witness for isSet C: the required equality must also succeed in the same context. Non-strictness cannot discard this required match just because the result is constant.

Consequently the desired result of this reduction is ordinary match failure (refutation), not suspension. An alternative account is a general matching rule: `all X` never matches the same correlated `X`. More precisely, the proposed rule would reject matching a collection `all E(X)` against its own exposed expression `E(X)`, retaining the shared identity and guards. This could be an ordinary negative matching rule rather than an exceptional occurs-check outcome. Whether the two accounts are equivalent remains to be established; neither requires a special case for `member` or `isSet`. A justified negative matching rule should discharge the obligation immediately. Suspension is not the desired solution here; it remains a conservative fallback only if an implementation has not yet established the required negative result.

## Trace B: isSet C

Start with the original, unrefined C, not a context contaminated by the unsuccessful match in Trace A.

```text
isSet C
  -> (any { {} => {}; ?S => any S; }) C
```

Expose the two associations. Their contributions are schematically

```text
({} => {}) C
(?S => any S) C
```

The first requires equality with the empty cloud. We do not need to decide that branch to exhibit success. The second gives

```text
(?S => any S) C
  -> any C
  -> any (all E(X))
  -> E(X)
  = X : isSet X
```

A candidate satisfying assignment in this solution space is X ≡ {}. Unlike Trace A, this is an acyclic refinement. Its remaining guard is

```text
isSet {}
  -> (any { {} => {}; ?S => any S; }) {}
```

The empty-cloud association matches and returns {}. The other association reduces to any {}, which contributes no results. Thus the guard succeeds and the candidate X = {} witnesses a successful result {} of isSet C. This is an existence proof, not a claim that {} is the only result of isSet C or that the whole cloud C is {}. Witness refinement must be handled in the appropriate solution context; it must not destructively replace the collected extension with a singleton or leak into unrelated alternatives.

## Why the observations differ

Both traces expose the same constrained identity. Trace A additionally demands that this identity equal its own collection; Trace B merely needs an admissible satisfying assignment. The empty cloud supplies such an assignment without creating a cyclic substitution. Thus the proposed negative matching rule or occurs-check account distinguishes successful cloudhood from unsuccessful self-membership without adding a special case to member or isSet, or introducing programmer-visible universe ranks.

## Related negative matching property: any

The same correlated identity should also fail to match its own exposure: X ≡ any X. Indeed, member X X expands to eq X (any X), so this property directly expresses the desired absence of self-membership. Unlike all X, any X exposes inhabitants rather than constructing a collection; an ordinary syntactic occurs check need not account for both in the same way.

Distinguish the two obligations. Rejecting X ≡ all X may be a foundational admissibility restriction on construction, analogous to rejecting X ≡ {X} for a single-valued X. Consider direct and indirect constructor cycles, including X ≡ {Y}, Y ≡ {X}. Whether the guarded/intensional all case follows from the same restriction still requires justification. By contrast, X ≡ any X is a candidate theorem of the resulting semantics, not an independent axiom. If cyclic construction X ≡ {X; 5} were admissible, exposure could yield X itself. The research obligation is to establish that the construction restriction is preserved by general cloud construction, exposure, identity, matching, refinement and recursion, and suffices to exclude self-membership without assuming that theorem in its proof. Include symbolic/intensional collections, guarded expressions, indirect dependencies and extensional equality. The desired outcome is ordinary refutation, not suspension. Do not infer the general result merely from the particular C trace.

## Intensional collection cycles and substitution invariance

For explicit constructor cycles, ordinary unification should suffice. Given X ≡ Y and Y ≡ {X}, eliminating either representative leaves X ≡ {X} or Y ≡ {Y}, respectively. Given X ≡ {Y} and Y ≡ {X}, substitution instead yields X ≡ {{X}} (or the symmetric Y obligation). A recursive occurs check rejects either nested cycle. Satisfiability must not depend on representative choice or substitution order.

The corresponding argument for intensional collections is an open research obligation. An irreducible all expression is a potentially valid symbolic cloud, not necessarily a suspension or an opaque value. For example, X ≡ Y together with Y ≡ all E(X) should expose the same correlated dependency whichever representative is eliminated, provided that E retains X as a dependency rather than abstracting it. Establish which dependencies are retained, how substitution traverses them without capturing local binders, and whether the resulting cyclic obligation is genuinely inadmissible. Do not assume that a syntactic occurrence under all is always a constructor cycle: the scope and semantics of the occurrence matter.

Keep irreducible intensional forms under review beyond this particular example:
- Identity, aliasing and substitution must preserve relevant dependencies, including across reconstruction and module boundaries.
- Refinement and exposure must preserve correlations without replaying introductions or destructively narrowing unrelated alternatives.
- Extensional equality and alternate symbolic representations must not hide inadmissible cycles or cause rejection of legitimate clouds merely because their descriptions contain a recursive reference.
- Investigate whether these properties remain invariant under reduction order, nested any/all, and later materialization. Distinguish a valid irreducible intension from suspended evaluator work.

These are research questions, not a mandate to enumerate intensional clouds or to reject every symbolic dependency cycle. The aim is to justify ordinary refutation where construction is inadmissible while preserving legitimate symbolic clouds.

## Research obligations and regression probes

- Establish collection ownership and dependency retention precisely, including scope-preserving expansion, cancellation and witness refinement. If all abstracts X as a bound variable, the displayed occurs check does not follow.
- Investigate the general negative matching rule `all X` versus the same correlated `X`, including guarded expressions. Establish its soundness and relationship to occurs checking; do not confuse this with matching a collection against an independently introduced variable.
- Justify that rejecting X ≡ all E(X) is semantically sound, not merely a limitation of syntactic unification. In particular, extensional equality and alternate representations of the same cloud must not evade or spuriously trigger the rule. Ordinary occurs checking is not by itself a proof of well-founded cloud membership.
- Investigate indirect dependency cycles and whether the general desired invariant not (member x x) can be justified. Do not infer that universal invariant solely from this example.
- Compare C with an alias of C, repeated named references, and independently introduced collections. Preserve correlations without confusing independent binders. Probe isSet C, member C C, member {} C, and the empty-cloud case. Check that unsuccessful matching does not poison subsequent independent observations.
- Distinguish successful values, proven absence and unsupported cyclic obligations in test evidence. No change to selected evaluator acceptance rules is authorized by this note alone.

The proposed observations are that isSet C succeeds and member C C refutes by ordinary match failure, without suspension. Their full denotational justification remains research work; neither implicit stratification nor unrestricted comprehension is established here.

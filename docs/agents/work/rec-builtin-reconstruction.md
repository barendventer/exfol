# Recursive-machine builtin source references

Root owns a narrow runtime reconstruction fix and probe regressions. Independent
conformance reviewer: editor_probe_review. Preserve existing profiling and
editor-introduction dirty changes. Writable: Evaluation.hs, NextProbe.hs and
this record/current index. No application host logic or language change.

The user's tour defines powerSet using Rec.run. Applying powerSet to the finite
cargo cloud succeeds; inspecting powerSet returns success with reconstruction
unavailable, message `unresolved name: Rec.run`. Runtime builtin resolution and
coreSource lexical capture reconstruction differed. No import is missing.

coreSource preserves known bootstrap builtin names only after lexical bound and
captured resolution, and only when the extraction root is not shadowed. Qualified
local roots must be alpha-renamed before considering builtin references, matching
futureSource's existing rule. Independent review caught this scope requirement;
regressions cover local Rec.run and extraction-root shadowing as well as builder
reconstruction, reapplication and canonical second printing.

Direct reconstruction of evaluated Operation values and captured operation aliases
remains an existing separate unsupported case; this fix reconstructs references
inside callable source bodies. It does not claim all runtime operations satisfy
round trips. Termination: one finite name lookup/membership check at an existing
syntax traversal node, no new evaluation or recursive traversal.

Validation: 79 bounded probe examples pass (`/tmp/exfol-rec-reconstruction.log`).
Independent scope/conformance/maintenance review passes after the qualified-root
fix. Actual user-tour powerSet reconstructs to available source; reinsertion,
eight-subset application and canonical second printing pass. Installed editor
updated successfully (`/tmp/exfol-rec-flatpak.log`), including staged sandbox
association and I/O smoke checks. No user source edits, commit or public
publication requested.

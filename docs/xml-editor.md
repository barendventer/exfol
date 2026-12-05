# Legacy host XML runtime harness

This is a Haskell application used as a console-driver test harness. It is not\na working Exfol application example and is no longer the development priority.\nSee [the Exfol-written parser](exfol-parser.md) for the replacement direction. The CLI
uses an [XMLStarlet-style subset](https://xmlstar.sourceforge.net/doc/UG/xmlstarlet-ug.html):
edit tags/attributes or extract selected elements/attribute values. It compiles
commands into ordinary inspectable Exfol effect descriptions and uses the same
native/simulated request protocol as hand-written programs. It is not XMLStarlet
compatibility, a full XPath engine, or a new language-family primitive.

## Try the editor

~~~sh
./scripts/dev xml ed -r //item -v entry examples/next/xml/items.xml
./scripts/dev xml ed -u //item/@status -v ready examples/next/xml/items.xml
./scripts/dev xml ed -d //item/@status examples/next/xml/items.xml
./scripts/dev xml sel -t -c //item examples/next/xml/items.xml
./scripts/dev xml sel -t -v //item/@status examples/next/xml/items.xml
printf '<root><item/></root>' | ./scripts/dev xml ed -r //item -v entry -
~~~

Editing writes the result to stdout by default. Adding -L replaces the input
file on successful commit. Quote selectors when a shell might interpret them.
The selector subset is //tag and //tag/@attribute, using exact lexical names.
Attribute updates change existing attributes; deletion of absent attributes is a
no-op. Selection -c concatenates copies in document order. Selection -v returns
the first matching attribute's value, or empty text. No general XPath expression,
namespace expansion, arbitrary expression evaluation or element deletion is implied.

The implementation handles nested elements, mixed text, attributes, comments,
CDATA input, Unicode text and predefined/numeric character references. It accepts
ASCII XML names and XML 1.0 UTF-8 declarations. Unsupported DTDs, general entities,
processing instructions and non-ASCII names are rejected. No external entity
loading occurs. Serialization normalizes empty elements, quotes, escapes and
declaration/CDATA syntax; it does not preserve byte formatting. Its scope is a
documented subset of [XML 1.0](https://www.w3.org/TR/REC-xml/), not a validating XML
processor. The pure Haskell implementation is a bootstrap interpreter component;
an Exfol library implementation remains future self-hosting work.

## Exfol editing and transaction descriptions

The XML bridge operates on text without adding a runtime document value category:

| Description | Pure result |
| --- | --- |
| XML.rename(old)(new)(text) | Serialized document with matching tags renamed |
| XML.setAttribute(tag)(key)(value)(text) | Set/create attributes on matching elements |
| XML.updateAttribute(tag)(key)(value)(text) | Update existing matching attributes |
| XML.deleteAttribute(tag)(key)(text) | Remove matching attributes |
| XML.extract(tag)(text) | Concatenated matching subtrees |
| XML.attributeValue(tag)(key)(text) | First matching attribute value |
| XML.requireTag(tag)(text) | Original text if a tag exists; otherwise no outputs |

Malformed XML is refusal with a diagnostic, not logical failure. Unsupported or
unresolved work must not justify selecting a fallback. By contrast, a proved
missing tag is ordinary failure and can cause rollback.

~~~text
main = IO.transaction({
  IO.writeFile("db.xml")("<wrong/>")(IO.fail);
  IO.writeFile("db.xml")("<wanted/>")(IO.done);
})(IO.done);
~~~

The transaction constructor explicitly selects a bounded depth-first branch policy.
It tries alternatives until one succeeds. Cloud ordering is not a portable priority
contract; when more than one branch can succeed, either successful history may be
selected. IO.fail rejects a branch. A continuation producing no outputs also rejects
it. IO.done completes a candidate. The outer transaction commits that candidate and
then runs its following program.

Nested transactions are savepoints, not independent external commits. Their writes
merge tentatively into their parent. If later work fails, search can revisit an
earlier nested choice. Parent writes survive a failed child attempt; abandoned child
writes do not. Search has a shared 10,000-step budget. Exhaustion is refusal, not
proof that all branches failed.

~~~sh
# Use a disposable copy: these programs deliberately commit changes.
cp examples/next/xml/items.xml /tmp/exfol-demo.xml
printf /tmp/exfol-demo.xml | ./scripts/dev next-run examples/next/xml/fallback.exfol
printf /tmp/exfol-demo.xml | ./scripts/dev next-run examples/next/xml/nested.exfol
~~~

The fallback demo stages an edit, reads the tentative file, fails a required tag
match, and retries against the original snapshot. Only the successful edit and
its buffered console output commit. The nested demo revisits an inner savepoint
after a subsequent check fails. The all-fail demo leaves the live file and console
output unchanged and returns failure.

## Simulation and native commit

The generic driver owns immutable file overlays and buffered write journals.
First reads of paths are cached across sibling attempts. Subsequent reads in a
branch see its tentative writes. Reads may therefore occur before selection, but
writes are never issued to the external handler speculatively. The same protocol
works with the in-memory World or native handles. No playground publication is
included in this change.

A successful outer scope emits one Commit batch. This first implementation permits
one file plus buffered stdout/stderr. The native handler prepares a sibling temporary
file, closes it and replaces the target pathname. Console output follows a successful
replacement. A failed commit stops the following program. Temporary files are cleaned
up on ordinary errors.

Assumptions and limits:

- One cooperating writer; there is no locking, conflict detection or cross-file
  atomic snapshot. External changes since a cached read may be overwritten.
- Pathname replacement changes file identity; symlinks and hardlinks do not retain
  ordinary in-place-update behavior. Existing basic permissions are copied.
- No fsync/crash-durability guarantee. A console failure after file replacement
  cannot undo that replacement.
- Native terminal and stream reads inside transactions are refused. Read input
  before entering the transaction; fully simulated interactive-input policies
  remain future driver work.
- Transactional append needs a readable existing snapshot or an earlier tentative
  write. Nontransactional append retains its ordinary create-if-missing behavior.
- The runner's unsupported solver fragment still reports refusal. It does not
  claim unrestricted relational synthesis or inverse XML parsing.

Tests cover simulation/native equivalence on representative edits, cached reads,
read-your-writes, nested backtracking, all-failed alternatives, buffered console
output, commit refusal, malformed XML, CLI exit status and source reconstruction.

# Terminal I/O prototype

The next iteration has an explicit request driver alongside its frontend. This
is a small interpreter for constructing and running I/O descriptions, not the
general family solver. The protocol
has native and pure simulated interpretations. It adds no parser keywords.

## Launch commands

~~~sh
./scripts/dev build
printf 'hello\n' | ./scripts/dev next-run --standard-io examples/next/io/cat.exfol
./scripts/dev next-run --standard-io examples/next/io/interactive.exfol
printf 'hello\n' | ./scripts/dev next-run --standard-io examples/next/io/files.exfol
./scripts/dev next-test
~~~

The cat example is a whole-input text passthrough; tee copies to a fixed path
and stdout. Neither is yet a full POSIX utility. The file example creates/replaces exfol-output.txt in the current directory,
appends text, then reads it back. Standard streams inherit shell redirection:
redirect the echo example to a file or pipe it to another command. Cabal progress
is suppressed by next-run so stdout contains program output. Build first when
using the launcher in a pipeline for the first time.

## Selected future symbolic request direction

The examples below document the existing prototype protocol, not a final quotation-based encoding. Future symbolic I/O follows the [explicit staging contract](spec/symbolic-expressions.md): request syntax remains inspectable, operation identities and ordinary operands are embedded explicitly with `# Terminal I/O prototype

The next iteration has an explicit request driver alongside its frontend. This
is a small interpreter for constructing and running I/O descriptions, not the
general family solver. The protocol
has native and pure simulated interpretations. It adds no parser keywords.

## Launch commands

~~~sh
./scripts/dev build
printf 'hello\n' | ./scripts/dev next-run --standard-io examples/next/io/cat.exfol
./scripts/dev next-run --standard-io examples/next/io/interactive.exfol
printf 'hello\n' | ./scripts/dev next-run --standard-io examples/next/io/files.exfol
./scripts/dev next-test
~~~

The cat example is a whole-input text passthrough; tee copies to a fixed path
and stdout. Neither is yet a full POSIX utility. The file example creates/replaces exfol-output.txt in the current directory,
appends text, then reads it back. Standard streams inherit shell redirection:
redirect the echo example to a file or pipe it to another command. Cabal progress
is suppressed by next-run so stdout contains program output. Build first when
using the launcher in a pipeline for the first time.

, and splices preserve syntax. Aliases of the same nominal tag must match equally. Constructing or matching a quotation does not perform I/O. Driver interpretation, continuation handling and effect authorization remain separate; the final request encoding is not selected here.

## Requests and continuations

~~~text
main = IO.readText(?text => IO.write(text)(IO.done));
~~~

The main binding is an ordinary program description. Parsing, source rendering
and preparation do not execute it. The run command selects the native driver.

| Description | Behavior |
| --- | --- |
| IO.done | Finish successfully |
| IO.readLine(continuation) | Read a line from stdin, stripping its LF |
| IO.readText(continuation) | Read the rest of stdin through EOF |
| IO.readFile(path)(continuation) | Read a UTF-8 text file |
| IO.write(text)(next) | Write and flush stdout |
| IO.writeLine(text)(next) | Write text followed by LF and flush stdout |
| IO.writeError(text)(next) | Write and flush stderr |
| IO.writeFile(path)(text)(next) | Replace/create a UTF-8 text file |
| IO.appendFile(path)(text)(next) | Append/create a UTF-8 text file |

Read-text/file responses are strings. Read-line responses use ordinary clouds:
{text} for a line and {} for EOF. An empty line is {""}. A final line without
LF is still returned. CR is preserved, not silently stripped. Prompts are
flushed before subsequent reads. EOF does not close the shared stdin handle.

~~~text
main = IO.write("Name: ")(IO.readLine({
  {} => IO.writeLine("Goodbye.")(IO.done);
  {?name} => IO.write("Hello, ")(IO.writeLine(name)(IO.done));
}));
~~~

The IO names are a bootstrap host protocol, not yet an imported standard module
with generative constructor tags. Text literals use a temporary host string
representation. Neither choice settles the final public data encoding.

## Pure descriptions and injected interpretation

Exfol.Next.IO.prepare constructs an abstract plan without access to a handler.
Syntax traversal, continuation matching and beta reduction have a shared
20-million-step shared budget per pure reduction stage (also used by the
[Exfol-written parser](exfol-parser.md)); transaction search retains its separate
10,000-step bound. Refusal reports unresolved or
unsupported work; it is never a proof of lookup failure. This slice supports
top-level nonrecursive bindings, literal strings/numbers, clouds, precipitation,
associations and application. Continuation patterns support local parameters,
literal equality and empty/singleton clouds. Namespaces, modules, general
constraints, inverse solving and recursion requests await the core.

The runPlan function accepts a handler of requests to responses. NativeIO uses
standard handles and files. The simulator uses an in-memory World with a shared
input text stream, stdout/stderr buffers, a file map and request history. A
browser adapter can supply the same protocol, suspending a read until the user
supplies input; no browser or Sites deployment is included in this change.

Outside explicit transaction scopes, each runtime step requires one determined next program. A cloud itself is not
implicitly precipitated. Ambiguous alternatives are refused before their next
external interaction. Sequential identical writes still execute twice; duplicate
identical alternatives collapse. This narrow interpreter is not a canonical
higher-order equality solver, and may conservatively reject equivalent closures.

File/stream errors and invalid requests stop execution with a nonzero exit status.
Outside an explicit transaction, completed effects are not rolled back.
Inside IO.transaction, file overlays and buffered output are tentative until
commit; see [transaction semantics](#transactions-and-savepoints). Native pipes may block, as ordinary Unix
programs do. There is no persistent checkpoint or crash-recovery guarantee.
Read-text/file operations currently buffer whole inputs; bounded chunk streaming
is a subsequent utility milestone. This is UTF-8 text I/O, not binary cat.

Unavailable annotation handlers are reported as unexecuted on stderr. Annotations
do not alter execution. This runner is not an assertion runner and
does not certify example checks; general annotation/evaluator integration remains
outstanding.

## Validation and next driver milestones

Process tests cover pipe input/output, Unicode, EOF, interactive prompt flushing,
stderr, native file replacement/append/read, file errors, repeated stdin reads,
and parsing without performing writes. A real pseudo-terminal session additionally
checked the greeting example. Pure tests exercise the same request sequences and
in-memory files, multiplicity and handler-response validation.

The console driver now supports file snapshots, nested savepoints, rollback and
one-file commit for [ordinary Exfol transaction examples](../examples/next/io/transactions/fallback.exfol). Remaining work
includes richer explicit branch policies, simulated interactive input, conflict
detection, bounded streaming, and explicit execution of all tasks in a cloud.
Utility tests can grow through cat, echo and tee-style programs, then more
transactional applications.

A minimal Linux ps could read procfs process information, but also needs directory
enumeration and handling for processes disappearing or becoming inaccessible.
It does not require arbitrary system-call access merely to read basic process
information. Keep it optional until those facilities are useful; cat/tee provide
earlier tests. See the [Linux procfs documentation](https://www.kernel.org/doc/html/v6.16/filesystems/proc.html).

## Nominal module protocol

The preferred driver is `next-run --standard-io FILE`. It loads the packaged
`library/next/io.exfol` dependency catalogue, evaluates it once using injected
cryptographic freshness, and explicitly registers its exported tag identities.
An application still imports `Standard.IO` inside its module; no IO alias is
injected. The adapted examples under `examples/next/io/` use this path.

Request constructors are ordinary Exfol relations over fresh module-owned tags.
The driver recognizes those symbols, never member spelling or string labels.
The nominal driver rejects legacy named operation objects. `next-run FILE`
without the flag remains the explicitly selected bootstrap compatibility driver
for unmigrated fixtures.

Fresh allocation is injectable and duplicate candidates fail without retries.
Loading the module allocates tags but performs no external I/O. Preparation and
pure request inspection do not run handlers. Native, simulated and transaction
handlers interpret the same request data. Named tags reconstruct through bindings
in the extraction scope when using `Probe.probeWith`; raw UUID literals and
replacement `new` expressions are not emitted.

Current limits: allocation inside later I/O continuations is refused because the
resumed driver does not yet retain an allocator/seen-set; generative imports and
logical export contexts are unsupported; direct `Data.source` lacks the named
extraction context available to Probe. Unknown tags and refused computations are
not failed transaction branches. These limits are not full effect-system parity.

## Transactions and savepoints

`IO.transaction(cloud)(next)` selects a bounded depth-first branch policy. It
tries alternatives until one succeeds. Cloud order is not a portable priority
contract: when several histories succeed, either may be selected. `IO.fail` or
a continuation with no outputs rejects a branch. Unsupported work, missing-file
errors and budget exhaustion are errors/refusals, not reasons to choose fallback.
`IO.done` completes a candidate; the outer transaction commits before `next` runs.

Nested transactions are savepoints, not external commits. Their writes merge
tentatively into their parent. Later failure can revisit an earlier nested choice;
failed children restore their parent's tentative state rather than the live file.
Search has a shared 10,000-step bound. Immutable file overlays and buffered output
journals retain tentative effects, and first file reads are cached across sibling
attempts. Subsequent reads see the current branch's writes. Only a selected outer
history reaches the external commit handler.

The [transaction examples](../examples/next/io/transactions/fallback.exfol) use
ordinary exact string matches to reject tentative results. Companion examples
cover [nested backtracking](../examples/next/io/transactions/nested.exfol),
[parent overlays](../examples/next/io/transactions/parent-savepoint.exfol) and
[all-failed alternatives](../examples/next/io/transactions/all-fail.exfol).
Supply a disposable file path on stdin without a newline; initialize its contents
to `original` for the fallback example. `next-transaction-tests` checks simulated
and native execution, cached reads, rollback, commit refusal and plan reconstruction.

A commit permits one file plus buffered stdout/stderr. The native handler writes
a sibling temporary file, copies basic permissions, closes it and replaces the
target pathname. Output follows successful replacement. Ordinary errors clean
up temporary files; commit failure stops the following program.

Limits:

- No locking, conflict detection or cross-file atomic snapshot. External changes
  since a cached read may be overwritten; assume one cooperating writer.
- Pathname replacement changes file identity; symlinks/hardlinks do not retain
  ordinary in-place-update behavior.
- No fsync/crash-durability guarantee. Console failure after replacement cannot
  undo the file change.
- Live terminal/stream reads inside transactions are refused. Read input first.
- Transactional append requires a readable snapshot or earlier tentative write;
  nontransactional append retains create-if-missing behavior.

# Terminal I/O prototype

The next iteration has an explicit request driver alongside its frontend. This
is a small interpreter for constructing and running I/O descriptions, not the
general family solver. Its transactional XML extension is described in the\n[XML editor guide](xml-editor.md). The protocol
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
20-million-step shared budget per pure reduction stage (also used by the\n[Exfol-written parser](exfol-parser.md)); transaction search retains its separate\n10,000-step bound. Refusal reports unresolved or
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
Outside an explicit transaction, completed effects are not rolled back.\nInside IO.transaction, file overlays and buffered output are tentative until\ncommit; see [transaction semantics](xml-editor.md#exfol-editing-and-transaction-descriptions). Native pipes may block, as ordinary Unix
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
one-file commit for the [XML editing experiment](xml-editor.md). Remaining work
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
for unmigrated fixtures and the legacy XML harness.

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

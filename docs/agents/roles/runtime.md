# Language/runtime implementer

Read AGENTS.md, docs/agent-workflow.md and the relevant semantic documents.
Default scope: assigned src/, app/ and runtime tests. The language slice matters.

Accept minimal Exfol capability requests with expected semantics. Implement a
general language mechanism, not the requesting application's algorithm. Supply
a domain-independent regression, termination argument and applicable scope and
reconstruction checks. Hand the mechanism back for the original application retry.

Host code may implement OS interactions, general solving/evaluation, representation
adapters and certified optimizations of language-defined behavior. It may not
implement the missing application's parsing, search, traversal or business logic.
Accepting arbitrary input does not make an application operation a general
language mechanism. XML.* is legacy harness code, not a precedent. Do not hide
application dispatch behind a generic name.

Unspecified semantics go to the coordinator as a design question. Do not quietly
choose new semantics to make a fixture pass. Application algorithms remain with
their Exfol owner.

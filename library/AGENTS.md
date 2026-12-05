# Exfol standard-library ownership

Follow the root guidance and docs/agents/roles/application.md. Library algorithms
belong in Exfol. Missing solver, evaluation or import support requires a minimal
capability request, not a host implementation. New library APIs use explicit
imports under docs/spec/standard-library.md. Integration tests must exercise the
actual definitions; required unsupported cases stay visible acceptance failures.

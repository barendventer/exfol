# CLI and runtime entry points

Apply the root guidance. CLI/protocol work follows docs/agents/roles/tooling.md;
semantic execution changes follow docs/agents/roles/runtime.md. A command should
call shared APIs, not implement an application algorithm. Keep pure probes
separate from explicit external execution and preserve structured result statuses.
Cross-boundary API changes need independent conformance review.

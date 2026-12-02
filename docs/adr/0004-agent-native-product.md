# 0004. Agent-native product: agents are principals

- Status: Accepted (2026-12-02)

## Context
Customers increasingly delegate PM and engineering work to AI agents. pm-hub's
differentiator is that agents (customers' own, and our built-in Claude agents)
operate the product as well as people do.

## Decision
- Every user capability gets an API path, and the MCP server exposes the same
  operations as tools. Story template field: "Agent/API surface".
- Agents authenticate as a **principal**: either a user's delegated token or a
  workspace-scoped agent identity with a role. They never use the service role,
  so RLS applies to them exactly as to humans.
- All agent actions are attributed (actor = agent, on behalf of user) in the
  activity and audit logs, and bulk or destructive actions require human confirmation.
- Built-in agents run server-side with the Claude API, one workspace per request,
  treating tenant content as untrusted input (prompt-injection defense).
- Each AI feature ships with evals in `evals/`.

## Consequences
- Positive: a clear product wedge; one authorization model; agents can't escalate
  privileges beyond their principal.
- Negative: API and MCP design is on the critical path for every feature. Phase 2
  must deliver tokens, agent principals, and the audit log before built-in agents ship.

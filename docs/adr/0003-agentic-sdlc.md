# 0003. Agentic SDLC with a gated Claude agent team

- Status: Accepted (2026-12-02)

## Context
We want AI agents to do most product and engineering work while keeping
enterprise-grade quality, security, and traceability.

## Decision
Use Claude Code with versioned agents, skills, and hooks in `.claude/`:
- 12 role agents with least-privilege tools and role-appropriate models
  (see `docs/sdlc/README.md`).
- Orchestration as skills in the main session (`/discover`, `/ship`, `/triage`,
  `/adr`), because subagents cannot spawn subagents.
- Spec files as durable shared state between agents.
- Separation of duties: read-only reviewers with veto, and QA restricted to tests.
- Hooks enforce traceability (issue-referenced commits), immutable migrations, no
  secrets, no pushes to main, and no production actions. CI and an independent
  Claude PR review re-check everything. Humans approve specs, open and merge PRs,
  and deploy.

## Alternatives
- **Single generalist agent:** simpler, but no separation of duties, and context
  drifts on large tasks.
- **Orchestrator as a subagent:** not possible, because subagents cannot delegate.

## Consequences
- Positive: repeatable, auditable delivery; quality gates that don't depend on
  any one agent behaving well; the process improves through PRs.
- Negative: more tokens per change than a single agent. We accept that cost for
  quality and revisit routing (e.g. Sonnet reviewers for low-risk changes) with data.

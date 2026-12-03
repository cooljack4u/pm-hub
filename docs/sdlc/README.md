# Agentic SDLC

pm-hub is built by a team of specialized Claude agents working through a gated
pipeline. Humans set direction and own the gates; agents do the work and
produce evidence at every stage.

## Principles
1. **Spec-driven.** No code without an approved spec whose acceptance criteria
   map to tests. The spec (`specs/<issue>-<slug>.md`) is the shared state between
   agents, so a context reset loses nothing.
2. **Separation of duties.** The agent that writes code never approves it.
   Reviewers are read-only. QA may edit tests only.
3. **Least privilege.** Each agent has only the tools its role needs (see the
   `tools:` field in `.claude/agents/*.md`).
4. **Fresh context per task.** Every delegation starts a new subagent with an
   explicit objective, files, boundaries, verification command, and report format.
5. **Model routing by job.** Opus for judgment (product, architecture, AI,
   security, review), Sonnet for implementation and QA, Haiku for read-only
   exploration.
6. **Guardrails are code, not advice.** Hooks block unsafe actions; CI re-checks
   everything; branch protection makes humans the merge gate.
7. **Traceability.** Idea → PRD → epic → story → spec → commits (`#n`) → PR →
   release notes.

## The team
| Agent | Model | Writes | Role |
|---|---|---|---|
| product-manager | opus | `docs/product/`, GitHub issues | Discovery, PRDs, stories with ACs, triage |
| architect | opus | `specs/`, `docs/adr/`, `docs/architecture/` | Specs, data model, API/MCP contracts, ADRs |
| ux-designer | sonnet | `docs/design/`, `specs/` | Flows, states, accessibility, design system |
| researcher | haiku | nothing | Maps code and patterns before spec and build |
| database-engineer | sonnet | `supabase/` | Migrations, RLS, SQL tests (sole migration owner) |
| backend-engineer | sonnet | `src/` | Server actions, API, domain logic |
| ai-engineer | opus | `src/`, `evals/` | Claude features, MCP server, prompts, evals |
| frontend-engineer | sonnet | `src/` | UI from spec and UX |
| qa-engineer | sonnet | tests only | Proves each AC; runs all suites |
| security-reviewer | opus | nothing | Tenant isolation, authZ, AI safety; can veto |
| code-reviewer | opus | nothing | Spec compliance and quality; can veto |
| release-manager | sonnet | `CHANGELOG.md`, PR | PR prep, release notes; no merges or deploys |

The **orchestrator** is the main Claude Code session running a skill (`/ship`,
`/discover`, `/triage`, `/adr`). Subagents cannot spawn subagents, so
orchestration always lives in the main session.

## Pipeline
```
 idea ──/discover──► PRD ─► epic + stories (GitHub)            🚦 human approves backlog
 story ──/ship──► researcher ─► architect (+ux) ─► spec        🚦 GATE 1: human approves spec
        ─► database → backend/ai → frontend (commit per task)
        ─► qa-engineer ─► security-reviewer ─► code-reviewer   (≤3 repair loops each)
        ─► release-manager ─► branch pushed                    🚦 GATE 2: human opens/approves PR
        ─► CI (lint, types, unit, db/RLS, build) + Claude PR review
        ─► human merges ─► human-approved deploy and migration
```

## Definition of Ready (story)
User story, binary ACs, tenancy and permissions section, agent/API section, out
of scope, test notes, size ≤ 2 days, dependencies identified.

## Definition of Done
- Every AC mapped to a passing automated test (recorded in the spec).
- `npm run verify` green locally and in CI.
- Security APPROVE (when required) and code-review APPROVE in the spec's gate log.
- Docs updated (API, ADR if any, CHANGELOG).
- PR links the issue; a human merged it.

## Guardrails (enforced)
| Rule | Enforced by |
|---|---|
| Commits reference an issue (`#n`) | `.claude/hooks/guard-bash.sh` |
| No push to `main`, no force push, no `--no-verify` | `guard-bash.sh` + branch protection |
| No production DB commands or deploys by agents | `guard-bash.sh` |
| Committed migrations are immutable | `.claude/hooks/guard-files.sh` |
| Agents never write `.env*` (except `.env.example`) | `guard-files.sh` + settings deny |
| Lint, types, unit, RLS, build green before merge | `.github/workflows/ci.yml` |
| Independent AI review when a PR opens (re-run with `@claude review`) | `.github/workflows/claude-review.yml` |

## Escalate to a human immediately when
ACs are ambiguous; the change touches RLS/auth/billing/AI permissions beyond the
approved spec; a gate fails 3 times; scope exceeds the story; or any action would
be visible outside the repo (issues, PRs, comments) without prior approval.

## Improving the system
Agent definitions, skills, and hooks are versioned with the code. When an agent
repeatedly over- or under-invests effort, or a gate catches the same class of
bug twice, change the agent file or add a hook or test. Record the change in the
PR description under "Process change".

## Enabling Claude in GitHub Actions
`.github/workflows/claude-review.yml` reviews a PR once, when it is opened or marked ready
(not on every push; comment `@claude review` for a re-review), and
`.github/workflows/claude.yml` answers `@claude` mentions from owners and collaborators.
Both need ONE repository secret (Settings → Secrets and variables → Actions):

| Secret | Billing | How to get it |
|---|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | Your Claude Pro/Max plan | Run `claude setup-token` locally and copy the token |
| `ANTHROPIC_API_KEY` | API usage | console.anthropic.com → API keys |

The Claude GitHub App (https://github.com/apps/claude) must also be installed on the repo
(`/install-github-app` in a local Claude Code session does both steps). With no secret set,
the jobs pass with a "Claude skipped" notice rather than failing.

# pm-hub: product vision

## One line
An **AI-agent-first** system of record from customer insight to shipped software:
agents do the work alongside people, and people stay in control.

## Problem
Product teams stitch together Productboard (insights and roadmap), Jira or Linear
(execution), spreadsheets or MS Project (programs, dependencies, dates), and
status decks. Context is lost at every hop. Nobody can answer "why are we
building this, and when will it land?" without a meeting. AI agents increasingly
do the work, but these tools were built for humans clicking UIs, with AI bolted on.

## Organizing principle: agent-first
Agent-first is not one pillar among several. It is how every capability is designed.
1. **Agents are first-class workspace members.** A workspace can add agents, built-in
   or customer-connected, as members with a role. Agents can be assigned issues,
   mentioned, own tasks, and appear in activity like people. Every agent is a
   principal acting under RLS, never the service role. Every agent action records
   the agent and the human it acts on behalf of.
2. **API/MCP first, UI second.** Every capability is a validated operation exposed to
   agents first. The web UI, Slack, and other surfaces are clients of the same
   operations. A story is not done until its agent surface works.
3. **Agents in every workflow by default.** "Write with agent" and "Review with agent"
   are the default path on every artifact. Default flows include triage of new bugs,
   story breakdown of epics, and suggested next actions.
4. **Human-in-the-loop by design.** Autonomy is configurable per agent and action:
   suggest only → act with approval → act autonomously within limits. An approvals
   inbox collects pending actions. Bulk, destructive, and privilege-changing actions
   always need human approval. Everything is reversible and auditable.
5. **Event-driven agents.** Agents are triggered by events (issue created, state
   changed, feedback received, cycle ending) and schedules, under workspace limits
   and usage metering. Custom, user-defined agents come later; the event and approval
   foundation comes first.
6. **Agent-readable context.** Structured fields, templates, specs, and clear
   acceptance criteria are product features, because they make agents effective.

## Personas
| Persona | Needs |
|---|---|
| **AI agent** (first-class: built-in, customer-connected, or the user's assistant acting for them) | Machine-readable API/MCP, a principal with a role, scoped permissions, structured context, clear approval rules, an audit trail |
| **Product manager** | Capture feedback, link it to features, prioritize, build a roadmap, write specs, with agents drafting and reviewing |
| **Engineer** | Fast issue tracking, cycles, clear specs, Git integration, agents handling routine updates |
| **Eng / program manager** | Cross-team programs, dependencies, critical path, capacity, dates, agent-written status |
| **Executive** | Portfolio health, goals → initiatives → delivery, no status meetings |
| **Workspace admin** | Roles for people and agents, autonomy policies, approvals, usage limits, SSO, audit logs, data residency, billing |

## Domain pillars (each built agent-first)
1. **Insight → roadmap (Productboard).** Feedback inbox, features linked to
   evidence, impact/effort scoring, roadmap views, objectives.
2. **Execution (Linear/Jira).** Projects, issues (epic → story → subtask),
   workflows, cycles, board/list, fast.
3. **Programs and scheduling (MS Project).** Programs spanning projects,
   dependencies (FS/SS/FF/SF with lag), Gantt, critical path, milestones,
   capacity, baselines.
4. **Lifecycle assistants.** An assistant for every phase and artifact (idea, PRD, epic,
   story, bug, spec, triage, cycle plan, status report, release notes, retro), each with
   versioned instructions, workspace guidelines, same-workspace examples, schemas, and evals.
5. **Enterprise-ready multi-tenancy.** Hard tenant isolation (RLS) for people and agents
   alike, roles, SSO and SCIM, audit log, data export, plan limits.

## Phased roadmap
| Phase | Scope |
|---|---|
| **0: Foundation** ✅ | Repo, agentic SDLC, core schema with RLS and tests |
| **1: Agent-first Execution MVP** | Auth, workspaces and invites, projects, issues (list/board/detail), comments, activity, cycles, labels, search. **Plus the agent platform:** agent principals as members, personal and agent tokens, OAuth MCP connector (Claude), attribution and audit, approvals inbox and autonomy policies, domain events and agent triggers, revert, mentions, structured templates, and the assistant platform core with story and bug assistants (write/review). Delivered in two milestones: **M1** a human and a Claude agent (personal token + MCP) go sign in → workspace → project → issues; **M2** the Claude.ai OAuth connector. Cut to make room: command palette, keyboard shortcuts, filters UI, and project edit UI move to 1.5; bulk agent updates, triage and breakdown flows move to Phase 2. See `prd/execution-mvp.md`, `prd/integrations.md` (Part A), `prd/ai-assistants.md`. |
| **1.5: Execution polish** | Command palette, keyboard shortcuts, filters UI, project edit UI, saved views |
| **2: Chat and agent expansion** | Chat-integration core + Slack; public REST API; push webhooks to customer agents; bulk agent updates; more assistants (bug triage, epic breakdown, epic writer, AC/test cases, spec, cycle planning, release notes, retro); suggested next actions |
| **3: Programs and scheduling** | Programs, dependencies UI, Gantt, critical path, milestones, roadmap timeline; status report assistant |
| **4: Product discovery** | Feedback inbox and integrations, features, scoring, roadmap; feedback and PRD assistants |
| **5: Enterprise** | Organizations above workspaces, SSO/SAML, SCIM, audit export, billing and plans, data residency; custom user-defined agents |
| **Later** | Additional chat platforms as adapters (Microsoft Teams, Zoom Team Chat and meetings, Google Chat) |

## Non-goals (for now)
Time tracking and invoicing, a document wiki, a native mobile app, on-prem
deployment, and fine-tuning models on customer data.

## Success metrics
Weekly active workspaces; issues created per active user; **share of issues created
or updated by agents**; **assistant draft acceptance rate**; **approval turnaround
time**; **agent action error and revert rate**; time from feedback to linked feature;
cycle completion rate; zero cross-tenant incidents.

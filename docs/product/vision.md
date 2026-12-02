# pm-hub: product vision

## One line
One system of record from customer insight to shipped software, operated
equally well by people and by AI agents.

## Problem
Product teams stitch together Productboard (insights and roadmap), Jira or Linear
(execution), spreadsheets or MS Project (programs, dependencies, dates), and
status decks. Context is lost at every hop. Nobody can answer "why are we
building this, and when will it land?" without a meeting. AI agents increasingly
do the work, but these tools were built for humans clicking UIs.

## Personas
| Persona | Needs |
|---|---|
| **Product manager** | Capture feedback, link it to features, prioritize, build a roadmap, write specs |
| **Engineer** | Fast keyboard-first issue tracking, cycles, clear specs, Git integration |
| **Eng / program manager** | Cross-team programs, dependencies, critical path, capacity, dates |
| **Executive** | Portfolio health, goals → initiatives → delivery, no status meetings |
| **AI agent** (first-class) | Machine-readable API/MCP, scoped permissions, structured specs, audit trail |
| **Workspace admin** | SSO, roles, audit logs, data residency, billing |

## Pillars
1. **Insight → roadmap (Productboard).** Feedback inbox, features linked to
   evidence, impact/effort scoring, roadmap views, objectives.
2. **Execution (Linear/Jira).** Projects, issues (epic → story → subtask),
   workflows, cycles, board/list, keyboard-first, fast.
3. **Programs and scheduling (MS Project).** Programs spanning projects,
   dependencies (FS/SS/FF/SF with lag), Gantt, critical path, milestones,
   capacity, baselines.
4. **Agent-native.** Everything in the UI is available through the API and MCP
   server. Built-in Claude agents draft PRDs from feedback, break epics into
   stories, triage bugs, plan cycles, and write status reports, always
   attributed, reviewable, and undoable.
5. **Enterprise-ready multi-tenancy.** Hard tenant isolation (RLS), roles, SSO and
   SCIM, audit log, data export, plan limits.

## Phased roadmap
| Phase | Scope |
|---|---|
| **0: Foundation** ✅ | Repo, agentic SDLC, core schema with RLS and tests |
| **1: Execution MVP** | Auth, workspaces and invites, projects, issues (list/board/detail), workflows, comments, cycles, labels, search, keyboard nav |
| **2: Agent platform** | API tokens (user and agent principals), REST API, MCP server, audit log, built-in agents v1 (triage, story breakdown) |
| **3: Programs and scheduling** | Programs, dependencies UI, Gantt, critical path, milestones, roadmap timeline |
| **4: Product discovery** | Feedback inbox and integrations, features, scoring, roadmap, PRD agent |
| **5: Enterprise** | Organizations above workspaces, SSO/SAML, SCIM, audit export, billing and plans, data residency |

## Non-goals (for now)
Time tracking and invoicing, a document wiki, a native mobile app, and on-prem deployment.

## Success metrics
Weekly active workspaces; issues created per active user; share of actions
performed by agents; time from feedback to linked feature; cycle completion
rate; zero cross-tenant incidents.

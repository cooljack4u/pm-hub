# PRD: Phase 1 Agent-first Execution MVP

- Status: Revised after architect feasibility review (verdict: FEASIBLE WITH CHANGES), 2026-12-02. Awaiting human approval of the backlog.
- Owner: product-manager
- Date: 2026-12-02
- Vision: organizing principle **agent-first**; domain pillar 2 (Execution); pillar 5 (multi-tenancy) as a constraint
- Builds on: `supabase/migrations/20261202000000_core_schema.sql` (tested; do not redesign) and GitHub issue **#3** (RLS and integrity hardening, in progress via `/ship`)
- Companion PRDs in the same release: `integrations.md` Part A (agent access and the Claude connector), `ai-assistants.md` (assistant platform core and story/bug assistants). `integrations.md` Part B (chat core + Slack) is Release 2.

## 1. Problem
pm-hub is an AI-agent-first system. Phase 1 must let a person **and an agent** sign in, work in a
workspace, and create and move issues, with agents as accountable members under the same rules as
people. Today the repo has a tested multi-tenant schema but no way for anyone to use it.

We have no customer research yet. Statements about user needs are **assumptions** derived from the
vision's personas until validated with design partners.

## 2. Personas
| Persona | What they need from Phase 1 |
|---|---|
| AI agent (built-in, customer-connected, or the user's assistant) | A principal with a role, credentials, every operation available via MCP, structured context, clear approval rules, attribution |
| Engineer | Fast list and board, clear issue detail, agents doing routine updates |
| Product manager | Create and shape issues with "Write/Review with agent", labels, cycles, parent/child |
| Eng / program manager | Cycles, estimates, dates, search (programs UI is Phase 3) |
| Workspace admin | Create a workspace, invite people, add agents with roles, set autonomy, approve actions, revoke access |

## 3. Jobs to be done
1. When I start, I want to sign up and create a workspace in minutes, and connect an agent to it right away.
2. When my team joins, I want to invite people and add agents with the right roles.
3. When work arrives, I (or an agent) want to capture an issue in seconds, in a structured template agents can read.
4. When I plan a sprint, I want issues in a cycle with visible progress.
5. When I work an issue, I want to change state, assignee, priority quickly, or assign it to an agent.
6. When an agent wants to do something risky (bulk, destructive, privilege), I want to approve it first, and undo what an agent did.
7. When something happens (bug filed, state changed), I want the right agent to react within the limits I set.
8. When I return to an issue, I want comments and a full history of who did what, person or agent, and on whose behalf.

## 4. Success metrics
Targets are **proposals** (no baselines).
| Metric | Proposed target (assumption) |
|---|---|
| Share of issues created or updated by agents (actor = agent, or via an agent client) | Track from day 1; aspiration > 30% by end of first quarter after launch |
| Assistant draft acceptance rate | > 50% after 60 days (see `ai-assistants.md`) |
| Approval turnaround (median time from proposal to decision) | < 4 business hours |
| Agent action error rate (service errors / agent calls) and revert rate (reverted agent actions / agent actions) | Track; revert rate < 5% |
| Time from sign-up to first issue created (median), human or agent | < 3 minutes |
| Share of new workspaces that connect at least one agent within 7 days | Track |
| p95 issue list load for a 1,000-issue project | < 1.0 s server render |
| Agent surface parity: MVP operations exposed via MCP with a passing parity test | 100% (Definition of Done) |
| Cross-tenant incidents (people or agents) | 0 (hard requirement) |

## 5. Scope
**Execution (human UI and agent surface for each):**
- Authentication with Supabase Auth (email/password, magic link, password reset); session refresh via `proxy.ts`.
- Workspace creation and onboarding (humans only in the MVP); switcher.
- Invitations (organization-free, per workspace) with roles; member roster, role change, removal, leave.
- Projects (create with key, lead, optional existing program; list).
- Issues: create; list; board with drag between states and reorder; detail with editable title,
  description, type, state, priority, assignee (people or agents), estimate, parent, cycle, dates, labels.
- Comments; @mentions of people and agents; complete activity history with machine-readable references.
- Cycles; labels; search.
- Structured issue templates per type (agent-readable context).

**Agent platform:**
- Shared, validated service layer with an operation registry; every op flagged for agent exposure and approval class.
- Server-side principal model: opaque hashed credentials, server-minted short-lived JWTs with principal claims, claim-aware RLS helpers.
- Agent principals as workspace members with roles; agent member credentials.
- Personal API tokens and the MCP endpoint (M1); the OAuth-based Claude.ai connector (M2).
- Attribution of every agent action: actor, on-behalf-of human, client, credential, approval (written by the database).
- Approvals (table, gate, executor) and inbox; autonomy policies; revert of agent field changes.
- Domain events outbox (written by triggers), dispatcher, scheduled events, and agent triggers; customers' agents poll `list_events`.
- Assistant platform core with "Write with agent" / "Review with agent" for stories and bugs.

## 6. Cut, deferred, or dropped
| Item | Decision |
|---|---|
| MVP-10 RLS hardening | **Replaced by GitHub issue #3** (filed; in progress). #3 must merge before MVP-11, MVP-29a, and INT-01a. |
| MVP-17 Edit project details | **Deferred to Phase 1.5** |
| MVP-25 Filters on list and board | **Deferred to Phase 1.5** (agents filter via `list_issues`/`search_issues`) |
| MVP-27 Command palette | **Deferred to Phase 1.5** |
| MVP-28 Keyboard shortcuts and help overlay | **Deferred to Phase 1.5** |
| MVP-04 AC6: agent creates a workspace | **Dropped from the MVP** (open question 5) |
| MVP-34 AC3: "Revert all" for a bulk action | **Deferred to Phase 2** |
| INT-11 `bulk_update_issues`, AI-11 triage flow, AI-12 epic breakdown | **Deferred to Phase 2** |
| INT-30 "Ask pm-hub" in chat | **Dropped from Release 2** (revisit later) |
| Chat core + Slack | Release 2 |
| Microsoft Teams, Zoom (Team Chat and meetings), Google Chat | Deferred (later phase) |
The original scope said "keyboard-first navigation". Deferring the palette and shortcuts trades UI polish for agent capability, which follows the agent-first instruction. The human should confirm it (open question 1).

## 7. Out of scope (Phase 1)
- Programs UI, dependencies UI, Gantt, milestones (Phase 3). Agents can link dependencies via INT-09.
- Editing workflow states; realtime live updates; attachments; rich-text editor (Markdown, safely rendered).
- Issue deletion and moving issues between projects; project key changes; project edit UI (Phase 1.5).
- SSO/SAML, SCIM, organizations, billing (Phase 5). Public REST API (Phase 2; MCP is the Phase 1 agent surface).
- Push delivery of events to customer agents (webhooks, Phase 2); custom user-defined agents (Phase 5).

## 8. Agent-first rules for every story in this PRD
1. **Definition of Done includes the agent surface.** Each story names its MCP tool(s), backed by registry
   op(s), and includes a parity AC: the tool produces the same result and DB state as the UI path, and
   is refused for read-only scopes and viewer roles. INT-06a exposes tools generically from the registry.
2. **Credentials never become Supabase JWTs in clients.** Personal tokens, agent credentials, and OAuth
   tokens are opaque, ≥256-bit, and stored hashed. They are resolved through `resolve_credential(secret)`
   (SECURITY DEFINER, no service role). The server then mints a short-lived JWT carrying principal claims
   (principal, on_behalf_of, workspace pin, scope, via, credential id, approval id). That JWT never leaves
   the server. RLS denies a token issued to an OAuth client that pm-hub did not mint.
3. **Roles apply to agents, enforced in the database.** Permission helpers are claim-aware: the workspace pin,
   the write scope, and **agent role ∩ the delegating human's role**. Wherever a story says
   owner/admin/member/viewer, agent members with that role get the same rights, never more than their human.
4. **Approval gating applies to every non-web credential.** For agent members, personal tokens, and OAuth
   grants, ops of class `bulk`, `destructive`, or `privilege` create a pending approval. This includes Claude
   acting through a user's own grant, which *is* that user. Until the approvals stories land (MVP-31a..c),
   those ops refuse non-web credentials with `approval_unavailable`. **Deciding approvals, accepting
   invitations, and managing credentials require an interactive web session**, and the RPC checks this.
   Being "not an agent" is not enough.
5. **Invariants live in the database, not the service layer**, because humans can write through PostgREST.
   These are: the assignee, lead, and reporter must be members (#3); activity rows; attribution columns; and
   domain events (written by triggers). The service layer adds validation, consistent errors, and ergonomics only.
6. **Attribution.** Every write records actor, on-behalf-of, via, credential, and approval from JWT claims (INT-01a).

## 9. Dependencies
- GitHub issue **#3** (RLS and integrity hardening) must merge before MVP-11, MVP-29a, and INT-01a.
- Supabase project with Auth email templates and SMTP (ops, human-owned); hosting decision (open question 9).
- New dependencies to approve: MCP SDK, Anthropic SDK, `jose` (open question 8).
- **ADRs (architect writes; must be accepted before the listed stories start):**
  | ADR | Topic | Before |
  |---|---|---|
  | 0005 | Principal model, claim-aware RLS, token custody | INT-01a, MVP-29a, INT-12 |
  | 0006 | Operation registry and approval classes | MVP-03 |
  | 0007 | MCP server | INT-06a |
  | 0008 | OAuth authorization server: adopt vs build | after INT-00 spike, before INT-03 |
  | 0009 | Approvals execution | MVP-31a, MVP-33 |
  | 0010 | Activity/audit with ids and revert | MVP-24, MVP-34 |
  | 0011 | Outbox, dispatcher, scheduler, hosting | MVP-35a |
  | 0012 | Claude API usage, assistant runtime, eval harness | AI-01, AI-09 |
  | 0013 | Invitation delivery and Auth Admin service-role exception | MVP-11, MVP-29b |
  | 0014 | Secrets encryption | INT-16b |
  | 0015 | Chat core contract | INT-15a |
- database-engineer owns all migrations (INT-01a, MVP-11, 24, 26, 29a, 31a, 33, 35a, 37, 38, INT-12, and others as specs require).

## 10. Risks
| Risk | Mitigation |
|---|---|
| Supabase exposes PostgREST directly, so RLS (not the service layer) is the real boundary, for every principal. | #3; rule 5 (invariants in DB); MVP-29a re-runs the RLS suite as an agent principal. |
| Cross-tenant UPDATE re-pointing and a confirmed viewer→admin escalation in the current schema. | GitHub issue #3 (in progress); blocks MVP-11, MVP-29a, INT-01a. |
| The JWT-minting key equals the power to impersonate any user. | ADR 0005; one minting module plus a lint rule (INT-01b); JWTs never leave the server; security review. |
| Narrow service-role exceptions (Auth Admin API to create agent users; possibly invitation delivery) widen the blast radius. | ADR 0013; single allow-listed modules; lint; human approval (open question 8). |
| An agent acting on behalf of a human exceeds either party's permissions. | Claim-aware helpers enforce role ∩ role in the DB (INT-01a, MVP-29a), with tests. |
| Approval spoofing or payload swap. | Web-session check in `decide_approval`; canonical input hash; executor re-validates and re-authorizes (MVP-31a..c). |
| Event-triggered agents loop or run away on cost. | Depth guard, rate limits, metering (MVP-36a, INT-06b, AI-03). |
| Issue keys are unique per workspace only. | Key resolution always uses the principal's workspace pin. |
| Stored XSS in Markdown content. | Safe-rendering ACs. |
| MVP size (65 stories across three PRDs). | Milestones M1/M2; parallel tracks; explicit cut list (section 6). |
| Next.js 16 API differences; per-user caching of tenant data. | Read bundled docs; ACs in MVP-01/05. |

## 11. Decisions (consolidated across all three PRDs)
> **Decided 2026-12-04:** the human accepted every recommendation below (1–12). Each *Recommend* line is now the decision.
> Changing one needs a new human decision recorded here.

**Product**
1. Defer the command palette, keyboard shortcuts, filters UI, and project edit UI to Phase 1.5? *Recommend: yes.*
2. Is M1 via a personal token + MCP (Claude Code or the Claude API) acceptable, with the Claude.ai OAuth connector as M2? Keep REST out of Phase 1? *Recommend: yes to both.*
3. Project delete owner/admin only; no issue delete in Phase 1 (cancel instead); project keys immutable; removed members stay as assignees shown as "Former member"? *Recommend: yes to all.*
4. Invitations: send by copy-link plus a transactional email provider behind config, rather than Supabase `inviteUserByEmail` (which needs the service role)? Also remove admins' ability to add existing users directly without an invitation? *Recommend: yes and yes.* **Amended 2026-12-04:** first part accepted; second part rejected. Owners/admins keep adding existing users directly (as built in #3).

**Agents and security**
5. Agent members may hold only member or viewer roles, may not create workspaces in the MVP, and seat counting waits for Phase 5? *Recommend: yes.*
6. Who decides an approval, and when does it expire? *Recommend: the human the agent acted for, if they hold the needed permission, otherwise owners/admins; expiry 72 h.*
7. Should gated actions (bulk, destructive, privilege) need approval even through a user's own delegated token, e.g. Claude acting as the user? *Recommend: yes, for all non-web credentials. The user approves in one click in the web inbox.*
8. Approve the new dependencies (MCP SDK, Anthropic SDK, `jose`) and the narrow service-role exceptions (Auth Admin API to create agent users; invitation delivery only if needed)? *Recommend: approve, limited to single allow-listed modules enforced by lint.*
9. OAuth grants pinned to one workspace with `read` / `read+write` scopes; access token 1 h, refresh 30 days sliding with rotation, personal token max 1 year; viewers may hold read-only tokens? *Recommend: yes.*

**Platform and cost**
10. Hosting: Vercel plus hosted Supabase. Which plan tiers? *Recommend: start on paid tiers (Pro) of both, and confirm in ADR 0011 that the scheduler features we rely on (pg_cron/pg_net or Vercel Cron) exist on those tiers.*
11. May workspace content go to the Claude API by default, or only after admin opt-in? Is zero data retention required? How long do we keep prompts and outputs? *Recommend: assistants off until an admin opts in per workspace; pursue zero-retention terms before GA; keep only metrics and the invocation metadata, not full prompts.*
12. Release 2 Slack defaults: one Slack team per pm-hub workspace; unfurls and notifications off in externally shared channels unless an admin opts in; no dependence on Claude's own Slack app supporting custom connectors (unknown). *Recommend: yes.*

---

## Appendix A: Release backlog (all three PRDs)

### Milestones
- **M1: human and Claude agent end to end.** A human, and a Claude agent (Claude Code or the Claude API using a personal token and MCP), can each go sign in → workspace → project → create and list issues.
  Critical path: **#3 ∥ MVP-01 → MVP-02 ∥ MVP-03 → INT-01a → INT-01b → MVP-04 → MVP-05 → INT-12 (with a minimal token page) → INT-06a → MVP-06 → MVP-07 → MVP-08.**
- **M2: Claude.ai OAuth connector.** INT-00 (spike) → INT-03 → INT-04a → INT-04b → INT-05 → INT-14.
- **After M1, in parallel:**
  - Execution: MVP-14 onward.
  - Assistants: AI-09 ∥ AI-01 → AI-02, AI-03 → AI-06 → AI-07.
  - Agent platform: MVP-29a → 29b → 30; 31a → 31b → 31c → 32 → 33; 35a → 35b → 36a → 36b.
- **Release 2:** chat core + Slack (`integrations.md` Part B).

### A1. M1 (in order)
| # | ID | Title | Size | Pri | Area | Depends on |
|---|---|---|---|---|---|---|
| 0 | #3 | RLS and integrity hardening (existing issue) | n/a | p0 | area:platform | none |
| 1 | MVP-01 | Supabase clients and session refresh via proxy.ts | S | p0 | area:platform | none |
| 2 | MVP-02 | Email/password sign-up, sign-in, sign-out | M | p0 | area:platform | MVP-01 |
| 3 | MVP-03 | Shared domain service layer and operation registry | M | p0 | area:platform | MVP-01 |
| 4 | INT-01a | Claim-aware RLS helpers and attribution columns (DB) | M | p0 | area:platform | #3, MVP-03 |
| 5 | INT-01b | Credential verifier, JWT-minting module, service context (app) | M | p0 | area:platform | INT-01a |
| 6 | MVP-04 | Create a workspace and first-run onboarding | M | p0 | area:execution | MVP-02, MVP-03, INT-01b |
| 7 | MVP-05 | Workspace-scoped app shell, routing, and switcher | M | p0 | area:execution | MVP-04 |
| 8 | INT-12 | Personal API tokens (with minimal token page) | M | p0 | area:agents | INT-01b, MVP-05 |
| 9 | INT-06a | MCP Streamable HTTP endpoint exposing registry ops | M | p0 | area:agents | INT-01b, INT-12 |
| 10 | MVP-06 | Create and list projects | M | p0 | area:execution | MVP-05, INT-06a |
| 11 | MVP-07 | Create an issue | M | p0 | area:execution | MVP-06 |
| 12 | MVP-08 | Project issue list view | M | p0 | area:execution | MVP-07 |

### A2. M2: Claude.ai connector
| ID | Title | Size | Pri | Area | Depends on |
|---|---|---|---|---|---|
| INT-00 | Spike: can Supabase's OAuth 2.1 server serve the connector? (1 day, time-boxed) | S | p0 | area:agents | INT-01b |
| INT-03 | OAuth discovery metadata and client registration | M | p0 | area:agents | INT-00 |
| INT-04a | Authorize endpoint: PKCE, redirect validation, code issuance | M | p0 | area:agents | INT-03 |
| INT-04b | Consent UI: workspace and scope picker, CSRF, frame-ancestors | M | p0 | area:agents | INT-04a, MVP-05 |
| INT-05 | Token, refresh rotation, and revocation (opaque, hashed) | M | p0 | area:agents | INT-04a |
| INT-14 | "Connect Claude" setup page | S | p1 | area:agents | INT-06a |
If the spike says yes, INT-03..05 collapse to configuration, a claims hook, the consent page, and a grants table (sizes shrink; IDs keep).

### A3. Agent platform and agent access (after M1)
| ID | Title | Size | Pri | Area | Depends on |
|---|---|---|---|---|---|
| INT-02 | Attribution badges and attribution fields in MCP output | S | p0 | area:agents | INT-01a, MVP-14 |
| INT-06b | Per-credential rate limiting (Postgres token bucket) | S | p0 | area:agents | INT-06a |
| INT-07 | Key and name resolution in all tools | M | p0 | area:agents | INT-06a, MVP-14 |
| INT-08 | Claude connector core tool set and end-to-end conformance | M | p0 | area:agents | INT-05, INT-07, MVP-21, MVP-23, MVP-26 |
| INT-09 | Dependency service op and `link_dependency` tool | S | p2 | area:agents | INT-06a |
| INT-10 | Prompt-injection defenses and evals | M | p0 | area:agents | INT-07, INT-08, AI-09 |
| INT-13 | Connected agents and tokens admin page | M | p1 | area:agents | INT-05, INT-12, MVP-13, MVP-30 |
| MVP-29a | Agent principals in the database (agents table, profiles.kind, guards) | M | p0 | area:platform | #3, INT-01a |
| MVP-29b | Add agent members: Auth Admin module, roster, assignee badges | M | p0 | area:platform | MVP-29a, MVP-05 |
| MVP-30 | Agent member credentials | M | p0 | area:agents | MVP-29b, INT-06a |
| MVP-31a | Approvals table, state machine, `decide_approval` with web-session check | M | p0 | area:agents | MVP-03, INT-01a |
| MVP-31b | Registry approval gate: canonical input, hash, preview, `approval_required` | M | p0 | area:agents | MVP-31a |
| MVP-31c | Approval executor: re-validate, re-authorize, version checks, exactly-once | M | p0 | area:agents | MVP-31b |
| MVP-32 | Approvals inbox | M | p0 | area:agents | MVP-31c |
| MVP-33 | Autonomy policies per agent and action | M | p1 | area:agents | MVP-31c, MVP-29b |
| MVP-34 | Revert agent field changes | M | p1 | area:agents | MVP-24, INT-02 |
| MVP-35a | Domain events outbox written by triggers | M | p1 | area:platform | #3, MVP-07 |
| MVP-35b | Event dispatcher, delivery/retry, scheduled events | M | p1 | area:platform | MVP-35a |
| MVP-36a | Agent trigger configuration, matching, loop guard, limits | M | p1 | area:agents | MVP-33, MVP-35b, AI-03 |
| MVP-36b | Agent run executor under the agent principal | M | p1 | area:agents | MVP-36a, AI-01 |

### A4. Execution features (after M1)
| ID | Title | Size | Pri | Area | Depends on |
|---|---|---|---|---|---|
| MVP-09 | Magic link sign-in and password reset | M | p1 | area:platform | MVP-02 |
| MVP-11 | Invitations data model and accept RPC | M | p0 | area:platform | #3 |
| MVP-12 | Invite members and accept an invitation | M | p0 | area:execution | MVP-05, MVP-11 |
| MVP-13 | Member roster, role changes, removal, and leaving | M | p1 | area:execution | MVP-05, #3 |
| MVP-14 | Issue detail page with title and description editing | M | p0 | area:execution | MVP-08 |
| MVP-15 | Edit issue properties | M | p0 | area:execution | MVP-14 |
| MVP-16 | Parent issues and sub-issues | S | p1 | area:execution | MVP-15 |
| MVP-18 | Board view with drag between states and reorder | M | p1 | area:execution | MVP-15 |
| MVP-19 | Manage workspace labels | S | p1 | area:execution | MVP-05 |
| MVP-20 | Apply labels to issues | S | p1 | area:execution | MVP-15, MVP-19 |
| MVP-21 | Cycles: create, edit, list, progress | M | p1 | area:execution | MVP-06 |
| MVP-22 | Assign issues to cycles | S | p1 | area:execution | MVP-15, MVP-21 |
| MVP-23 | Comments on issues | M | p1 | area:execution | #3, MVP-14, INT-02 |
| MVP-24 | Complete activity history with ids and attribution | M | p1 | area:execution | MVP-15, MVP-20, MVP-23, INT-01a |
| MVP-26 | Workspace search | M | p1 | area:execution | MVP-14 |
| MVP-37 | Mentions of people and agents | M | p1 | area:execution | MVP-23, MVP-29b, MVP-35a |
| MVP-38 | Structured issue templates per type | M | p1 | area:execution | MVP-14 |

### A5. Assistants
AI-09 ∥ AI-01 → AI-02, AI-03 → AI-06 → AI-07 (p0); AI-04, AI-05, AI-08, AI-10 (p1). See `ai-assistants.md`.

### A6. Deferred (bodies kept; not in the proposed MVP backlog)
| ID | Title | Size | Target | Depends on |
|---|---|---|---|---|
| MVP-17 | Edit project details | S | Phase 1.5 | MVP-06 |
| MVP-25 | Filters on list and board | M | Phase 1.5 | MVP-18, MVP-20, MVP-22 |
| MVP-27 | Command palette | M | Phase 1.5 | MVP-07, MVP-26 |
| MVP-28 | Keyboard shortcuts and help overlay | M | Phase 1.5 | MVP-15, MVP-27 |
| INT-11 | `bulk_update_issues` via approvals | M | Phase 2 | INT-07, MVP-31c |
| AI-11 | Bug triage default flow | M | Phase 2 | AI-08, MVP-33, MVP-36b |
| AI-12 | Epic story breakdown with approval | M | Phase 2 | AI-07, MVP-31c |

### Counts
MVP (M1 + M2 + after M1): **65 stories**: Execution 25, agent platform and access 21, Claude.ai connector 9, assistants 10 (epics in section 12). Release 2 chat: 17. Deferred with bodies: 7. Dropped: MVP-10 (replaced by #3), INT-30.

## 12. Proposed epics
1. **Execution MVP** (25): MVP-01..09, 11..16, 18..24, 26, 37, 38.
2. **Agent platform and agent access** (21): INT-01a, INT-01b, INT-02, INT-06a, INT-06b, INT-07, INT-12, INT-13, MVP-29a, MVP-29b, MVP-30, MVP-31a, MVP-31b, MVP-31c, MVP-32, MVP-33, MVP-34, MVP-35a, MVP-35b, MVP-36a, MVP-36b.
3. **Claude.ai connector** (9; M2 plus connector hardening): INT-00, INT-03, INT-04a, INT-04b, INT-05, INT-08, INT-09, INT-10, INT-14.
4. **Lifecycle assistants v1** (10): AI-01..AI-10.
5. **Chat core + Slack** (17; Release 2): INT-15a, INT-15b, INT-16a, INT-16b, INT-17..INT-29.

Labels on every story: `type:story`, `priority:<pri>`, `<area>`.

---

## Appendix B: Story bodies

### MVP-01: Supabase clients and session refresh via proxy.ts
Size S · p0 · area:platform · Depends on: none · **M1**

## User story
As an engineer building pm-hub, I want typed server, browser, and proxy Supabase clients with automatic session refresh, so that every request runs as the signed-in user under RLS.
## Acceptance criteria
- [ ] AC1: Given required env vars are missing or malformed, When the app starts or a server module loads env, Then it fails fast with an error naming the missing variable (validated with zod).
- [ ] AC2: Given a signed-in user whose access token has expired but whose refresh token is valid, When they request any page, Then `proxy.ts` refreshes the session, writes updated cookies, and the page renders as that user.
- [ ] AC3: Given an unauthenticated visitor, When they request a route under the authenticated app area, Then they are redirected to `/sign-in` with a `next` parameter that only accepts same-origin relative paths.
- [ ] AC4: Given the codebase, When `npm run lint` runs, Then a rule or test fails if the service-role key is referenced outside the allow-listed modules approved by ADR (initially only the Auth Admin module from ADR 0013); JWT minting is restricted to one module by a separate rule (INT-01b).
- [ ] AC5: Given a server component or server action, When it obtains a Supabase client, Then the client is user-scoped (cookie session), and authenticated responses are not shared across users by any cache (Cache Components); a test proves two users never receive each other's cached data.
- [ ] AC6 (agent): Given a request to the MCP or API routes carrying a bearer token and no cookie, When `proxy.ts` runs, Then it is not redirected to sign-in and the handler returns a JSON 401/403 rather than HTML.
## Tenancy & permissions
No tenant data is introduced. Establishes that all request paths use the user-scoped client so RLS applies. The service role must not be reachable from request code.
## Agent/API surface
Session plumbing for browsers; the same client-factory contract produces delegated principal sessions for agents (INT-01b), so agent and human requests share one user-scoped data path.
## Out of scope
Sign-in UI (MVP-02), credentials and OAuth for agents (INT-01a..INT-05, INT-12).
## Test notes
Expired access token plus valid refresh; revoked refresh token (must land on sign-in, not loop); open-redirect attempts in `next` (`//evil.com`, `https://evil.com`, `/\evil.com`); static assets and auth callback routes excluded from proxy matcher.

### MVP-02: Email/password sign-up, sign-in, sign-out
Size M · p0 · area:platform · Depends on: MVP-01 · **M1**

## User story
As a new user, I want to sign up and sign in with email and password, so that I can access my workspaces.
## Acceptance criteria
- [ ] AC1: Given a valid email and a password meeting the policy (min 8 chars, assumption), When I sign up, Then an account is created, a `profiles` row exists with a default display name, and I see "check your email to confirm" if confirmation is enabled.
- [ ] AC2: Given a confirmed account, When I sign in with correct credentials, Then I land on my last-used workspace, or onboarding (MVP-04) if I have none.
- [ ] AC3: Given wrong credentials or an unknown email, When I sign in, Then I see the same generic error message in both cases (no account enumeration).
- [ ] AC4: Given I am signed in, When I sign out, Then the session cookies are cleared and visiting an authenticated route redirects to sign-in.
- [ ] AC5: Given repeated failed sign-ins, When the Supabase rate limit is hit, Then the UI shows a "too many attempts" message rather than a generic failure.
- [ ] AC6: Given forms on these pages, When used with keyboard only, Then all fields and submit are reachable and errors are announced to screen readers.
- [ ] AC7 (agent): Given I choose "Sign out everywhere", When I confirm with "also revoke my agent access" checked, Then my sessions end and my personal tokens and OAuth grants are revoked (once INT-05/INT-12 exist; until then the checkbox is hidden).
## Tenancy & permissions
Pre-tenant. A new user belongs to no workspace and sees no tenant data.
## Agent/API surface
Agents never use passwords. Their sign-in equivalents are agent credentials: personal tokens (INT-12), OAuth for the Claude connector (INT-03..05), and agent member tokens (MVP-30). This story adds the human control over those credentials described in the AC.
## Out of scope
Magic link and password reset (MVP-09), SSO (Phase 5), profile editing beyond defaults.
## Test notes
Duplicate sign-up for an existing email (no enumeration); unconfirmed account sign-in; email with mixed case; very long inputs; `next` param honored after sign-in.

### MVP-03: Shared domain service layer and operation registry
Size M · p0 · area:platform · Depends on: MVP-01 · ADR 0006 · **M1**

## User story
As an AI agent (and as every pm-hub surface: UI, MCP, REST, Slack), I want each domain operation defined once with validated input and typed results, so that every surface behaves identically and permissions are never re-implemented per surface.
## Acceptance criteria
- [ ] AC1: Given an operation definition, When it is registered, Then it declares a stable name (e.g. `issues.create`), zod input and output schemas, a `readOnly` flag, a `destructive` flag, and the minimum role required (informational; RLS enforces).
- [ ] AC2: Given a call with input that fails validation, When the operation runs, Then it returns a typed `validation_error` with field paths and does not touch the database.
- [ ] AC3: Given a database error with SQLSTATE 42501, 23514, 23505, or 23503, or a write that RLS silently filtered (zero rows affected), When an operation runs, Then it returns `forbidden`, `invalid_reference`, `conflict`, or `not_found` respectively, never a raw database message.
- [ ] AC4: Given a service context, When an operation runs, Then it uses only the context's user-scoped Supabase client and the context carries `userId`, `workspaceId` (when applicable), and `via` (e.g. `web`), ready for agent attribution (INT-01b).
- [ ] AC5: Given the registry, When a test enumerates it, Then every registered operation has a unit test for its validation and error mapping, and the test fails if a new operation lacks one.
- [ ] AC6: Given the first operation `workspaces.listMine` exists, When a server action and a test harness call it with the same context, Then the results are identical (parity proof).
- [ ] AC7 (agent): Given every mutating op, When registered, Then it declares `agentExposed` (default true; false requires a written justification in the registry) and an approval class (`none`, `bulk`, `destructive`, `privilege`), and a registry test fails if either is missing.
## Tenancy & permissions
The service layer never takes `workspace_id` for child rows from input when the schema derives it; it never uses the service role. RLS remains the enforcement point; the layer only adds validation and consistent errors.
## Agent/API surface
This is the agent surface's foundation. Each registered op declares `agentExposed` and an approval class; INT-06 exposes every agent-exposed op as an MCP tool without per-op adapter code; MVP-31b uses the approval class.
## Out of scope
REST routes, MCP transport, rate limiting (INT-06).
## Test notes
Zero-row update under RLS maps to `not_found`/`forbidden` (not success); unknown fields in input are rejected (strict schemas); error messages contain no SQL or ids from other tenants.

### MVP-04: Create a workspace and first-run onboarding
Size M · p0 · area:execution · Depends on: MVP-02, MVP-03, INT-01b · **M1**

## User story
As a new user with no workspace, I want to create a workspace with a name and URL slug, so that I have a place to plan work and invite my team.
## Acceptance criteria
- [ ] AC1: Given I am signed in and belong to no workspace, When I open the app, Then I see the create-workspace step.
- [ ] AC2: Given I type a workspace name, When the slug field is untouched, Then a slug is suggested that matches `^[a-z0-9]([a-z0-9-]{0,46}[a-z0-9])?$`.
- [ ] AC3: Given a valid name and slug, When I submit, Then `create_workspace()` runs, I am the owner, and I land on `/w/<slug>` with a prompt to create my first project.
- [ ] AC4: Given a slug already taken by any workspace, When I submit, Then I see "slug unavailable" and no workspace is created; the message does not reveal the other workspace's name.
- [ ] AC5: Given I already belong to workspaces, When I choose "New workspace" from the switcher, Then the same flow creates an additional workspace.
## Tenancy & permissions
Any authenticated user can create a workspace and becomes its owner. Nothing about other workspaces is revealed except slug unavailability (unavoidable with globally unique slugs; noted as accepted).
## Agent/API surface
Service op `workspaces.create` (registry `agentExposed: false`, justified: agent credentials are pinned to one existing workspace, and the architect recommends no agent-created tenants in the MVP; open question 5). Agents obtain workspace context through `get_workspace` (MVP-05).
## Out of scope
Workspace logo, slug change, workspace deletion UI, plan selection.
## Test notes
Slug collision race (two submits); uppercase and whitespace in slug input; 100-char name limit; anonymous call to the RPC rejected; double-submit does not create two workspaces.

### MVP-05: Workspace-scoped app shell, routing, and switcher
Size M · p0 · area:execution · Depends on: MVP-04 · **M1**

## User story
As a member of several workspaces, I want a sidebar shell scoped to one workspace and a switcher, so that I always know which tenant I am working in.
## Acceptance criteria
- [ ] AC1: Given I am a member of workspace `acme`, When I open `/w/acme`, Then I see the shell with the workspace name, my role, and its project list.
- [ ] AC2: Given I am not a member of workspace `globex` (whether or not it exists), When I open `/w/globex/...`, Then I get the same 404 page in both cases.
- [ ] AC3: Given I belong to multiple workspaces, When I use the switcher, Then I see only my workspaces and switching navigates to that workspace and remembers it as last-used.
- [ ] AC4: Given I am a viewer, When I view the shell, Then create/edit affordances are hidden or disabled with a "view only" hint.
- [ ] AC5: Given two users in different workspaces load pages concurrently, When responses are rendered, Then no cached segment contains the other user's workspace data (test with Cache Components enabled).
- [ ] AC6 (agent): Given a credential pinned to workspace W for a user who belongs to W and X, When `list_my_workspaces` is called, Then only W is returned, with the principal's role and scopes.
## Tenancy & permissions
All workspace pages resolve the workspace by slug through RLS; non-members get 404. Role is read from membership for UI affordances only; RLS enforces.
## Agent/API surface
Service ops `workspaces.listMine`, `workspaces.get`; MCP tools `list_my_workspaces`, `get_workspace`. For a credential pinned to workspace W they return only W.
## Out of scope
Workspace settings beyond members (MVP-13) and labels (MVP-19).
## Test notes
Removed member with an open tab gets 404 on next navigation; slug case-sensitivity; viewer sees no write buttons; last-used workspace pointing at a workspace you were removed from.

### MVP-06: Create and list projects
Size M · p0 · area:execution · Depends on: MVP-05, INT-06a · **M1**

## User story
As a product manager, I want to create a project with a name, key, optional lead, and optional program, so that issues have a home and readable keys.
## Acceptance criteria
- [ ] AC1: Given I am an owner, admin, or member, When I create a project with name "Mobile App", Then the key is suggested from the name (e.g. `MOB`), matching `^[A-Z][A-Z0-9]{1,9}$`, and is editable before saving.
- [ ] AC2: Given a key already used in this workspace, When I submit, Then I see "key already in use" and no project is created.
- [ ] AC3: Given a key used only in another workspace, When I submit, Then the project is created (keys are per-workspace).
- [ ] AC4: Given a created project, When I view the sidebar and project list, Then it appears with its key, lead, and status, and has the six seeded workflow states.
- [ ] AC5: Given I choose a lead, When the picker loads, Then it lists only members of this workspace.
- [ ] AC6: Given at least one program exists in this workspace, When I create a project, Then I can optionally pick it; programs from other workspaces are never listed and a forged program id is rejected.
- [ ] AC7: Given I am a viewer, When I attempt to create a project (UI or direct service call), Then it is refused with `forbidden`.
- [ ] AC8 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `create_project` / `list_projects` is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Writers (owner/admin/member) create; viewers read only. Project list shows only this workspace. Lead and program must be in the same workspace (program enforced by `projects_check_refs`; lead membership enforced in the database by #3, on every path including PostgREST).
## Agent/API surface
Service ops `projects.create`, `projects.list`; MCP tools `create_project`, `list_projects` (list includes workflow states).
## Out of scope
Creating programs (Phase 3), editing (MVP-17), deleting projects, custom workflows.
## Test notes
Lowercase key input auto-uppercased; 1-char and 11-char keys rejected; lead who is a member of another workspace only; forged `program_id` from another tenant (expect 23514); viewer direct PostgREST insert denied.

### MVP-07: Create an issue
Size M · p0 · area:execution · Depends on: MVP-06 · **M1**

## User story
As an engineer, I want to create an issue from a quick-create dialog with only a title required, so that I can capture work in seconds.
## Acceptance criteria
- [ ] AC1: Given I am a writer in a project, When I open quick create (button; `C` shortcut deferred with MVP-28) and submit a title, Then an issue is created with the next per-project number, default state (first backlog state), priority none, type task, and me as reporter.
- [ ] AC2: Given I optionally set type, priority, assignee, and description in the dialog, When I submit, Then those values are saved.
- [ ] AC3: Given the issue is created, When the dialog closes, Then I see a toast with the key (e.g. `MOB-1`) linking to the issue, and "create more" keeps the dialog open.
- [ ] AC4: Given an empty or whitespace-only title or one over 500 chars, When I submit, Then I see a validation error and nothing is created.
- [ ] AC5: Given an assignee picker, When it loads, Then it lists only members of this workspace (people, and agent members badged once MVP-29b lands); and Given a non-member assignee or a forged `reporter_id` via any path including PostgREST, When inserted, Then the database refuses it or forces the reporter to the caller (#3).
- [ ] AC6: Given I am a viewer, When I call `issues.create`, Then it returns `forbidden`.
- [ ] AC7 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `create_issue` is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Writers create; viewers cannot. `workspace_id` is derived from the project by trigger; a forged value is ignored. Assignee membership and reporter are enforced in the database (#3).
## Agent/API surface
Service op `issues.create`; MCP tool `create_issue` (project by key; assignee may be a person or an agent member once MVP-29b lands).
## Out of scope
Templates, attachments, creating in a state other than default from the dialog (set in detail).
## Test notes
Concurrent creates produce unique sequential numbers; non-member assignee rejected; Markdown/HTML in title stored as text and rendered escaped.

### MVP-08: Project issue list view
Size M · p0 · area:execution · Depends on: MVP-07 · **M1**

## User story
As an engineer, I want a dense list of a project's issues grouped by state, so that I can scan and open work quickly.
## Acceptance criteria
- [ ] AC1: Given a project with issues, When I open its list view, Then issues are grouped by workflow state in state order, each row showing key, title, priority, assignee avatar, and labels (when present).
- [ ] AC2: Given a group, When I collapse it, Then its rows hide and the collapsed state persists for me across reloads.
- [ ] AC3: Given 1,000 issues in a project, When the list loads, Then the server render completes in under 1.0 s p95 in the perf fixture and scrolling stays responsive (virtualized or paginated).
- [ ] AC4: Given I click or press Enter on a row, When it opens, Then I land on the issue detail (MVP-14).
- [ ] AC5: Given a project with no issues, When I open the list, Then I see an empty state with a create-issue action (hidden for viewers).
- [ ] AC6 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `list_issues` is called with input equivalent to the UI action, Then the result and database state match the UI path; and results never include issues from another workspace even if the user belongs to it.
## Tenancy & permissions
Members of all roles can read. Only this workspace's issues are queried; RLS filters regardless.
## Agent/API surface
Service op `issues.list`; MCP tool `list_issues` (paginated; filters added in MVP-25, search in MVP-26).
## Out of scope
Filters (MVP-25), inline editing (MVP-15/MVP-28), board (MVP-18).
## Test notes
Completed/canceled groups present but collapsed by default (assumption); unassigned display; issue whose assignee was removed from the workspace.

### MVP-09: Magic link sign-in and password reset
Size M · p1 · area:platform · Depends on: MVP-02

## User story
As a user, I want to sign in with a magic link and reset a forgotten password, so that I can get in without remembering a password.
## Acceptance criteria
- [ ] AC1: Given any email, When I request a magic link, Then I see the same "check your email" message whether or not an account exists.
- [ ] AC2: Given a valid magic link, When I open it, Then the auth callback exchanges the code, sets the session, and redirects to the sanitized `next` path or my last workspace.
- [ ] AC3: Given an expired or already-used link, When I open it, Then I see "link expired" with a resend option and am not signed in.
- [ ] AC4: Given I request a password reset and follow the link, When I set a new valid password, Then I am signed in and the old password no longer works.
- [ ] AC5: Given a magic link opened in a different browser than requested, When the callback runs, Then the behavior matches the chosen Supabase flow and is documented (PKCE may require same browser; message tells the user what to do).
- [ ] AC6 (agent): Given I complete a password reset, When I land in the app, Then I see my active agent grants and tokens with a "revoke all" option (once INT-05/INT-12 exist).
## Tenancy & permissions
Pre-tenant. No workspace data exposed in emails beyond product name.
## Agent/API surface
Agents never use magic links or passwords. Their recovery equivalent is credential rotation: rotating an agent member token (MVP-30), re-consenting OAuth (INT-04), or issuing a new personal token (INT-12). This story adds the human control in the AC.
## Out of scope
SSO, passkeys, social login.
## Test notes
Open redirect via `next`; replayed link; rate limit on link requests; email case normalization.

### MVP-10: Replaced by GitHub issue #3
Not proposed as a story. GitHub issue **#3** (filed; in progress via `/ship`) covers RLS hardening for every tenant table:
UPDATE re-pointing (including a confirmed viewer→admin escalation), membership integrity, last-owner protection,
forced `reporter_id`, member-only assignee/lead/owner, immutable `profiles.email`, counter protection, and grants.
#3 must merge before MVP-11, MVP-29a, and INT-01a. Stories that depended on MVP-10 now depend on #3.

### MVP-11: Invitations data model and accept RPC
Size M · p0 · area:platform · Depends on: #3 · ADR 0013 (database-engineer)

## User story
As a workspace admin, I want invitations stored safely and accepted atomically, so that only the invited person joins, with the role I chose.
## Acceptance criteria
- [ ] AC1: Given an `workspace_invitations` table, When an invite is created, Then it stores workspace, normalized email, role, inviter, a hash of a random token (never the plain token), expiry (7 days, assumption), and status, with RLS so only owners/admins of that workspace can read or create invites.
- [ ] AC2: Given I am an admin, When I invite with role owner, Then it is denied; only owners can invite owners (mirrors `members_insert`).
- [ ] AC3: Given a valid token and a user in an interactive web session (checked inside the RPC) whose verified email equals the invite email (case-insensitive), When `accept_invitation(token)` runs, Then a membership with the invite role is created and the invite is marked accepted in one transaction.
- [ ] AC4: Given a token that is expired, revoked, already accepted, or whose email does not match the caller, When accepted, Then it fails with a distinct error code and no membership is created.
- [ ] AC5: Given the caller is already a member, When they accept, Then the invite is marked accepted and their existing role is unchanged.
- [ ] AC6: Given a member or viewer, or a user from another workspace, When they select from invitations, Then they see zero rows.
- [ ] AC7 (agent): Given a non-web credential calls `invitations.create`, When MVP-31b is not yet present, Then it is refused with `approval_unavailable`; When it is present, Then a pending approval is created and no invitation exists until an owner/admin approves it in a web session.
- [ ] AC8: Given a non-web credential (agent, personal token, or OAuth grant) calls `accept_invitation`, When it runs, Then it is refused because acceptance requires an interactive web session.
## Tenancy & permissions
Owners/admins manage invites for their workspace only. Invitees cannot see other invites. Accept RPC is `SECURITY DEFINER` with fixed `search_path` and validates everything itself.
## Agent/API surface
Service ops `invitations.create`, `invitations.list`, `invitations.revoke` are agent-exposed with approval class `privilege`: for every non-web credential they create a pending approval (or return `approval_unavailable` before MVP-31b). `invitations.accept` requires an interactive web session (the invitee is a person; agents join via MVP-29b).
## Out of scope
Email sending and UI (MVP-12), domain-based auto-join, SCIM.
## Test notes
Token brute force infeasible (≥128-bit); timing-safe hash compare; duplicate pending invite for same email (proposed: replace, extending expiry); invite for an email whose account is unconfirmed.

### MVP-12: Invite members and accept an invitation
Size M · p0 · area:execution · Depends on: MVP-05, MVP-11

## User story
As a workspace admin, I want to invite teammates by email with a role and have them join through a link, so that my team can collaborate with the right permissions.
## Acceptance criteria
- [ ] AC1: Given I am an owner or admin, When I enter one or more emails and a role and submit, Then pending invites appear in the members page with role, inviter, and expiry.
- [ ] AC2: Given an invite is created, When delivery is configured, Then the invitee receives an email with the accept link; When it is not, Then I can copy the link (provider decision pending, open question 1).
- [ ] AC3: Given an invitee without an account opens the link, When they sign up with the invited email and confirm, Then they land in the workspace with the invited role.
- [ ] AC4: Given an invitee signed in with a different email, When they open the link, Then they see "This invite is for a different email" and are not added.
- [ ] AC5: Given I am an owner or admin, When I revoke a pending invite, Then its link stops working.
- [ ] AC6: Given I am a member or viewer, When I open the members page, Then I cannot see pending invites or invite controls.
- [ ] AC7 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `list_invitations` is called with input equivalent to the UI action, Then the result and database state match the UI path; and `invite_member` by a non-web credential results in a pending approval (or `approval_unavailable` before MVP-31b) rather than an invitation.
## Tenancy & permissions
Owner/admin invite; only owners invite owners. Invite pages reveal only the workspace name to the holder of a valid token (assumption: acceptable).
## Agent/API surface
MCP tools `invite_member`, `list_invitations`, `revoke_invitation` (privilege class: agent calls become approvals, see MVP-11).
## Out of scope
Bulk CSV import, invite reminders, domain auto-join.
## Test notes
Expired link UX; link opened while signed in as a different user; accepted link reused; invite to an existing member.

### MVP-13: Member roster, role changes, removal, and leaving
Size M · p1 · area:execution · Depends on: MVP-05, #3

## User story
As a workspace admin, I want to see members, change their roles, and remove them, and as a member I want to leave, so that access stays correct as teams change.
## Acceptance criteria
- [ ] AC1: Given any member, When they open the members page, Then they see all members with name, email, and role.
- [ ] AC2: Given I am an admin, When I change a member to viewer, Then their next write (UI or any surface) is refused.
- [ ] AC3: Given I am an admin, When I try to change an owner's role or grant owner, Then the control is unavailable and a direct call is refused.
- [ ] AC4: Given I am an owner, When I promote another member to owner, Then they become an owner (ownership transfer is "promote then demote self").
- [ ] AC5: Given I am the last owner, When I try to leave or demote myself, Then I see "promote another owner first".
- [ ] AC6: Given a member is removed, When they next request any page or API in that workspace, Then they get 404 and the workspace disappears from their switcher.
- [ ] AC7 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `list_members` is called with input equivalent to the UI action, Then the result and database state match the UI path; and `update_member_role`/`remove_member` by a non-web credential result in a pending approval (or `approval_unavailable` before MVP-31b).
## Tenancy & permissions
Everyone sees the roster of their own workspace only. Owner/admin manage; only owners touch owner roles. Removed users lose all access immediately on the next request (RLS reads membership live).
## Agent/API surface
MCP tools `list_members` (people and agents, with role and kind), `update_member_role`, `remove_member` (privilege class: agent calls become approvals). Removal also revokes that user's grants and tokens for this workspace (INT-13).
## Out of scope
Suspending users, transferring their issues in bulk.
## Test notes
Self-removal by an admin; demoting the second-to-last owner; removed member's assigned issues still display (open question 4).

### MVP-14: Issue detail page with title and description editing
Size M · p0 · area:execution · Depends on: MVP-08

## User story
As an engineer, I want an issue page addressable by its key where I can edit the title and description, so that the issue is the single source of truth.
## Acceptance criteria
- [ ] AC1: Given issue `MOB-12` in my workspace, When I open `/w/<slug>/issue/MOB-12`, Then I see key, title, description (rendered Markdown), all properties, and the parent/children area.
- [ ] AC2: Given another workspace also has `MOB-12`, When I open my workspace's URL, Then I see only my workspace's issue; and with another workspace's slug I get 404 if I am not a member.
- [ ] AC3: Given I am a writer, When I edit the title or description and blur or press Cmd/Ctrl+Enter, Then the change saves and persists on reload.
- [ ] AC4: Given a description containing `<script>`, raw HTML, or `javascript:` links, When it renders, Then no script executes and unsafe links are neutralized.
- [ ] AC5: Given I am a viewer, When I view the page, Then fields are read-only.
- [ ] AC6: Given a non-existent key, When I open its URL, Then I get 404.
- [ ] AC7 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `get_issue` / `update_issue` is called with input equivalent to the UI action, Then the result and database state match the UI path; and a key from another workspace returns `not_found`.
## Tenancy & permissions
Key resolution is always `(workspace_id from route membership, project key, number)`; never a global lookup. Viewers read only.
## Agent/API surface
Service ops `issues.getByKey`, `issues.update`; MCP tools `get_issue` (by key, workspace-scoped), `update_issue`.
## Out of scope
Rich-text editor, attachments, other properties (MVP-15).
## Test notes
Lowercase key in URL (`mob-12`); key with leading zeros; 20,000+ char description; concurrent edits (last-write-wins, open question 5).

### MVP-15: Edit issue properties
Size M · p0 · area:execution · Depends on: MVP-14

## User story
As an engineer, I want to change an issue's type, state, priority, assignee, estimate, and start/due dates from the detail page, so that tracking reflects reality.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I change any of type, state, priority, assignee, estimate, start date, or due date, Then it saves immediately and persists on reload.
- [ ] AC2: Given the state picker, When it opens, Then it lists only this project's workflow states in order.
- [ ] AC3: Given I move an issue to a completed or canceled state, When saved, Then `completed_at` is set; moving back to an open state clears it.
- [ ] AC4: Given a due date earlier than the start date, or a negative estimate, When I save, Then I see a validation error and nothing changes.
- [ ] AC5: Given an assignee who is not a workspace member, When saved through any path including direct PostgREST, Then the database refuses it (#3).
- [ ] AC6: Given a save fails, When the error returns, Then the optimistic UI reverts and shows the error.
- [ ] AC7 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `update_issue` is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Writers edit; viewers read only. States must belong to the issue's project (DB-enforced). Assignee must be a workspace member.
## Agent/API surface
Service op `issues.update` (partial patch); MCP tool `update_issue` (state, assignee, cycle, labels resolvable by name via INT-07).
## Out of scope
Parent (MVP-16), cycle (MVP-22), labels (MVP-20), custom fields.
## Test notes
State from another project of the same workspace (23514); estimate with >2 decimals; clearing optional fields to null; priority out of range.

### MVP-16: Parent issues and sub-issues
Size S · p1 · area:execution · Depends on: MVP-15

## User story
As a product manager, I want to set an issue's parent and see its sub-issues, so that epics break down into stories and subtasks.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I set an issue's parent via a search picker, Then the parent shows on the issue and the issue appears in the parent's sub-issues list with state.
- [ ] AC2: Given a choice that would create a cycle (A under B under A), When I save, Then I see "would create a loop" and nothing changes.
- [ ] AC3: Given the picker, When I search, Then only issues in this workspace appear.
- [ ] AC4: Given a parent, When I click "Add sub-issue", Then quick create opens with parent pre-set.
- [ ] AC5: Given I clear the parent, When saved, Then the relationship is removed from both sides.
- [ ] AC6 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `update_issue` with a parent is called with input equivalent to the UI action, Then the result and database state match the UI path; and a loop returns a validation error.
## Tenancy & permissions
Parent must be in the same workspace (DB-enforced). Writers only.
## Agent/API surface
`issues.update` with `parentId`; MCP `update_issue(parent)` and `create_issue(parent)`; `get_issue` returns children.
## Out of scope
Type-hierarchy rules (e.g. only epics may parent stories); progress roll-up beyond child state counts.
## Test notes
Self-parent; deep chains; parent in a different project of same workspace (allowed per schema, assumption: keep).

### MVP-17: Edit project details
Size S · **Deferred to Phase 1.5** · area:execution · Depends on: MVP-06

## User story
As a product manager, I want to edit a project's name, description, lead, status, program, and dates, so that project metadata stays current.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I edit name, description, lead, status, start date, or target date, Then changes persist.
- [ ] AC2: Given the key field, When I view settings, Then it is read-only (open question 3).
- [ ] AC3: Given a target date before the start date, When saved, Then a validation error is shown.
- [ ] AC4: Given I am a viewer, When I open settings, Then everything is read-only.
- [ ] AC5 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `update_project` is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Writers edit; viewers read. Lead and program constrained to this workspace.
## Agent/API surface
Service op `projects.update`; MCP tool `update_project`.
## Out of scope
Delete/archive project, key change.
## Test notes
Forged program id; lead removed from workspace.

### MVP-18: Board view with drag between states and reorder
Size M · p1 · area:execution · Depends on: MVP-15

## User story
As an engineer, I want a board with a column per workflow state where I can drag cards between and within columns, so that I can run my day visually.
## Acceptance criteria
- [ ] AC1: Given a project, When I open the board, Then I see one column per workflow state in order with cards showing key, title, priority, assignee.
- [ ] AC2: Given I am a writer, When I drag a card to another column, Then its state changes and persists; the activity log records the state change.
- [ ] AC3: Given I drop a card between two cards, When saved, Then its `sort_order` places it between them and the order persists on reload.
- [ ] AC4: Given the drop fails server-side, When the error returns, Then the card returns to its original position with an error toast.
- [ ] AC5: Given I am a viewer, When I try to drag, Then dragging is disabled.
- [ ] AC6: Given cards can be moved with the keyboard (focus card, move with shortcut), When used, Then the same state change happens (accessible alternative to drag).
- [ ] AC7: Given sort_order values become too close to split, When a reorder needs space, Then the column is rebalanced without changing visible order.
- [ ] AC8 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `reorder_issue` is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Writers move; viewers read. Only this project's issues and states.
## Agent/API surface
`issues.update` (state) and `issues.reorder` (position relative to neighbours); MCP tools `update_issue`, `reorder_issue` (agents can prioritize a backlog).
## Out of scope
Swimlanes, WIP limits, cross-project boards.
## Test notes
Many rapid drags; two users reordering same column; empty columns; completed column with many cards (collapsed/paginated).

### MVP-19: Manage workspace labels
Size S · p1 · area:execution · Depends on: MVP-05

## User story
As a product manager, I want to create, rename, recolor, and delete workspace labels, so that the team shares one vocabulary.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I create a label with a unique name and color, Then it appears in the labels settings list.
- [ ] AC2: Given a duplicate name in this workspace, When I save, Then I see "label exists".
- [ ] AC3: Given a label applied to issues, When I delete it after confirming, Then it is removed from those issues.
- [ ] AC4: Given I am a viewer, When I open labels settings, Then it is read-only.
- [ ] AC5 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `create_label` / `list_labels` is called with input equivalent to the UI action, Then the result and database state match the UI path; and `delete_label` by a non-web credential results in a pending approval (or `approval_unavailable` before MVP-31b).
## Tenancy & permissions
Labels are per workspace; writers manage (current RLS). **Assumption to confirm:** members (not just admins) may delete labels, matching current RLS.
## Agent/API surface
Service ops `labels.list/create/update/delete`; MCP tools `list_labels`, `create_label`, `update_label`, `delete_label` (`delete_label` is approval class `destructive`).
## Out of scope
Label groups, project-scoped labels.
## Test notes
Same name differing in case; invalid color string; deleting a label in use.

### MVP-20: Apply labels to issues
Size S · p1 · area:execution · Depends on: MVP-15, MVP-19

## User story
As an engineer, I want to add and remove labels on an issue, so that I can categorize work.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I add a label from the picker, Then it shows on the issue, list, and board card.
- [ ] AC2: Given I type a new name in the picker, When I confirm "Create label", Then it is created and applied.
- [ ] AC3: Given I remove a label, When saved, Then it disappears everywhere for that issue.
- [ ] AC4: Given a forged label id from another workspace, When applied via direct call, Then it is refused (DB-enforced).
- [ ] AC5 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `update_issue` with labels is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Writers only; label and issue must share the workspace.
## Agent/API surface
Service ops `issues.addLabel`, `issues.removeLabel`; MCP `update_issue(labels)` with set semantics by name.
## Out of scope
Bulk labeling.
## Test notes
Adding the same label twice (idempotent); label deleted while picker open.

### MVP-21: Cycles: create, edit, list, progress
Size M · p1 · area:execution · Depends on: MVP-06

## User story
As an eng manager, I want to create cycles for a project and see each cycle's progress, so that the team can plan and track sprints.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I create a cycle with name, optional goal, start and end dates, Then it appears in the project's cycle list.
- [ ] AC2: Given end date before start date, When saved, Then a validation error appears.
- [ ] AC3: Given cycles, When I view the list, Then each shows dates, status (upcoming/active/past derived from today), and progress as completed issues / total issues and completed estimate / total estimate.
- [ ] AC4: Given I open a cycle, When it loads, Then I see its issues in list form grouped by state.
- [ ] AC5: Given I am a viewer, When I view cycles, Then I cannot create or edit.
- [ ] AC6 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `create_cycle` / `list_cycles` is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Cycles belong to a project; `workspace_id` trigger-derived. Writers manage; viewers read.
## Agent/API surface
Service ops `cycles.list/create/update`; MCP tools `list_cycles`, `create_cycle`, `update_cycle`.
## Out of scope
Auto-scheduling, rollover of unfinished issues, burndown charts, workspace-wide cycles.
## Test notes
Overlapping cycles (allowed, assumption); cycle with zero issues (0/0 shows no division error); timezone of "today".

### MVP-22: Assign issues to cycles
Size S · p1 · area:execution · Depends on: MVP-15, MVP-21

## User story
As an engineer, I want to put an issue into a cycle from the issue page, so that sprint scope is explicit.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I pick a cycle, Then only this project's cycles are offered and the issue appears in that cycle.
- [ ] AC2: Given a cycle from another project or workspace (forged), When saved, Then it is refused (DB-enforced).
- [ ] AC3: Given I clear the cycle, When saved, Then the issue leaves the cycle and activity logs the change.
- [ ] AC4 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `update_issue` with a cycle is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Writers only; cycle must belong to the issue's project.
## Agent/API surface
`issues.update` with `cycleId`; MCP `update_issue(cycle)` by id or name.
## Out of scope
Bulk move to cycle.
## Test notes
Cycle deleted while assigned (issue keeps null via FK).

### MVP-23: Comments on issues
Size M · p1 · area:execution · Depends on: #3, MVP-14, INT-02

## User story
As a team member, I want to comment on issues and edit or delete my own comments, so that discussion lives with the work.
## Acceptance criteria
- [ ] AC1: Given I am a writer, When I post a comment, Then it appears in the issue timeline with my name and time.
- [ ] AC2: Given I authored a comment, When I edit it, Then the new body shows with an "edited" marker.
- [ ] AC3: Given I am an owner/admin, When I delete someone else's comment, Then it is removed; a member cannot delete others' comments.
- [ ] AC4: Given a comment with HTML/script, When rendered, Then nothing executes.
- [ ] AC5: Given I am a viewer, When I view an issue, Then I can read comments but the composer is hidden and direct calls are refused.
- [ ] AC6: Given an empty or >20,000 char body, When I submit, Then I see a validation error.
- [ ] AC7 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `add_comment` is called with input equivalent to the UI action, Then the result and database state match the UI path; and `delete_comment` by a non-web credential results in a pending approval (or `approval_unavailable` before MVP-31b).
- [ ] AC8 (agent): Given a comment created by an agent or via an agent client, When displayed, Then it shows the agent badge or "<name> via <client>" per INT-02.
## Tenancy & permissions
Writers comment; authors edit their own; authors and owner/admin delete. Comments never move between issues or workspaces (#3).
## Agent/API surface
Service ops `comments.list/create/update/delete`; MCP tools `list_comments`, `add_comment`, `edit_comment` (own), `delete_comment` (approval class `destructive` for agents).
## Out of scope
Mentions, reactions, threads, attachments.
## Test notes
Editing a comment after demotion to viewer (#3); deleted author displays "Former member".

### MVP-24: Complete activity history and issue timeline
Size M · p1 · area:execution · Depends on: MVP-15, MVP-20, MVP-23, INT-01a · ADR 0010 (database-engineer)

## User story
As a team member, I want a timeline on each issue showing every field change and comment in order, so that I can trust and audit the record.
## Acceptance criteria
- [ ] AC1: Given any change to description, type, estimate, parent, start date, due date, or labels (add/remove), When saved, Then an activity row is written (today only created/state/assignee/priority/title/cycle are logged).
- [ ] AC2: Given an issue, When I open it, Then the timeline interleaves activity and comments chronologically with actor and relative time.
- [ ] AC3: Given a description change, When shown, Then the timeline says "updated the description" without dumping full text inline (expandable diff optional).
- [ ] AC4: Given any user, When they try to insert, update, or delete activity rows directly, Then it is denied.
- [ ] AC6: Given any activity row for a reference field (state, assignee, parent, cycle, label), When written by the database trigger, Then it stores machine-readable `old_ref`/`new_ref` ids in addition to display values, so revert (MVP-34) can work.
- [ ] AC5: Given the activity rows added by this story, When written by an agent or via an agent client, Then they carry the attribution columns filled from JWT claims by INT-01a (actor kind, actor, on-behalf-of, via, credential, approval).
- [ ] AC6 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `get_issue_activity` is called with input equivalent to the UI action, Then the result and database state match the UI path; and activity from other workspaces is never returned.
## Tenancy & permissions
Members of all roles read activity for their workspace; nobody writes directly. Activity rows inherit the issue's workspace.
## Agent/API surface
Service op `issues.activity`; MCP tool `get_issue_activity`; `get_issue` returns recent items. Each item includes actor kind, agent, on-behalf-of, and client.
## Out of scope
Workspace-wide audit log (Phase 2), undo.
## Test notes
Label add + remove in one save; changes made by a since-removed user; timeline with 500+ events (pagination).

### MVP-25: Filters on list and board
Size M · **Deferred to Phase 1.5** · area:execution · Depends on: MVP-18, MVP-20, MVP-22

## User story
As an engineer, I want to filter issues by state, assignee, priority, label, cycle, and type, so that I can focus on what matters now.
## Acceptance criteria
- [ ] AC1: Given the list or board, When I add filters (any combination), Then only matching issues show, combined with AND across fields and OR within a field.
- [ ] AC2: Given filters "Assignee: me" and "Assignee: unassigned", When applied, Then they resolve correctly for the current user.
- [ ] AC3: Given active filters, When I copy the URL and open it elsewhere, Then the same filters apply (URL-encoded).
- [ ] AC4: Given a filter references an id from another workspace (edited URL), When applied, Then it matches nothing and leaks nothing.
- [ ] AC5: Given filters, When I clear them, Then the full list returns.
- [ ] AC6 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `list_issues` with filters is called with input equivalent to the UI action, Then the result and database state match the UI path; and a read-only scope or a viewer-role principal gets `forbidden` and nothing changes.
## Tenancy & permissions
Read-only; any role. Filter option lists (members, labels, cycles) come only from this workspace/project.
## Agent/API surface
Service op `issues.list` with a filter object; MCP `list_issues`/`search_issues` accept the same filter fields.
## Out of scope
Saved views, OR across fields, date-range filters.
## Test notes
Invalid filter values in URL; filter on a deleted label; performance with many filters on 1,000 issues.

### MVP-26: Workspace search
Size M · p1 · area:execution · Depends on: MVP-14 (database-engineer for index migration)

## User story
As an engineer, I want to search issues across my workspace by key, title, and description, so that I can find anything quickly.
## Acceptance criteria
- [ ] AC1: Given I type an exact key like `MOB-12`, When I search, Then that issue is the first result.
- [ ] AC2: Given I type words, When I search, Then issues whose title or description match are returned ranked with title matches first, within 500 ms p95 for a 10,000-issue workspace fixture.
- [ ] AC3: Given another workspace contains matching issues, When I search, Then none of them appear and result counts do not reflect them.
- [ ] AC4: Given I belong to two workspaces, When I search in one, Then results come only from the current workspace.
- [ ] AC5: Given special characters or SQL-like input, When I search, Then no error occurs and input is treated as text.
- [ ] AC6 (agent): Given an agent credential (delegated user token or agent member) with write scope, When MCP `search_issues` is called with input equivalent to the UI action, Then the result and database state match the UI path; and results never include other workspaces.
## Tenancy & permissions
Any role. Search runs through RLS with an explicit `workspace_id` predicate; indexes must not bypass RLS (no security-definer search over all tenants).
## Agent/API surface
Service op `issues.search`; MCP tool `search_issues`.
## Out of scope
Searching comments, fuzzy/semantic search, cross-workspace search.
## Test notes
Empty query; 1-char query; non-English text; key from another workspace's project with same key returns only own.

### MVP-27: Command palette
Size M · **Deferred to Phase 1.5** · area:execution · Depends on: MVP-07, MVP-26

## User story
As an engineer, I want a Cmd/Ctrl+K palette to jump to issues and projects and run actions, so that I rarely touch the mouse.
## Acceptance criteria
- [ ] AC1: Given any app page, When I press Cmd/Ctrl+K, Then the palette opens with focus in the input; Esc closes it.
- [ ] AC2: Given I type, When results appear, Then I see matching projects, issues (via search), and actions (create issue, switch workspace, go to settings), navigable with arrow keys and Enter.
- [ ] AC3: Given I am on an issue, When I open the palette, Then contextual actions appear (change state, assign to me, set priority), and they are hidden for viewers.
- [ ] AC4: Given a screen reader, When using the palette, Then it follows the combobox/listbox ARIA pattern.
## Tenancy & permissions
Results limited to the current workspace; actions respect role.
## Agent/API surface
None: input modality over existing ops, not a capability (justified; deferred to Phase 1.5).
## Out of scope
Custom user commands, recent-items ranking beyond simple recency.
## Test notes
Palette while a modal is open; very fast typing (stale results discarded); no results state.

### MVP-28: Keyboard shortcuts and help overlay
Size M · **Deferred to Phase 1.5** · area:execution · Depends on: MVP-15, MVP-27

## User story
As an engineer, I want single-key shortcuts for common actions and a `?` overlay listing them, so that I can work at keyboard speed.
## Acceptance criteria
- [ ] AC1: Given no text input is focused, When I press `C`, Then quick create opens; `/` focuses search; `G` then `I` goes to issues, `G` then `B` to board.
- [ ] AC2: Given a list or board, When I press `J`/`K`, Then focus moves between issues; Enter opens the focused issue.
- [ ] AC3: Given a focused or open issue, When I press `S`, `P`, `A`, or `I` (assign to me), Then the state, priority, or assignee picker opens or the action applies (writers only).
- [ ] AC4: Given focus is in a text field, When I type those letters, Then no shortcut fires.
- [ ] AC5: Given I press `?`, When the overlay opens, Then it lists all shortcuts for the current context.
## Tenancy & permissions
Mutating shortcuts are no-ops with a "view only" hint for viewers.
## Agent/API surface
None: input modality over existing ops, not a capability (justified; deferred to Phase 1.5).
## Out of scope
Custom keybindings, Vim mode.
## Test notes
Non-US keyboard layouts; shortcuts inside the command palette; IME composition.

### MVP-29a: Agent principals in the database (agents table, profiles.kind, guards)
Size M · p0 · area:platform · Depends on: #3, INT-01a · ADR 0005 (database-engineer)

## User story
As a workspace admin, I want the database itself to define what an agent principal is and what it may never do, so that agents are governed by RLS exactly like people, on every path.
## Acceptance criteria
- [ ] AC1: Given the schema, When migrated, Then a `public.agents` table (agent user id, workspace, name, description, kind built-in/custom, created_by) exists with RLS, and `profiles.kind` distinguishes `person` from `agent`.
- [ ] AC2: Given an agent principal, When it is added to a second workspace, or given the owner or admin role, Then the database refuses it (one workspace; member or viewer only).
- [ ] AC3: Given an agent principal session, When it calls `create_workspace()`, Then it is refused.
- [ ] AC4: Given an agent acting on behalf of a human (claims from INT-01a), When it writes, Then the claim-aware helpers allow only what **both** the agent's role and the human's role allow (tests: viewer-human + member-agent is denied; member-human + viewer-agent is denied; member + member is allowed).
- [ ] AC5: Given the core RLS suite and the #3 suite, When re-run as an agent principal, Then every outsider, forged-id, and viewer case behaves exactly as for a person.
- [ ] AC6: Given an agent principal, When it tries to insert, update, or delete `workspace_members` rows, Then it is refused (membership changes for agents happen only through MVP-29b).
## Tenancy & permissions
An agent belongs to exactly one workspace and is never owner or admin. Other tenants never see agents or their rows.
## Agent/API surface
Database foundation that every agent path inherits. Agent-facing ops arrive in MVP-29b/MVP-30.
## Out of scope
Creating the auth user (MVP-29b); credentials (MVP-30).
## Test notes
Agent whose delegating human is removed mid-session; agent profile email is null; agent appearing in `profiles_select` for co-members only.

### MVP-29b: Add agent members: Auth Admin module, roster, assignee badges
Size M · p0 · area:platform · Depends on: MVP-29a, MVP-05 · ADR 0013 (approved narrow service-role exception)

## User story
As a workspace admin, I want to add an agent as a member with a role, and see it in the roster and assignee pickers, so that it can be assigned work and appear in activity like a person.
## Acceptance criteria
- [ ] AC1: Given I am an owner/admin in an interactive web session, When I add an agent (name, description, kind, role member or viewer), Then a password-less `auth.users` row is created **only** through the single allow-listed Auth Admin module, plus `agents` and membership rows, in one flow; a failure leaves no partial rows.
- [ ] AC2: Given the roster, When anyone opens it, Then agents appear with an agent badge, role, and creator.
- [ ] AC3: Given an assignee picker, When opened, Then agent members are selectable and assigned issues show the badge.
- [ ] AC4: Given I remove an agent, When it next calls with any credential, Then it is refused; its assigned issues remain assigned and show "Removed agent".
- [ ] AC5: Given the codebase, When lint runs, Then any service-role use outside the Auth Admin module fails the build.
- [ ] AC6 (agent): Given an agent credential, When MCP `list_members` is called, Then people and agents are returned with `kind`; `add_agent_member` by a non-web credential results in a pending approval (or `approval_unavailable` before MVP-31b).
## Tenancy & permissions
Owners/admins add and remove agents. The Auth Admin module creates users only; it never reads or writes tenant data.
## Agent/API surface
Service ops `agents.add` (privilege class), `agents.list`, `agents.update`, `agents.remove` (privilege class); MCP `list_members`, `add_agent_member`.
## Out of scope
Credentials (MVP-30); autonomy (MVP-33).
## Test notes
Agent with the same display name as a person; Auth Admin call succeeds but membership insert fails (cleanup); removal during an in-flight call.

### MVP-30: Agent member credentials
Size M · p0 · area:agents · Depends on: MVP-29b, INT-06a · ADR 0005

## User story
As a workspace admin, I want to issue, rotate, and revoke credentials for a customer-connected agent member, so that the agent authenticates as itself on the MCP endpoint.
## Acceptance criteria
- [ ] AC1: Given I am an owner/admin in an interactive web session (checked in the RPC), When I create a credential with name, scope (read / read+write, capped by the agent's role), and expiry, Then an opaque secret of at least 256 bits is shown once and only its hash is stored.
- [ ] AC2: Given the secret, When presented to the MCP endpoint, Then `resolve_credential(secret)` (SECURITY DEFINER, no service role) resolves it and the server mints a short-lived JWT with principal = the agent, its workspace pin, scope, via, and credential id; that JWT never leaves the server.
- [ ] AC3: Given a call naming `on_behalf_of` a human, When that human is a member, Then the claim carries them and the role ∩ role rule applies; When not a member, Then the call is refused.
- [ ] AC4: Given I rotate or revoke the credential, When the old secret is used, Then it is refused.
- [ ] AC5: Given any credential (agent, personal token, or OAuth grant), When it tries to create, rotate, or revoke credentials, Then it is refused (web session required).
- [ ] AC6 (agent): Given an agent credential, When it calls `create_issue`, Then activity shows the agent as actor with the credential id.
## Tenancy & permissions
Owners/admins manage agent credentials. Credentials are pinned to the agent's workspace.
## Agent/API surface
The credential is the agent's access to every MCP tool. Managing credentials requires a web session by design.
## Out of scope
OAuth client-credentials flow for agents; per-tool scopes.
## Test notes
Expired credential; agent removed; `on_behalf_of` pointing to a user in another workspace; timing-safe comparison.

### MVP-31a: Approvals table, state machine, and `decide_approval` with web-session check
Size M · p0 · area:agents · Depends on: MVP-03, INT-01a · ADR 0009 (database-engineer)

## User story
As a workspace admin, I want approvals stored with a strict lifecycle that only a human in the web app can decide, so that no credential can approve its own actions.
## Acceptance criteria
- [ ] AC1: Given the schema, When migrated, Then an approvals table exists with workspace, op name, canonical input, input hash, preview, requesting principal, on-behalf-of, credential, status (`suggested`, `pending`, `approved`, `rejected`, `expired`, `executing`, `executed`, `failed`), decider, reason, timestamps, and expiry, with RLS.
- [ ] AC2: Given `decide_approval(id, decision, reason)`, When called from an interactive web session by an eligible human, Then the status moves `pending → approved/rejected` (or `suggested → applied/dismissed`); any other transition is refused.
- [ ] AC3: Given any non-web credential (agent, personal token, or OAuth grant, including Claude acting as the user), When it calls `decide_approval`, Then it is refused inside the RPC.
- [ ] AC4: Given an approval past its expiry (default 72 h), When read or decided, Then it is `expired` and cannot be approved.
- [ ] AC5: Given approvals of another workspace, When any principal queries, Then none are visible.
- [ ] AC6 (agent): Given an agent credential, When it calls MCP `get_approval(id)` or `list_my_approvals`, Then it sees only approvals it requested.
## Tenancy & permissions
Approvals belong to one workspace; requesters read their own; eligible humans (open question 6) decide.
## Agent/API surface
`get_approval`, `list_my_approvals`. Deciding requires a web session.
## Out of scope
The gate (MVP-31b) and execution (MVP-31c).
## Test notes
Concurrent decisions (exactly one wins); clock skew at expiry; forged status update via PostgREST denied.

### MVP-31b: Registry approval gate: canonical input, hash, preview, `approval_required`
Size M · p0 · area:agents · Depends on: MVP-31a

## User story
As a workspace admin, I want every gated operation from a non-web credential to stop and become an approval with a clear preview, so that agents can propose risky changes but not make them alone.
## Acceptance criteria
- [ ] AC1: Given a non-web credential calls an op of class `bulk`, `destructive`, or `privilege`, When the registry runs it, Then nothing changes and a `pending` approval is stored with canonicalized input, its hash, and a human-readable preview (before → after); the tool returns `approval_required` with id and URL.
- [ ] AC2: Given a web session calls the same op, When run, Then it executes directly (the human is acting).
- [ ] AC3: Given two semantically identical inputs with different key order or whitespace, When canonicalized, Then they hash the same.
- [ ] AC4: Given an op whose autonomy policy is "suggest only" or "act with approval" (MVP-33), When called, Then the gate stores a `suggested` or `pending` row respectively.
- [ ] AC5: Given the previous `approval_unavailable` behavior, When this story ships, Then those call sites switch to creating approvals (regression test per gated op).
## Tenancy & permissions
The preview is computed under the requester's RLS, so it never reveals data the requester cannot read.
## Agent/API surface
Automatic for every gated MCP tool.
## Out of scope
Executing approved actions (MVP-31c).
## Test notes
Bulk preview of 50 items; preview for an item that the requester can read but the approver cannot (approver sees what they can).

### MVP-31c: Approval executor: re-validate, re-authorize, version checks, exactly-once
Size M · p0 · area:agents · Depends on: MVP-31b

## User story
As an approver, I want an approved action to run exactly as I saw it, once, and only if it is still allowed, so that approval cannot be abused.
## Acceptance criteria
- [ ] AC1: Given an `approved` approval, When executed, Then the op runs once as the requesting principal, with a minted JWT carrying the approval id; activity records actor, on-behalf-of, and approver.
- [ ] AC2: Given the stored input, When executed, Then its hash is re-checked and the input re-validated; any mismatch marks the approval `failed`.
- [ ] AC3: Given the requester or the delegating human lost permission, or a target changed since the preview (version check on `updated_at`), When executed, Then it fails safely with a clear reason and nothing changes (all-or-nothing for bulk).
- [ ] AC4: Given a retry or concurrent execution, When run, Then the op executes at most once (`executing` lock, idempotency).
- [ ] AC5 (agent): Given the requester polls `get_approval`, When execution completes, Then it sees `executed` with the result, or `failed` with the reason.
## Tenancy & permissions
Execution runs under the requester's principal; it can never exceed what the requester could do at execution time.
## Agent/API surface
Results via `get_approval`.
## Out of scope
Multi-approver workflows; "Revert all" (Phase 2).
## Test notes
Requester removed between approval and execution; target deleted; crash mid-execution (resume or fail, never double-apply).

### MVP-32: Approvals inbox
Size M · p0 · area:agents · Depends on: MVP-31c

## User story
As a human who supervises agents, I want an inbox of pending approvals with clear previews, so that I can approve or reject quickly.
## Acceptance criteria
- [ ] AC1: Given pending approvals I am eligible to decide, When I open the inbox, Then I see each with agent, on-behalf-of, action summary, preview diff, requested time, and expiry, newest first, with a count badge in the shell.
- [ ] AC2: Given an approval, When I approve or reject (with optional reason) in an interactive web session, Then `decide_approval` (MVP-31a) records the decision and the result (or error) is shown.
- [ ] AC3: Given a bulk approval, When opened, Then I see every affected item and can approve all or reject; partial approval is out of scope.
- [ ] AC4: Given I am a viewer, When I open the inbox, Then I see approvals for actions I requested on behalf of (read-only) but cannot decide.
- [ ] AC5: Given the median decision time, When measured, Then it is recorded per workspace (approval turnaround metric).
## Tenancy & permissions
Inbox shows only this workspace's approvals the user may see.
## Agent/API surface
Agents read status via the MVP-31a tools (`get_approval`, `list_my_approvals`). Deciding requires an interactive web session, checked in the RPC, so no credential (agent, personal token, or OAuth grant) can decide. This is the justified exception to agent parity.
## Out of scope
Email or Slack approval notifications (Release 2 via chat core).
## Test notes
Approval decided in two tabs at once; expired item in the list; very large bulk preview (paginate).

### MVP-33: Autonomy policies per agent and action
Size M · p1 · area:agents · Depends on: MVP-31c, MVP-29b · ADR 0009

## User story
As a workspace admin, I want to set each agent's autonomy per action (suggest only, act with approval, act autonomously within limits), so that I can grow trust gradually.
## Acceptance criteria
- [ ] AC1: Given an agent member, When I open its settings, Then I can set a level per action group (create issues, update fields, comment, labels, cycles) with defaults: built-in agents "suggest only", custom agents "act with approval".
- [ ] AC2: Given "suggest only", When the agent calls a mutating op, Then a row is stored in the approvals table with status `suggested` (visible on the target and in the inbox), and nothing changes until a human applies it.
- [ ] AC3: Given "act autonomously within limits" with a limit (e.g. 50 actions/day), When the limit is reached, Then further actions fall back to "act with approval".
- [ ] AC4: Given any setting, When an op has class `bulk`, `destructive`, or `privilege`, Then approval is still required.
- [ ] AC5: Given policy changes, When saved, Then they are recorded in activity/audit with the admin who changed them.
## Tenancy & permissions
Owners/admins configure; others read.
## Agent/API surface
Agents read their own effective policy via MCP `get_my_autonomy` so they can plan; changing policy is privilege class (approval).
## Out of scope
Per-project policies; time-of-day rules.
## Test notes
Policy changed while an action is in flight (evaluate at call time); limit counter reset at day boundary (timezone).

### MVP-34: Revert agent field changes
Size M · p1 · area:agents · Depends on: MVP-24, INT-02 · ADR 0010

## User story
As a team member, I want to revert a change an agent made, so that agent mistakes are cheap to undo.
## Acceptance criteria
- [ ] AC1: Given an activity entry for a field change made by an agent (or via an agent client), When a writer clicks "Revert", Then the field returns to its previous value using the activity row's `old_ref` (MVP-24) and a new activity entry records the revert and who did it.
- [ ] AC2: Given a later change to the same field by anyone, When revert is attempted, Then it is blocked with "changed since" and shows the current value.
- [ ] AC3 (**deferred to Phase 2**): Given an approved bulk action, When "Revert all" is used, Then every still-revertible change in that action group is reverted and the rest are listed as skipped.
- [ ] AC4: Given an agent-created issue or comment, When reverted, Then it is moved to Canceled (issue) or deleted (comment) per policy (proposed; issue deletion is out of scope).
- [ ] AC5 (agent): Given an agent credential, When it calls MCP `revert_action(activity_id)`, Then the revert is approval class `destructive` and goes to the approvals inbox.
## Tenancy & permissions
Writers revert in their workspace; viewers cannot.
## Agent/API surface
MCP `revert_action` (approval-gated for agents).
## Out of scope
Reverting human actions (proposed later), reverting label deletions.
## Test notes
Revert of a state change that set `completed_at`; revert of an assignee who was since removed.

### MVP-35a: Domain events outbox written by triggers
Size M · p1 · area:platform · Depends on: #3, MVP-07 · ADR 0011 (database-engineer)

## User story
As an agent (and as any integration), I want workspace-scoped domain events recorded by the database for every change, so that I can react to changes made through any path, including PostgREST.
## Acceptance criteria
- [ ] AC1: Given issue created, updated (changed fields), state changed, assigned, commented, or mentioned (MVP-37), When committed through any path, Then a database trigger writes an outbox event with `workspace_id`, type, subject, actor, on-behalf-of, via, and causation chain id in the same transaction.
- [ ] AC2: Given a rolled-back transaction, When it aborts, Then no event exists.
- [ ] AC3: Given events, When read by members or agents, Then RLS limits them to their workspace (two-tenant test).
- [ ] AC4: Given retention (proposed 30 days), When exceeded, Then events are purged.
- [ ] AC5 (agent): Given an agent credential with read scope, When it calls MCP `list_events(since, types)`, Then it receives its workspace's events in order with a cursor (customer agents poll in the MVP).
## Tenancy & permissions
Events are tenant data with standard RLS; nobody writes them directly.
## Agent/API surface
MCP `list_events`. Push webhooks to customer agents are Phase 2.
## Out of scope
Dispatching (MVP-35b).
## Test notes
1,000-row bulk change (event volume); events caused by approval execution carry the approval id.

### MVP-35b: Event dispatcher, delivery/retry, scheduled events
Size M · p1 · area:platform · Depends on: MVP-35a · ADR 0011

## User story
As the platform, I want a dispatcher that delivers outbox events to internal consumers with retries, and emits scheduled events like "cycle ending", so that agents and integrations react reliably.
## Acceptance criteria
- [ ] AC1: Given pending events, When the dispatcher runs (woken by pg_cron + pg_net or Vercel Cron per ADR 0011), Then it hands each event to registered consumers and records a delivery row per consumer.
- [ ] AC2: Given a consumer failure, When retried, Then backoff applies and each event is processed at most once per consumer (idempotency key).
- [ ] AC3: Given the dispatcher's database access, When reviewed, Then it uses a dedicated low-privilege role that can read the outbox and write delivery rows only, never tenant tables and never the service role.
- [ ] AC4: Given a cycle whose end date is within the configured window, When the scheduler runs, Then exactly one `cycle_ending` event is emitted per cycle.
- [ ] AC5: Given a consumer bound to workspace W, When dispatching, Then it never receives events of another workspace.
## Tenancy & permissions
Delivery rows inherit the event's workspace.
## Agent/API surface
Feeds agent triggers (MVP-36a) and chat delivery (INT-24); agents observe outcomes via `list_events`.
## Out of scope
Customer webhooks (Phase 2).
## Test notes
Dispatcher crash mid-batch; clock jump; scheduler missed during downtime (catch up once).

### MVP-36a: Agent trigger configuration, matching, loop guard, limits
Size M · p1 · area:agents · Depends on: MVP-33, MVP-35b, AI-03

## User story
As a workspace admin, I want to configure which events and schedules wake each agent, with loop and usage guards, so that agents work by default without running away.
## Acceptance criteria
- [ ] AC1: Given an owner/admin in a web session, When they add a trigger (event type + optional filter on project or issue type, or a schedule) to an agent member, Then matching events create agent runs.
- [ ] AC2: Given a chain where an agent's action triggers another agent, When causation depth exceeds 3 (proposed), Then no run is created and the skip is logged.
- [ ] AC3: Given an event caused by the same agent, When matched, Then it is skipped.
- [ ] AC4: Given the workspace usage limit or the agent's rate limit is reached, When matched, Then the run is recorded as skipped.
- [ ] AC5: Given triggers, When queried by another workspace, Then none are visible; a trigger can only match its own workspace's events.
- [ ] AC6 (agent): Given an agent credential, When it calls MCP `list_my_triggers`, Then it sees its triggers; creating triggers from a non-web credential is privilege class (approval).
## Tenancy & permissions
Owners/admins manage triggers.
## Agent/API surface
`list_my_triggers`; runs execute in MVP-36b.
## Out of scope
Running the agent (MVP-36b); custom agent logic hosted by pm-hub.
## Test notes
Burst of 100 matching events; trigger deleted while runs are queued.

### MVP-36b: Agent run executor under the agent principal
Size M · p1 · area:agents · Depends on: MVP-36a, AI-01

## User story
As a workspace admin, I want built-in agents' triggered runs executed server-side as the agent principal, reusing the assistant runtime, so that event-driven work is attributed, limited, and governed by autonomy policies.
## Acceptance criteria
- [ ] AC1: Given a queued run for a built-in agent, When executed, Then it uses the AI-01 runtime with a minted JWT for the agent principal (cause = trigger and event id) and only the tools its role and scope allow.
- [ ] AC2: Given the agent's autonomy policy, When the run calls a mutating op, Then the registry gate applies (suggested, pending, or direct within limits).
- [ ] AC3: Given a run failure or timeout, When it occurs, Then it is retried at most once and recorded with the error.
- [ ] AC4: Given a run, When complete, Then tokens and outcome are metered against the workspace (AI-03).
- [ ] AC5 (agent): Given a customer-connected agent, When its trigger matches, Then no server-side run happens; the event is available via `list_events` (push is Phase 2).
## Tenancy & permissions
Runs see only their workspace; never the service role.
## Agent/API surface
Runs are themselves agent actions through the registry.
## Out of scope
Push delivery to customer agents.
## Test notes
Run whose agent was removed or disabled; run output containing injection text (INT-10 fixtures).

### MVP-37: Mentions of people and agents
Size M · p1 · area:execution · Depends on: MVP-23, MVP-29b, MVP-35a

## User story
As a team member, I want to @mention people and agents in comments and descriptions, so that I can pull them in; mentioning an agent asks it to act.
## Acceptance criteria
- [ ] AC1: Given I type `@` in a comment or description, When suggestions appear, Then they list only this workspace's people and agents (badged).
- [ ] AC2: Given I mention someone, When saved, Then a `mentioned` event is emitted (MVP-35a) with the mentioned principal.
- [ ] AC3: Given I mention an agent with a request, When saved, Then the agent is invoked (if it has a mention trigger) and acts within its autonomy policy, replying in the thread or creating a suggestion.
- [ ] AC4: Given a mention of a principal from another workspace (typed or forged id), When saved, Then it renders as plain text and no event is emitted.
- [ ] AC5 (agent): Given an agent credential, When it posts `add_comment` with a mention, Then the same event is emitted.
## Tenancy & permissions
Mentions resolve only within the workspace; viewers cannot comment and so cannot mention.
## Agent/API surface
Mentions in `add_comment`/`update_issue` bodies; `get_issue` returns mentions as structured data.
## Out of scope
Notification inbox UI (Slack DMs in Release 2).
## Test notes
Mention of a removed member; mention inside a code block (ignored); mention loops between agents (MVP-36a loop guard).

### MVP-38: Structured issue templates per type
Size M · p1 · area:execution · Depends on: MVP-14

## User story
As an engineer (and as an AI agent), I want stories and bugs to have structured sections, so that both people and agents can read and validate them reliably.
## Acceptance criteria
- [ ] AC1: Given a new story, When created in the UI, Then the description starts from the default story template (User story, Acceptance criteria, Tenancy & permissions, Agent/API surface, Out of scope, Test notes); bugs use Summary, Steps to reproduce, Expected, Actual, Environment, Severity.
- [ ] AC2: Given a story's Acceptance criteria section uses checklist items, When saved, Then `get_issue` returns them as a structured list (text, checked) in addition to the Markdown.
- [ ] AC3: Given a story missing required sections, When saved, Then it saves (no hard block) and shows a "not ready" indicator listing missing sections.
- [ ] AC4 (agent): Given an agent calls `create_issue` with structured sections, When saved, Then the description is rendered from the template and `get_issue` returns the same structure.
## Tenancy & permissions
Templates are global defaults in Phase 1; workspace customization arrives with AI-04 (admins). Writers create; viewers read.
## Agent/API surface
Structured `sections` input/output on `create_issue`, `update_issue`, `get_issue`.
## Out of scope
Custom fields; per-project templates.
## Test notes
Free-form descriptions without headings (no structure, no error); headings inside code blocks; very long AC lists.

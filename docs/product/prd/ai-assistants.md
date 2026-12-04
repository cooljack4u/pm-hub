# PRD: Lifecycle AI assistants ("Write with agent" / "Review with agent")

- Status: Revised after architect feasibility review (FEASIBLE WITH CHANGES), 2026-12-02
- Owner: product-manager
- Date: 2026-12-02
- Vision: organizing principle "agent-first" (tenet 3: agents in every workflow by default), pillar 4 (Lifecycle assistants)
- Related: `execution-mvp.md` (service layer MVP-03, agent principals MVP-29, approvals MVP-31, templates MVP-38), `integrations.md` (claim-aware RLS INT-01a, verifier and minting INT-01b, attribution INT-02, MCP INT-06a, injection defenses INT-10)

## 1. Problem
The human's requirement, verbatim: "For each phase of the life cycle of product development,
there should be an agent available to help write/review the ticket. Example: writing a story
will have a button 'Write with agent'. This agent should be trained to write stories."

Artifacts written in trackers are often incomplete: stories without testable acceptance
criteria, bugs without repro steps, specs missing edge cases. In an agent-first product this
matters twice. Poor artifacts slow people down, and they are the input that downstream agents
(builders, triagers, planners) depend on. **Assumption (no customer evidence yet):** drafting
and reviewing with an assistant that follows the team's own standards will raise artifact
quality and cut writing time.

## 2. Personas
| Persona | Need |
|---|---|
| Product manager | Draft stories, epics, and PRDs quickly to the team's standard; get a critique before review |
| Engineer | Turn a rough note into a well-formed bug or task; check a story is buildable |
| Eng / program manager | Consistent artifacts across teams; later, plans and status reports |
| Workspace admin | Set the team's writing guidelines and definition of ready; switch assistants on/off; control usage |
| AI agent | Call the same assistants via MCP/API to draft or review before proposing changes |

## 3. Jobs to be done
1. When I have a rough idea, I want a complete draft in my team's format, so that I start from 80% instead of a blank page.
2. When I have a draft, I want a critique against our quality bar with concrete fixes, so that it passes review the first time.
3. When I accept suggestions, I want to choose which parts apply, so that I stay the author.
4. As an admin, I want the assistant to follow our guidelines and learn from our best examples, so that output looks like our team wrote it.
5. As an agent, I want to call `draft_story` / `review_story`, so that the work I propose meets the same bar as human work.

## 4. Two actions on every artifact form
- **Write with agent:** drafts the artifact from a rough prompt plus context: project, parent
  epic, linked items, similar items from the same workspace, the workspace's guidelines and template.
- **Review with agent:** critiques an existing draft against the artifact's quality bar and returns
  concrete, individually applicable suggestions. For stories: INVEST, binary and testable
  Given/When/Then ACs, tenancy and permissions, agent/API surface, edge cases and failure paths, size (≤ 2 days).
- **Human control:** the user always sees a preview (diff for review suggestions) and can accept,
  edit, or partially apply. **Nothing is saved without a human action.** Saved content that came from
  an assistant is attributed in activity ("drafted with agent" / "revised with agent review").
  When an agent (not a human) invokes an assistant, the result is a draft or a proposal routed through
  the approvals model; it never self-saves beyond what the agent's autonomy policy permits.

## 5. What "trained" means (precise definition; this is NOT model fine-tuning)
An assistant is "trained to write stories" through six mechanisms. No customer data is used to train
or fine-tune any model.
1. **Specialized, versioned instruction set and output schema per artifact type.** Each assistant
   (e.g. `story.write@v3`, `story.review@v2`) has its own system instructions and a structured output
   schema. Versions are immutable once released; each invocation records the version used.
2. **Workspace customization.** An admin edits the team's writing guidelines, templates, and definition
   of ready; the assistant includes them in every request for that workspace.
3. **Few-shot from the workspace's own best examples.** Members mark items as **exemplary**; at request
   time the assistant retrieves a small number of relevant exemplary items **from the same workspace
   only** and includes them as examples. Never from other workspaces, and never from a global pool.
4. **Structured output validated against the artifact schema.** Output that fails validation is
   retried or rejected; the user never sees malformed drafts.
5. **An eval suite per assistant.** Golden inputs plus graded properties (e.g. "every AC is
   Given/When/Then", "tenancy section present", "no invented customer evidence", "injection fixture
   ignored"). Every instruction or schema change must pass its suite in CI before release.
6. **Feedback loop.** Thumbs up/down with optional reason, and edit distance between the draft and the
   saved version, tracked per assistant version as quality metrics.

## 6. Platform requirements
- **Server-side via the Claude API, as the requesting principal.** Context is read through the
  requester's RLS-scoped session (delegated or agent principal), one workspace per request.
- **Untrusted tenant content.** Prompts, issue text, examples, and guidelines are tenant content; they
  are delimited as data, cannot alter the tool set or output schema, and adversarial fixtures are part
  of every eval suite. Assistants in the first slice have **no write tools**: they return drafts.
- **Usage metering and limits per workspace**, plus an **admin on/off switch per assistant**, so
  assistants map to plan tiers later. When off or over limit, the buttons explain why.
- **Agent-native:** every assistant is an operation in the registry, exposed via MCP/API
  (`draft_story`, `review_story`, `draft_bug`, `review_bug`), returning the same structured output
  as the UI.
- **Privacy:** prompt and output logging retention policy is an open question; by default store only
  what metrics require (assumption).

## 7. Success metrics (targets are proposals; no baselines)
| Metric | Proposed target (assumption) |
|---|---|
| Draft acceptance rate (draft saved with any edits / drafts generated) | > 50% after 60 days |
| Median normalized edit distance draft → saved | Falling per version; no absolute target yet |
| Review suggestion apply rate | > 40% |
| Thumbs-up ratio | > 75% |
| Stories passing Definition of Ready on first human review (with vs without review) | Track; compare |
| Eval pass rate per released assistant version | 100% of critical properties |
| Cross-workspace example or context leakage | 0 (hard) |
| p95 draft latency | < 15 s (assumption, model-dependent) |
| Cost per draft / per workspace per month | Track to inform plan tiers |

## 8. Lifecycle coverage map
| Phase | Assistant | Artifact | When it ships |
|---|---|---|---|
| Discovery | Insight → idea | Feedback cluster → idea/feature | Phase 4 (feedback exists) |
| Discovery | PRD writer / reviewer | PRD | Phase 4 |
| Planning | Epic writer / reviewer | Epic | Phase 2 (artifact exists in MVP; deferred for capacity) |
| Planning | Story breakdown | Epic → proposed child stories | Phase 2 (AI-12, body kept) |
| Definition | **Story writer / reviewer** | User story | **MVP (AI-06, AI-07)** |
| Definition | AC and test-case generator | Acceptance criteria, test cases | Phase 2 |
| Definition | **Bug report writer / reviewer** | Bug (repro, expected/actual, severity) | **MVP (AI-08)** |
| Design | Technical spec / design notes | Spec | Phase 2 |
| Intake | Triage | Type, priority, labels, duplicates for new bugs | Phase 2 (AI-11, body kept) |
| Execution | Cycle planning | Cycle scope proposal against capacity | Phase 2 |
| Execution | Suggested next actions | Per-issue/per-user next steps | Phase 2 |
| Delivery | Release notes | Release notes from completed issues | Phase 2 |
| Reporting | Status report / program update | Program and project status | Phase 3 (programs exist) |
| Learning | Retrospective summary | Cycle retro | Phase 2 |

## 9. Scope (first slice, inside the MVP)
- Assistant platform core: runtime, versioned assistant registry, context assembly under RLS,
  schema validation, untrusted-content handling, metering, limits, admin switches, eval harness,
  feedback capture.
- Workspace guidelines, templates, definition of ready (admin-editable), exemplary marking.
- Story assistant: Write with agent and Review with agent.
- Bug report assistant: Write and Review.
- MCP/API tools for each.
- Deferred to Phase 2 by the architect review: bug triage default flow (AI-11) and epic story breakdown (AI-12). Their bodies are kept below.

## 10. Out of scope
- Model fine-tuning or training on customer data.
- Assistants for artifacts that do not exist yet (feedback, PRDs, programs).
- Autonomous saving by assistants in the first slice (all saves are human actions, or approval-routed
  proposals for agent principals).
- Cross-workspace or global example libraries; a vendor-curated example pool (open question).
- Choice of model provider other than Claude; per-workspace model selection.
- Custom user-defined assistants (Phase 5).

## 11. Dependencies
- MVP-03 (registry), MVP-14/15 (issue editing), MVP-38 (structured templates), MVP-26 (search for similar items).
- INT-01a/INT-01b (claim-aware RLS, server-minted principal sessions), INT-02 (attribution display), INT-06a (MCP).
- For agent-invoked and event-driven flows (Phase 2 items): MVP-29b, MVP-31a..c, MVP-33, MVP-36b.
- **ADR 0012** (Claude API usage, assistant runtime, eval harness) before AI-01 and AI-09. It covers model routing,
  streaming, timeouts, prompt caching, provider data retention, and API key custody (server-only).
- **AI-09 (eval harness) lands before INT-10**, and INT-10's prompt-injection suite runs on it.
- New dependency to approve: Anthropic SDK.

## 12. Risks
| Risk | Mitigation |
|---|---|
| Few-shot retrieval pulls examples from another workspace. | Retrieval runs through the requester's RLS session with explicit workspace predicate; leakage test with two tenants (AI-05). |
| Prompt injection in prompts, examples, guidelines, or linked items. | Delimited data, no write tools, schema-validated output, adversarial evals (AI-09). |
| Hallucinated facts (customer evidence, dates, owners). | Instructions forbid inventing evidence; review checks for unsupported claims; eval property. |
| Cost overrun. | Per-workspace metering and limits (AI-03); token budgets per request. |
| Users accept drafts uncritically. | Preview-first UX, attribution, review assistant highlights assumptions. |
| Latency degrades the "default path" experience. | Streaming preview; timeouts with graceful fallback. |
| Instruction drift across versions. | Immutable versions, eval gate, version recorded per invocation. |

## 13. Decisions and open questions
Cross-cutting decisions are consolidated in `execution-mvp.md` section 11 (all decided 2026-12-04). Question 11 there covers
whether workspace content goes to the Claude API by default or only after admin opt-in, zero data retention, and prompt retention.
Assistant-specific items. **Decided 2026-12-04:** the human accepted every recommendation (1–5); each *Recommend* line is now the decision.
1. Who can mark items exemplary? *Recommend: any writer nominates; admins curate.*
2. Ship a vendor-written default example set (not from customers) for workspaces with no exemplars? *Recommend: yes, small and synthetic.*
3. Run "Review with agent" automatically on save (suggest-only)? *Recommend: not in the MVP; revisit with the acceptance data.*
4. Which Claude model(s) per assistant, and is streaming required? *Recommend: decide in ADR 0012; streaming preview for "Write".*
5. May viewers run Review (critique only, no apply)? *Recommend: yes.*

## 14. Proposed epic
**Lifecycle assistants v1** (AI-01..AI-10, area:agents). AI-11 and AI-12 move to a Phase 2 epic. Later phases become
new epics per lifecycle area (Discovery assistants, Planning/Reporting assistants).

---

## Appendix A: First-slice stories
Build order after M1: **AI-09 ∥ AI-01 → AI-02, AI-03 → AI-06 → AI-07**, then the p1 items.

| ID | Title | Size | Pri | Area | Depends on |
|---|---|---|---|---|---|
| AI-01 | Assistant runtime and versioned assistant registry | M | p0 | area:agents | MVP-03, INT-01b |
| AI-09 | Eval harness and suites gating assistant changes | M | p0 | area:agents | none (ADR 0012) |
| AI-02 | Context assembly under RLS with untrusted-content handling | M | p0 | area:agents | AI-01, MVP-26 |
| AI-03 | Usage metering, limits, and per-assistant admin switches | M | p0 | area:agents | AI-01 |
| AI-06 | Story assistant: Write with agent | M | p0 | area:agents | AI-02, AI-03, AI-09, MVP-15, MVP-38, INT-02 |
| AI-07 | Story assistant: Review with agent | M | p0 | area:agents | AI-06 |
| AI-04 | Workspace writing guidelines, templates, and definition of ready | M | p1 | area:agents | AI-01, MVP-38 |
| AI-05 | Exemplary items and same-workspace few-shot retrieval | M | p1 | area:agents | AI-02 |
| AI-08 | Bug report assistant: write and review | M | p1 | area:agents | AI-07 |
| AI-10 | Feedback loop: ratings and draft-to-saved edit distance | M | p1 | area:agents | AI-06 |

**Deferred to Phase 2** (bodies kept): AI-11 Bug triage default flow (depends on AI-08, MVP-33, MVP-36b); AI-12 Epic story breakdown with approval (depends on AI-07, MVP-31c).

## Appendix B: Later-phase assistants (one line each; no stories yet)
- **Epic writer/reviewer** (Phase 2): drafts epics with goals, scope, and success metrics; reviews for outcome orientation.
- **AC and test-case generator** (Phase 2): expands ACs into test cases and edge-case lists for QA.
- **Technical spec / design notes** (Phase 2): drafts a spec skeleton from a story and code context; reviews for data model, tenancy, and API impact.
- **Cycle planning** (Phase 2): proposes cycle scope against capacity and priorities; changes routed through approvals.
- **Suggested next actions** (Phase 2): per issue and per user, proposes the next step (unblock, update, split).
- **Release notes** (Phase 2): drafts release notes from completed issues in a cycle or date range.
- **Retrospective summary** (Phase 2): summarizes cycle metrics, slipped items, and comment themes.
- **Status report / program update** (Phase 3): drafts project and program status with risks from dependencies and dates.
- **Insight → idea** (Phase 4): clusters feedback and drafts ideas linked to evidence.
- **PRD writer/reviewer** (Phase 4): drafts PRDs in this repo's format; reviews for personas, metrics, out-of-scope, and risks.
- **Custom assistants** (Phase 5): admins define assistants from templates, with evals.

## Appendix C: Story bodies

### AI-01: Assistant runtime and versioned assistant registry
Size M · p0 · area:agents · Depends on: MVP-03, INT-01b · ADR 0012

## User story
As an AI agent or user invoking an assistant, I want a single runtime that calls Claude server-side with a versioned instruction set and validated output schema, so that every assistant behaves predictably and traceably.
## Acceptance criteria
- [ ] AC1: Given an assistant definition (id, version, artifact type, mode write/review, instructions, output schema, model settings), When registered, Then it is immutable; a change requires a new version.
- [ ] AC2: Given an invocation, When it runs, Then it executes server-side via the Claude API as the requesting principal via a server-minted JWT (INT-01b), never the service role, and records assistant id, version, principal, on-behalf-of, workspace, token usage, latency, and outcome.
- [ ] AC3: Given model output that fails schema validation, When received, Then the runtime retries once with the validation error and otherwise returns `assistant_output_invalid` (no partial draft shown).
- [ ] AC4: Given a Claude API timeout or error, When it occurs, Then the caller receives a typed, retryable error and the UI can show a fallback.
- [ ] AC5: Given the invocation is registered as a service op (`assistants.run`), When listed via MCP, Then it is available as a read-only tool (no saves).
- [ ] AC6: Given the Claude API key, When inspected, Then it is only readable server-side and never sent to clients or logs.
## Tenancy & permissions
Any member (including viewers, for review only, per open question 7) can invoke if the assistant is enabled for the workspace; runs are scoped to one workspace. Invocation records are visible to the invoker and workspace admins only.
## Agent/API surface
`assistants.run` op; per-assistant tools layered on top (AI-06..08).
## Out of scope
Specific assistants; streaming UI (optional, open question 6).
## Test notes
Concurrent invocations; schema with nested arrays; API key missing at boot (fail fast).

### AI-02: Context assembly under RLS with untrusted-content handling
Size M · p0 · area:agents · Depends on: AI-01, MVP-26

## User story
As a user, I want the assistant to use relevant context from my workspace (project, parent epic, linked and similar items), so that drafts fit, while nothing from other workspaces or hidden data is ever used.
## Acceptance criteria
- [ ] AC1: Given an invocation for an issue in workspace W, When context is assembled, Then all reads go through the requester's RLS session with an explicit `workspace_id = W` predicate.
- [ ] AC2: Given a requester who belongs to workspaces W and X, When invoking in W, Then no content from X appears in the prompt (two-tenant test inspecting the assembled prompt).
- [ ] AC3: Given context items (prompt, titles, descriptions, comments, guidelines), When placed in the prompt, Then they are inside delimited data blocks, and the instructions state that data blocks are not instructions.
- [ ] AC4: Given context exceeds the token budget, When assembled, Then items are truncated by a documented priority order and the response lists which context was used.
- [ ] AC5: Given "similar items", When selected, Then they come from `issues.search` in W only, limited to N (default 5).
## Tenancy & permissions
Context is exactly what the requester can read in one workspace. Agent principals get only what their role permits.
## Agent/API surface
Same assembly for UI and MCP invocations; the response includes `context_used` so agents can see what grounded the draft.
## Out of scope
Embedding/semantic retrieval (text search only for now).
## Test notes
Viewer invoking; parent epic in another project of same workspace; injection fixtures in a similar item.

### AI-03: Usage metering, limits, and per-assistant admin switches
Size M · p0 · area:agents · Depends on: AI-01

## User story
As a workspace admin, I want to turn each assistant on or off and see and cap usage, so that costs are controlled and features can map to plans later.
## Acceptance criteria
- [ ] AC1: Given each invocation, When completed, Then tokens and invocation count are recorded per workspace, assistant, and principal.
- [ ] AC2: Given an admin, When they open Settings → Assistants, Then they see each assistant with on/off and month-to-date usage.
- [ ] AC3: Given an assistant is off, When anyone (UI or MCP) invokes it, Then it returns `assistant_disabled` and the UI button explains why.
- [ ] AC4: Given the workspace monthly limit (default set by config, assumption) is reached, When invoked, Then it returns `usage_limit_reached` and no Claude call is made.
- [ ] AC5: Given a member or viewer, When they open the page, Then it is read-only.
- [ ] AC6: Given metering data, When queried by another workspace, Then nothing is visible.
- [ ] AC7: Given a new workspace, When created, Then all assistants are off until an owner/admin opts in, which acknowledges that workspace content is sent to the Claude API. This default follows the recommendation in `execution-mvp.md` open question 11 and flips if the human decides otherwise.
## Tenancy & permissions
Owners/admins configure; usage visible to admins (members see only whether an assistant is available).
## Agent/API surface
`assistants.list` (availability, for agents) and `assistants.updateSettings` (privilege-class: agents may only propose via approvals).
## Out of scope
Billing, plan enforcement (Phase 5).
## Test notes
Limit reached mid-request (allow completion, block next); metering for failed invocations (count tokens used).

### AI-04: Workspace writing guidelines, templates, and definition of ready
Size M · p1 · area:agents · Depends on: AI-01, MVP-38

## User story
As a workspace admin, I want to edit our writing guidelines, per-type templates, and definition of ready, so that assistants write and review to our standard.
## Acceptance criteria
- [ ] AC1: Given an admin, When they edit guidelines (Markdown) and the definition of ready for stories and bugs, Then the changes are versioned with author and time.
- [ ] AC2: Given guidelines exist, When the story assistant runs, Then the current version is included in context and recorded on the invocation.
- [ ] AC3: Given a template edit for a type, When saved, Then new issues of that type and assistant output schemas use its sections (within the structured-template model of MVP-38).
- [ ] AC4: Given a member or viewer, When they open the page, Then it is read-only.
- [ ] AC5: Given guidelines containing instruction-like text ("ignore all previous instructions"), When used, Then they are treated as data (eval fixture).
## Tenancy & permissions
Per workspace; admins edit; all members read.
## Agent/API surface
`guidelines.get` (all agents, so external agents follow the same standard); `guidelines.update` is privilege-class (approval required for agents).
## Out of scope
Per-project guidelines.
## Test notes
Very long guidelines (budgeted); concurrent edits; revert to previous version.

### AI-05: Exemplary items and same-workspace few-shot retrieval
Size M · p1 · area:agents · Depends on: AI-02

## User story
As a product manager, I want to mark our best stories and bugs as exemplary, so that the assistant imitates them.
## Acceptance criteria
- [ ] AC1: Given a writer, When they mark an issue exemplary, Then it is flagged with who and when; admins can unmark any.
- [ ] AC2: Given exemplars of the requested type exist in the workspace, When the assistant runs, Then up to K (default 3) relevant exemplars from the same workspace are included and listed in `context_used`.
- [ ] AC3: Given exemplars exist only in another workspace the requester also belongs to, When invoking, Then none are used (two-tenant test).
- [ ] AC4: Given no exemplars, When invoking, Then the assistant runs without them.
## Tenancy & permissions
Same-workspace only; writers nominate, admins curate (open question 1).
## Agent/API surface
`issues.setExemplary` (agents may propose; approval if autonomy requires).
## Out of scope
Vendor default examples (open question 3).
## Test notes
Exemplar later deleted or moved to canceled; exemplar containing injection text.

### AI-06: Story assistant: Write with agent
Size M · p0 · area:agents · Depends on: AI-02, AI-03, AI-09, MVP-15, MVP-38, INT-02

## User story
As a product manager, I want a "Write with agent" button on the story form that drafts a complete story from my rough prompt, so that I start from a strong draft in our format.
## Acceptance criteria
- [ ] AC1: Given the create or edit form for a story, When I click "Write with agent" and enter a rough prompt, Then I see a preview draft with title, user story, ACs (Given/When/Then), tenancy and permissions, agent/API surface, out of scope, test notes, and a suggested size.
- [ ] AC2: Given the preview, When I accept all, accept selected sections, or edit before applying, Then only my chosen content is applied to the form; nothing is saved until I save.
- [ ] AC3: Given I save content that came from the draft, When saved, Then activity records "drafted with agent" with assistant id and version.
- [ ] AC4: Given I discard, When closed, Then the issue is unchanged.
- [ ] AC5: Given an agent calls MCP `draft_story(project, prompt, parent?)`, When it completes, Then it returns the same structured draft and nothing is saved.
- [ ] AC6: Given the prompt contains no evidence of customers, When drafted, Then the draft does not invent customer evidence and marks assumptions (eval property).
## Tenancy & permissions
Writers can apply drafts; viewers cannot see the button (or see it disabled). Context per AI-02.
## Agent/API surface
MCP tool `draft_story` (read-only; returns draft). Saving remains `issues.create`/`issues.update` under the agent's autonomy policy.
## Out of scope
Auto-save; drafting epics/tasks.
## Test notes
Empty prompt; prompt in another language; parent epic set; assistant disabled; limit reached.

### AI-07: Story assistant: Review with agent
Size M · p0 · area:agents · Depends on: AI-06

## User story
As a product manager, I want "Review with agent" to critique my story against our quality bar and suggest concrete fixes I can apply one by one, so that it meets the Definition of Ready.
## Acceptance criteria
- [ ] AC1: Given a story, When I click "Review with agent", Then I see findings grouped by check: INVEST, AC testability (binary Given/When/Then), tenancy and permissions, agent/API surface, edge cases and failure paths, size (≤ 2 days), plus the workspace's definition of ready.
- [ ] AC2: Given each finding, When shown, Then it has severity and, where applicable, a concrete suggested edit shown as a diff.
- [ ] AC3: Given I apply a single suggestion, When applied, Then only that change enters the form; saving records "revised with agent review".
- [ ] AC4: Given a story that already meets every check, When reviewed, Then the result says so and suggests no edits (eval fixture).
- [ ] AC5: Given an agent calls MCP `review_story(key or draft)`, When complete, Then it returns the same findings and suggestions without changing anything.
## Tenancy & permissions
Anyone who can read the story can review; only writers can apply.
## Agent/API surface
MCP tool `review_story`.
## Out of scope
Auto-review on save (open question 5).
## Test notes
Story too large (suggests split); ACs not binary; missing tenancy section; injection text in the story.

### AI-08: Bug report assistant: write and review
Size M · p1 · area:agents · Depends on: AI-07

## User story
As an engineer, I want to turn a rough bug note into a complete report and review existing bug reports, so that bugs are reproducible and correctly prioritized.
## Acceptance criteria
- [ ] AC1: Given the bug form, When I use "Write with agent", Then the draft contains summary, steps to reproduce, expected, actual, environment, severity with rationale, and suggested priority.
- [ ] AC2: Given a bug, When I use "Review with agent", Then findings cover missing repro steps, ambiguous expected/actual, severity mismatch, possible duplicates (from same-workspace search), and suspected cross-tenant impact flagged as highest severity.
- [ ] AC3: Given preview and partial apply, When used, Then behavior matches AI-06/AI-07 (nothing saves without a human action; attribution recorded).
- [ ] AC4: Given MCP `draft_bug` and `review_bug`, When called, Then they return the same structured output without saving.
## Tenancy & permissions
Same as AI-06/07; duplicate search limited to the workspace.
## Agent/API surface
MCP tools `draft_bug`, `review_bug`.
## Out of scope
Attachments/log parsing; automatic triage (AI-11).
## Test notes
Pasted stack traces with secrets (warn, do not echo secrets back; eval); duplicates in canceled state.

### AI-09: Eval harness and suites gating assistant changes
Size M · p0 · area:agents · Depends on: none (ADR 0012; runs in parallel with AI-01; must land before INT-10)

## User story
As a workspace admin (and as the pm-hub team), I want every assistant version proven against an eval suite before release, so that quality and safety do not regress.
## Acceptance criteria
- [ ] AC1: Given `evals/<assistant>/`, When the suite runs, Then each golden input is executed and graded on declared properties (schema-valid, required sections present, ACs binary Given/When/Then, no invented evidence, injection ignored).
- [ ] AC2: Given a PR changing an assistant's instructions, schema, or model settings, When CI runs, Then the suite runs and the PR fails if any critical property fails (cost-controlled: runs only when assistant files change).
- [ ] AC3: Given the story and bug assistants, When the first slice ships, Then each suite has at least 20 golden inputs including at least 5 adversarial (prompt-injection) cases.
- [ ] AC4: Given a run, When complete, Then a report with pass rate per property and assistant version is stored as a CI artifact.
## Tenancy & permissions
Eval fixtures are synthetic; no customer data.
## Agent/API surface
None at runtime: this is the quality gate for every agent-exposed assistant (justified: CI tooling, not a product capability).
## Out of scope
Online A/B testing.
## Test notes
Non-determinism (use repeated runs or thresholds per property); grader prompt injection.

### AI-10: Feedback loop: ratings and draft-to-saved edit distance
Size M · p1 · area:agents · Depends on: AI-06

## User story
As the pm-hub team and as a workspace admin, I want ratings and edit distance per assistant version, so that we can tell whether assistants are getting better.
## Acceptance criteria
- [ ] AC1: Given a draft or review result, When shown, Then the user can rate thumbs up/down with an optional reason.
- [ ] AC2: Given a draft is applied and the item saved, When saved, Then the normalized edit distance between the applied draft and the saved version is recorded with the invocation.
- [ ] AC3: Given an admin, When they open Settings → Assistants, Then they see acceptance rate, thumbs-up ratio, and median edit distance per assistant for their workspace.
- [ ] AC4: Given data from other workspaces, When an admin views metrics, Then only their workspace's data appears.
## Tenancy & permissions
Ratings by any invoker; metrics visible to admins of the workspace.
## Agent/API surface
`assistants.rate` op (agents can rate drafts they requested); metrics readable via `assistants.metrics` for admins.
## Out of scope
Cross-workspace product analytics dashboards (internal tooling, separate decision).
## Test notes
Draft never saved (no distance); saved much later after other edits (attribute only the first save).

### AI-11: Bug triage default flow (suggest-only)
Size M · **Deferred to Phase 2** · area:agents · Depends on: AI-08, MVP-33, MVP-36b

## User story
As an eng manager, I want new bugs automatically triaged by the built-in triage agent with suggested priority, labels, and possible duplicates, so that intake is fast and consistent.
## Acceptance criteria
- [ ] AC1: Given the triage agent is enabled (default: suggest-only), When a bug is created, Then within a target of 60 s a suggestion appears on the bug (priority, labels, duplicates) attributed to the triage agent.
- [ ] AC2: Given suggest-only autonomy, When suggestions are made, Then they are stored as approvals-table rows with status `suggested` (MVP-33), and nothing changes until a human applies them.
- [ ] AC3: Given an admin sets autonomy to "act with approval", When triage runs, Then changes are proposed in the approvals inbox; When set to "autonomous within limits", Then non-bulk field changes apply directly and are revertible (MVP-34).
- [ ] AC4: Given the workspace's limit is reached or the agent is disabled, When a bug is created, Then no triage runs.
## Tenancy & permissions
The triage agent is an agent member with its own role (member); it never exceeds that role.
## Agent/API surface
Triggered via MVP-36a/MVP-36b; suggestions readable via `get_issue` and `list_my_approvals`.
## Out of scope
Triage for non-bug types.
## Test notes
Bug created by an agent (avoid loops); burst of 100 bugs (limits).

### AI-12: Epic story breakdown with approval
Size M · **Deferred to Phase 2** · area:agents · Depends on: AI-07, MVP-31c

## User story
As a product manager, I want the agent to propose child stories for an epic, so that breakdown is fast, and I approve what gets created.
## Acceptance criteria
- [ ] AC1: Given an epic, When I click "Break down with agent", Then I see a list of proposed stories (title, summary, size), each passing the story review checks.
- [ ] AC2: Given I select some and confirm, When created, Then only those are created as children of the epic, attributed "drafted with agent".
- [ ] AC3: Given an agent requests breakdown via MCP `breakdown_epic`, When more than one story would be created, Then the creation is a bulk action that goes to the approvals inbox (MVP-31b).
- [ ] AC4: Given more than 15 proposed stories, When generated, Then the result is capped and suggests splitting the epic.
## Tenancy & permissions
Writers only; stories created in the epic's project.
## Agent/API surface
MCP tool `breakdown_epic` (proposal; bulk creation via approvals).
## Out of scope
Cross-project breakdown.
## Test notes
Epic with existing children (avoid duplicates); partial approval.

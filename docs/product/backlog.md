# pm-hub MVP backlog: PRD ID to GitHub issue mapping

Generated 2026-12-04 from the three PRDs in `docs/product/prd/` after the human approved every recommendation in `execution-mvp.md` section 11 (Q1 to Q12) and `ai-assistants.md` section 13 (Q1 to Q5). Issues live in `cooljack4u/pm-hub`. Rows within each milestone are in build (dependency) order. Deferred or dropped items (MVP-17, MVP-25, MVP-27, MVP-28, INT-11, AI-11, AI-12, INT-30) are not filed. MVP-10 is replaced by the existing issue #3.

## Epics

| Epic | Issue | Stories |
|---|---|---|
| Execution MVP | #8 | 25 |
| Agent platform and agent access | #9 | 21 |
| Claude.ai connector | #10 | 9 |
| Lifecycle assistants v1 | #11 | 10 |
| Chat core + Slack (Release 2) | #12 | 17 |

## M1 critical path

#3 (RLS hardening) in parallel with #13 (MVP-01), then: #14 (MVP-02) -> #15 (MVP-03) -> #16 (INT-01a) -> #17 (INT-01b) -> #18 (MVP-04) -> #19 (MVP-05) -> #20 (INT-12) -> #21 (INT-06a) -> #22 (MVP-06) -> #23 (MVP-07) -> #24 (MVP-08).

Per the PRD, MVP-02 and MVP-03 can run in parallel; INT-01a also needs #3.

## M1: human + Claude agent end to end (12 stories)

| # | PRD ID | Issue | Title | Size | Priority | Epic | Depends on |
|---|---|---|---|---|---|---|---|
| 0 | (MVP-10) | #3 | RLS and integrity hardening (existing issue) | n/a | p0 | n/a | none |
| 1 | MVP-01 | #13 | Supabase clients and session refresh via proxy.ts | S | p0 | Execution MVP (#8) | none |
| 2 | MVP-02 | #14 | Email/password sign-up, sign-in, sign-out | M | p0 | Execution MVP (#8) | #13 (MVP-01) |
| 3 | MVP-03 | #15 | Shared domain service layer and operation registry | M | p0 | Execution MVP (#8) | #13 (MVP-01) |
| 4 | INT-01a | #16 | Claim-aware RLS helpers and attribution columns (DB) | M | p0 | Agent platform and agent access (#9) | #3, #15 (MVP-03) |
| 5 | INT-01b | #17 | Credential verifier, JWT-minting module, service context (app) | M | p0 | Agent platform and agent access (#9) | #16 (INT-01a) |
| 6 | MVP-04 | #18 | Create a workspace and first-run onboarding | M | p0 | Execution MVP (#8) | #14 (MVP-02), #15 (MVP-03), #17 (INT-01b) |
| 7 | MVP-05 | #19 | Workspace-scoped app shell, routing, and switcher | M | p0 | Execution MVP (#8) | #18 (MVP-04) |
| 8 | INT-12 | #20 | Personal API tokens | M | p0 | Agent platform and agent access (#9) | #17 (INT-01b), #19 (MVP-05) |
| 9 | INT-06a | #21 | MCP Streamable HTTP endpoint exposing registry ops | M | p0 | Agent platform and agent access (#9) | #17 (INT-01b), #20 (INT-12) |
| 10 | MVP-06 | #22 | Create and list projects | M | p0 | Execution MVP (#8) | #19 (MVP-05), #21 (INT-06a) |
| 11 | MVP-07 | #23 | Create an issue | M | p0 | Execution MVP (#8) | #22 (MVP-06) |
| 12 | MVP-08 | #24 | Project issue list view | M | p0 | Execution MVP (#8) | #23 (MVP-07) |

## M2: Claude.ai OAuth connector (6 stories)

| # | PRD ID | Issue | Title | Size | Priority | Epic | Depends on |
|---|---|---|---|---|---|---|---|
| 1 | INT-00 | #25 | Spike: can Supabase's OAuth 2.1 server serve the Claude connector? | S | p0 | Claude.ai connector (#10) | #17 (INT-01b) |
| 2 | INT-03 | #26 | OAuth discovery metadata and client registration | M | p0 | Claude.ai connector (#10) | #25 (INT-00) |
| 3 | INT-04a | #27 | Authorize endpoint: PKCE, redirect validation, code issuance | M | p0 | Claude.ai connector (#10) | #26 (INT-03) |
| 4 | INT-04b | #28 | Consent UI: workspace and scope picker, CSRF, frame-ancestors | M | p0 | Claude.ai connector (#10) | #27 (INT-04a), #19 (MVP-05) |
| 5 | INT-05 | #29 | OAuth token, refresh rotation, and revocation | M | p0 | Claude.ai connector (#10) | #27 (INT-04a) |
| 6 | INT-14 | #30 | "Connect Claude" setup page | S | p1 | Claude.ai connector (#10) | #21 (INT-06a) |

## MVP (after M1) (47 stories)

| # | PRD ID | Issue | Title | Size | Priority | Epic | Depends on |
|---|---|---|---|---|---|---|---|
| 1 | INT-06b | #31 | Per-credential rate limiting (Postgres token bucket) | S | p0 | Agent platform and agent access (#9) | #21 (INT-06a) |
| 2 | INT-09 | #32 | Dependency service op and `link_dependency` tool | S | p2 | Claude.ai connector (#10) | #21 (INT-06a) |
| 3 | MVP-29a | #33 | Agent principals in the database (agents table, profiles.kind, guards) | M | p0 | Agent platform and agent access (#9) | #3, #16 (INT-01a) |
| 4 | MVP-29b | #34 | Add agent members: Auth Admin module, roster, assignee badges | M | p0 | Agent platform and agent access (#9) | #33 (MVP-29a), #19 (MVP-05) |
| 5 | MVP-30 | #35 | Agent member credentials | M | p0 | Agent platform and agent access (#9) | #34 (MVP-29b), #21 (INT-06a) |
| 6 | MVP-31a | #36 | Approvals table, state machine, and `decide_approval` with web-session check | M | p0 | Agent platform and agent access (#9) | #15 (MVP-03), #16 (INT-01a) |
| 7 | MVP-31b | #37 | Registry approval gate: canonical input, hash, preview, `approval_required` | M | p0 | Agent platform and agent access (#9) | #36 (MVP-31a) |
| 8 | MVP-31c | #38 | Approval executor: re-validate, re-authorize, version checks, exactly-once | M | p0 | Agent platform and agent access (#9) | #37 (MVP-31b) |
| 9 | MVP-32 | #39 | Approvals inbox | M | p0 | Agent platform and agent access (#9) | #38 (MVP-31c) |
| 10 | MVP-33 | #40 | Autonomy policies per agent and action | M | p1 | Agent platform and agent access (#9) | #38 (MVP-31c), #34 (MVP-29b) |
| 11 | MVP-35a | #41 | Domain events outbox written by triggers | M | p1 | Agent platform and agent access (#9) | #3, #23 (MVP-07) |
| 12 | MVP-35b | #42 | Event dispatcher, delivery/retry, scheduled events | M | p1 | Agent platform and agent access (#9) | #41 (MVP-35a) |
| 13 | MVP-09 | #43 | Magic link sign-in and password reset | M | p1 | Execution MVP (#8) | #14 (MVP-02) |
| 14 | MVP-11 | #44 | Invitations data model and accept RPC | M | p0 | Execution MVP (#8) | #3 |
| 15 | MVP-12 | #45 | Invite members and accept an invitation | M | p0 | Execution MVP (#8) | #19 (MVP-05), #44 (MVP-11) |
| 16 | MVP-13 | #46 | Member roster, role changes, removal, and leaving | M | p1 | Execution MVP (#8) | #19 (MVP-05), #3 |
| 17 | INT-13 | #47 | Connected agents and tokens admin page | M | p1 | Agent platform and agent access (#9) | #29 (INT-05), #20 (INT-12), #46 (MVP-13), #35 (MVP-30) |
| 18 | MVP-14 | #48 | Issue detail page with title and description editing | M | p0 | Execution MVP (#8) | #24 (MVP-08) |
| 19 | INT-02 | #49 | Attribution badges and attribution fields in MCP output | S | p0 | Agent platform and agent access (#9) | #16 (INT-01a), #48 (MVP-14) |
| 20 | INT-07 | #50 | Agent-friendly inputs: key and name resolution in all tools | M | p0 | Agent platform and agent access (#9) | #21 (INT-06a), #48 (MVP-14) |
| 21 | MVP-15 | #51 | Edit issue properties | M | p0 | Execution MVP (#8) | #48 (MVP-14) |
| 22 | MVP-16 | #52 | Parent issues and sub-issues | S | p1 | Execution MVP (#8) | #51 (MVP-15) |
| 23 | MVP-18 | #53 | Board view with drag between states and reorder | M | p1 | Execution MVP (#8) | #51 (MVP-15) |
| 24 | MVP-19 | #54 | Manage workspace labels | S | p1 | Execution MVP (#8) | #19 (MVP-05) |
| 25 | MVP-20 | #55 | Apply labels to issues | S | p1 | Execution MVP (#8) | #51 (MVP-15), #54 (MVP-19) |
| 26 | MVP-21 | #56 | Cycles: create, edit, list, progress | M | p1 | Execution MVP (#8) | #22 (MVP-06) |
| 27 | MVP-22 | #57 | Assign issues to cycles | S | p1 | Execution MVP (#8) | #51 (MVP-15), #56 (MVP-21) |
| 28 | MVP-23 | #58 | Comments on issues | M | p1 | Execution MVP (#8) | #3, #48 (MVP-14), #49 (INT-02) |
| 29 | MVP-24 | #59 | Complete activity history and issue timeline | M | p1 | Execution MVP (#8) | #51 (MVP-15), #55 (MVP-20), #58 (MVP-23), #16 (INT-01a) |
| 30 | MVP-34 | #60 | Revert agent field changes | M | p1 | Agent platform and agent access (#9) | #59 (MVP-24), #49 (INT-02) |
| 31 | MVP-26 | #61 | Workspace search | M | p1 | Execution MVP (#8) | #48 (MVP-14) |
| 32 | INT-08 | #62 | Claude connector core tool set and end-to-end conformance | M | p0 | Claude.ai connector (#10) | #28 (INT-04b), #29 (INT-05), #50 (INT-07), #56 (MVP-21), #58 (MVP-23), #61 (MVP-26) |
| 33 | MVP-37 | #63 | Mentions of people and agents | M | p1 | Execution MVP (#8) | #58 (MVP-23), #34 (MVP-29b), #41 (MVP-35a) |
| 34 | MVP-38 | #64 | Structured issue templates per type | M | p1 | Execution MVP (#8) | #48 (MVP-14) |
| 35 | AI-01 | #65 | Assistant runtime and versioned assistant registry | M | p0 | Lifecycle assistants v1 (#11) | #15 (MVP-03), #17 (INT-01b) |
| 36 | AI-09 | #66 | Eval harness and suites gating assistant changes | M | p0 | Lifecycle assistants v1 (#11) | none |
| 37 | INT-10 | #67 | Prompt-injection defenses and evals | M | p0 | Claude.ai connector (#10) | #50 (INT-07), #62 (INT-08), #66 (AI-09) |
| 38 | AI-02 | #68 | Context assembly under RLS with untrusted-content handling | M | p0 | Lifecycle assistants v1 (#11) | #65 (AI-01), #61 (MVP-26) |
| 39 | AI-03 | #69 | Usage metering, limits, and per-assistant admin switches | M | p0 | Lifecycle assistants v1 (#11) | #65 (AI-01) |
| 40 | MVP-36a | #70 | Agent trigger configuration, matching, loop guard, limits | M | p1 | Agent platform and agent access (#9) | #40 (MVP-33), #42 (MVP-35b), #69 (AI-03) |
| 41 | MVP-36b | #71 | Agent run executor under the agent principal | M | p1 | Agent platform and agent access (#9) | #70 (MVP-36a), #65 (AI-01) |
| 42 | AI-06 | #72 | Story assistant: Write with agent | M | p0 | Lifecycle assistants v1 (#11) | #68 (AI-02), #69 (AI-03), #66 (AI-09), #51 (MVP-15), #64 (MVP-38), #49 (INT-02) |
| 43 | AI-07 | #73 | Story assistant: Review with agent | M | p0 | Lifecycle assistants v1 (#11) | #72 (AI-06) |
| 44 | AI-04 | #74 | Workspace writing guidelines, templates, and definition of ready | M | p1 | Lifecycle assistants v1 (#11) | #65 (AI-01), #64 (MVP-38) |
| 45 | AI-05 | #75 | Exemplary items and same-workspace few-shot retrieval | M | p1 | Lifecycle assistants v1 (#11) | #68 (AI-02) |
| 46 | AI-08 | #76 | Bug report assistant: write and review | M | p1 | Lifecycle assistants v1 (#11) | #73 (AI-07) |
| 47 | AI-10 | #77 | Feedback loop: ratings and draft-to-saved edit distance | M | p1 | Lifecycle assistants v1 (#11) | #72 (AI-06) |

## Release 2: Chat + Slack (17 stories)

| # | PRD ID | Issue | Title | Size | Priority | Epic | Depends on |
|---|---|---|---|---|---|---|---|
| 1 | INT-15a | #78 | Chat core: provider-neutral schema and RLS | M | p0 | Chat core + Slack (Release 2) (#12) | #16 (INT-01a) |
| 2 | INT-15b | #79 | Chat core: adapter contract and two fake adapters | M | p0 | Chat core + Slack (Release 2) (#12) | #78 (INT-15a) |
| 3 | INT-16a | #80 | Slack install flow, signed state, and workspace mapping | M | p0 | Chat core + Slack (Release 2) (#12) | #79 (INT-15b), #46 (MVP-13) |
| 4 | INT-16b | #81 | Slack credentials encryption, disconnect, and revoke | M | p0 | Chat core + Slack (Release 2) (#12) | #80 (INT-16a) |
| 5 | INT-17 | #82 | Inbound verification and tenant routing (core + Slack signatures) | M | p0 | Chat core + Slack (Release 2) (#12) | #81 (INT-16b) |
| 6 | INT-18 | #83 | Chat account linking (core + Slack) | M | p0 | Chat core + Slack (Release 2) (#12) | #82 (INT-17), #17 (INT-01b) |
| 7 | INT-19 | #84 | Uninstall, credential revocation, and deprovisioning | S | p1 | Chat core + Slack (Release 2) (#12) | #82 (INT-17), #83 (INT-18) |
| 8 | INT-20 | #85 | Search command (`/pmhub search`) | S | p1 | Chat core + Slack (Release 2) (#12) | #83 (INT-18), #61 (MVP-26) |
| 9 | INT-21 | #86 | Create command with modal (`/pmhub create`) | M | p1 | Chat core + Slack (Release 2) (#12) | #83 (INT-18), #49 (INT-02) |
| 10 | INT-22 | #87 | Create issue from a message | M | p1 | Chat core + Slack (Release 2) (#12) | #86 (INT-21) |
| 11 | INT-23 | #88 | Link unfurls for issue keys and URLs | M | p1 | Chat core + Slack (Release 2) (#12) | #83 (INT-18) |
| 12 | INT-24 | #89 | Chat notification delivery (consumer of the domain events outbox) | M | p1 | Chat core + Slack (Release 2) (#12) | #42 (MVP-35b), #79 (INT-15b) |
| 13 | INT-25 | #90 | Channel subscriptions to project notifications | M | p2 | Chat core + Slack (Release 2) (#12) | #89 (INT-24), #83 (INT-18) |
| 14 | INT-26 | #91 | Personal DMs for assignment, mentions, and comments | M | p2 | Chat core + Slack (Release 2) (#12) | #89 (INT-24), #83 (INT-18), #63 (MVP-37) |
| 15 | INT-27 | #92 | Interactive actions: assign to me, change state, set priority | M | p2 | Chat core + Slack (Release 2) (#12) | #88 (INT-23), #90 (INT-25) |
| 16 | INT-28 | #93 | Thread reply → pm-hub comment sync | M | p3 | Chat core + Slack (Release 2) (#12) | #87 (INT-22), #89 (INT-24) |
| 17 | INT-29 | #94 | pm-hub comment → chat thread sync | M | p3 | Chat core + Slack (Release 2) (#12) | #93 (INT-28) |

## Notes

- INT-08 depends on INT-04b as well as the dependencies listed in `execution-mvp.md` Appendix A3; the `integrations.md` index and the story body both include INT-04b, so the union was used.
- Decisions of 2026-12-04 were folded into the affected issue bodies (e.g. 72 h approval expiry and approver eligibility in MVP-31a, copy-link plus email provider invitations in MVP-11/MVP-12, token lifetimes in INT-05/INT-12, assistants off until admin opt-in in AI-03, vendor default examples in AI-05, streaming Write preview in AI-06, viewers may Review in AI-01/AI-07, Slack defaults in INT-16a/INT-23/INT-25). The PRD files themselves were not changed.

---
name: ship
description: Take a pm-hub GitHub issue from approved story to a reviewed pull request using the agent team (research → spec → build → QA → security → review → release), with human gates. Use when the user says "ship #12", "implement issue 12", or "/ship 12".
argument-hint: <issue number>
disable-model-invocation: true
---

# /ship $ARGUMENTS

You are the **orchestrator** running in the main session. You plan, delegate to
subagents, keep state in the spec file, and enforce gates. You do not write
production code yourself: if you feel the urge, delegate. The full process is
defined in `docs/sdlc/README.md`.

Keep a task list (TaskCreate/TaskUpdate) mirroring the stages below.

## 0. Intake
- `gh api repos/cooljack4u/pm-hub/issues/$ARGUMENTS` and read the issue, its
  comments, and its epic.
- If the acceptance criteria are missing, untestable, or lack the Tenancy or
  Agent/API sections: dispatch **product-manager** to refine the issue, show the
  user the result, and wait for approval.
- Branch: `git checkout -b <issue>-<slug>` from an up-to-date `main` (or the
  branch the session requires).

## 1. Research and spec
- Dispatch **researcher** with the objective and the questions the architect
  will need answered.
- Dispatch **architect** with the issue, the researcher report, and the output
  path `specs/<issue>-<slug>.md`.
- For user-facing work, dispatch **ux-designer** to add the UX section.
- 🚦 **GATE 1 (human):** show the user a short plan summary (ACs → tests, tasks,
  risks, any ADR) and wait for explicit approval. Always stop here for schema,
  RLS, auth, billing, or AI-permission changes.

## 2. Build
- Execute the spec's tasks in dependency order. Fresh subagent per task:
  `database-engineer` → `backend-engineer` / `ai-engineer` → `frontend-engineer`.
- Run tasks in parallel only if the spec marks them parallel (disjoint files,
  no dependency).
- Every delegation states: objective, exact files, the ACs it serves, relevant
  researcher findings, boundaries ("do not touch X"), the verification command,
  and the report format.
- Commit after each green task: `<type>(#$ARGUMENTS): <summary>`.

## 3. Verify
- Dispatch **qa-engineer**, then **security-reviewer** (required if the change
  touches migrations, auth, API/MCP, AI, or data access), then **code-reviewer**.
- Record each verdict in the spec's "Gate log".
- On FAIL or REJECT: send the exact findings to the owning engineer (fresh
  subagent), then re-run the failed gate. At most 3 repair loops per gate; then
  stop and escalate to the user with the raw output.

## 4. Release
- Dispatch **release-manager** to draft the PR and changelog entry.
- Push the branch (`git push -u origin <branch>`).
- 🚦 **GATE 2 (human):** ask before opening the PR. Never merge, never deploy.
- Comment on the issue with the summary and PR link (end with the Claude Code footer).

## Final report to the user
ACs with evidence, files changed, test results per suite, gate verdicts, commits,
PR link, and anything escalated or deferred.

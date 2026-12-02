---
name: triage
description: Triage open pm-hub GitHub issues that lack a type or priority label — classify, deduplicate, check acceptance criteria, propose priority — using the product-manager agent. Use for "/triage" or when asked to groom or clean up the backlog.
disable-model-invocation: true
---

# /triage

1. List untriaged issues:
   `gh api "repos/cooljack4u/pm-hub/issues?state=open&per_page=100"` and keep
   those with no `type:*` or no `priority:*` label (skip pull requests).
2. Dispatch **product-manager** with the list. For each issue it proposes:
   type, priority (p0–p3 with a one-line rationale), area, likely duplicates,
   whether the ACs are ready, and a rewritten body if they are not.
3. 🚦 Show the user a table of the proposals and wait for approval or edits.
4. Apply the approved changes via `gh api` (labels; body edits only where approved).
   Comments end with the Claude Code footer.

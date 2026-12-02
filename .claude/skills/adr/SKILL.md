---
name: adr
description: Record an architecture decision for pm-hub as docs/adr/NNNN-<slug>.md using the architect agent. Use when choosing a dependency, infrastructure, tenancy/auth model, or any decision that is costly to reverse.
argument-hint: <decision to make>
---

# /adr $ARGUMENTS

1. Find the next number: `ls docs/adr` (4 digits, zero-padded).
2. Dispatch **architect** to research and write `docs/adr/NNNN-<slug>.md` with
   Status (Proposed), Context, Decision drivers, Options considered (pros and cons
   for each), Decision, and Consequences (positive, negative, follow-ups).
3. If the decision affects tenancy, auth, or data handling, also dispatch
   **security-reviewer** on the ADR and append its verdict.
4. 🚦 Show the user the decision and its trade-offs. On approval, set the status
   to Accepted, add it to the index in `docs/adr/README.md`, and commit with the
   issue reference the user gives you (file one if none exists).

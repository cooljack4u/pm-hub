---
name: discover
description: Turn a product idea, customer feedback, or a problem statement into a PRD plus an epic and ready-to-build stories in GitHub Issues, using the product-manager and architect agents. Use when the user says "/discover <idea>" or asks to plan or spec out a new capability.
argument-hint: <idea or problem statement>
disable-model-invocation: true
---

# /discover $ARGUMENTS

1. Dispatch **product-manager**: write `docs/product/prd/<slug>.md` for
   "$ARGUMENTS", with proposed stories (do NOT create issues yet).
2. Dispatch **architect** to review the PRD for feasibility: flag stories that
   are too big, need an ADR, or have hidden data model or tenancy implications.
   It writes nothing except notes returned to you.
3. Send the architect's notes back to **product-manager** to revise.
4. 🚦 Show the user the PRD summary and the story list (title, AC count, size,
   dependencies, priority). Wait for approval or edits.
5. On approval, have **product-manager** create the epic and stories in
   `cooljack4u/pm-hub` (labels `type:epic` / `type:story`, `priority:p0..p3`,
   area labels), and link the stories from the epic body.
6. Commit the PRD: `docs(#<epic>): PRD for <slug>`.
7. Report the issue numbers and a suggested build order for `/ship`.

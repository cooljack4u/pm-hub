# pm-hub

One system of record from customer insight to shipped software. It combines
product management, issue tracking, program management, and scheduling, and is
operated equally well by people and by AI agents.

- **Vision and roadmap:** [docs/product/vision.md](docs/product/vision.md)
- **Architecture:** [docs/architecture/overview.md](docs/architecture/overview.md) · [ADRs](docs/adr/README.md)
- **How we build (agentic SDLC):** [docs/sdlc/README.md](docs/sdlc/README.md)

## Quick start
```bash
npm install
cp .env.example .env.local      # fill in Supabase URL + anon key
npm run dev
```
Apply `supabase/migrations/` to your Supabase project (`supabase db push`, human-run).

## Quality gates
```bash
npm run verify                                  # lint, types, unit, hook tests, build
DATABASE_URL=postgres://… npm run test:db       # migrations + RLS isolation tests (disposable Postgres)
```

## Working with the agent team (Claude Code)
| Command | What happens |
|---|---|
| `/discover <idea>` | PM + architect produce a PRD, then an epic and stories in GitHub Issues (after your approval) |
| `/ship <issue>` | research → spec (you approve) → build → QA → security → review → PR (you approve) |
| `/triage` | Classify and prioritize untriaged issues |
| `/adr <decision>` | Record an architecture decision |

Every commit references an issue (`feat(#12): …`). Agents never push to `main`, merge, or deploy.

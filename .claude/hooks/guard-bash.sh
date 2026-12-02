#!/usr/bin/env bash
# PreToolUse(Bash) guardrails for the agent team. Exit 2 blocks the call and
# sends stderr back to the agent.
#
#   - commits must reference a GitHub issue (#123): every change is traceable
#   - no pushes to main, no force pushes, no --no-verify
#   - no production database or deploy commands (human-only, see docs/sdlc)
set -euo pipefail

CMD="$(python3 -c 'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if d.get("tool_name") == "Bash":
    print((d.get("tool_input") or {}).get("command", "").replace("\n", " "))')"

[ -z "$CMD" ] && exit 0

block() {
  printf 'BLOCKED by .claude/hooks/guard-bash.sh: %s\nSee docs/sdlc/README.md (Guardrails).\n' "$1" >&2
  exit 2
}

has() { printf '%s' "$CMD" | grep -qE "$1"; }

if has '(^|[[:space:];&|(])git[[:space:]]+commit([[:space:]]|$)' \
   && ! has 'git[[:space:]]+commit[[:space:]]+(--help|-h|--dry-run)'; then
  has '#[0-9]+' || block "commit message must reference a GitHub issue, e.g. 'feat(#12): add board view'. File an issue first if none exists."
  has '(^|[[:space:]])--no-verify([[:space:]]|$)' && block "--no-verify skips checks; fix the failure instead."
fi

if has '(^|[[:space:];&|(])git[[:space:]]+push'; then
  has '(--force([[:space:]]|$)|--force-with-lease|[[:space:]]-f([[:space:]]|$)|[[:space:]]\+[A-Za-z0-9_./-]+)' \
    && block "force pushes are not allowed for agents."
  has 'git[[:space:]]+push([[:space:]]+-[^[:space:]]+)*[[:space:]]+[^[:space:]-]+[[:space:]]+([^[:space:]]*:)?(main|master)([[:space:]]|$)' \
    && block "pushing to main is human-only; push a feature branch and open a PR."
fi

has 'supabase[[:space:]]+(db[[:space:]]+push|db[[:space:]]+reset[[:space:]].*--linked|link|projects[[:space:]]+delete)' \
  && block "production database commands are human-only."
has '(vercel([[:space:]]+[^[:space:]]+)*[[:space:]]+--prod|vercel[[:space:]]+deploy)' \
  && block "deploys are human-only."

exit 0

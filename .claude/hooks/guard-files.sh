#!/usr/bin/env bash
# PreToolUse(Edit|Write|MultiEdit|NotebookEdit) guardrails.
#
#   - committed migrations are immutable: add a new migration instead
#   - env files hold secrets: only .env.example may be edited by agents
set -euo pipefail

FILE="$(python3 -c 'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
ti = d.get("tool_input") or {}
print(ti.get("file_path") or ti.get("notebook_path") or "")')"

[ -z "$FILE" ] && exit 0

ROOT="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
REL="${FILE#"$ROOT"/}"

block() {
  printf 'BLOCKED by .claude/hooks/guard-files.sh: %s\n' "$1" >&2
  exit 2
}

case "$REL" in
  supabase/migrations/*.sql)
    if git -C "$ROOT" cat-file -e "HEAD:$REL" 2>/dev/null; then
      block "$REL is already committed. Migrations are immutable; create a new timestamped migration instead."
    fi
    ;;
esac

case "$(basename "$REL")" in
  .env.example) ;;
  .env|.env.*) block "agents may not write env files (secrets). Edit .env.example and tell the human what to set." ;;
esac

exit 0

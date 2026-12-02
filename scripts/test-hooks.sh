#!/usr/bin/env bash
# Regression tests for the agent guardrail hooks in .claude/hooks.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export CLAUDE_PROJECT_DIR="$ROOT"
fail=0

check() {
  local expect="$1" hook="$2" json="$3" rc result
  printf '%s' "$json" | "$ROOT/.claude/hooks/$hook" >/dev/null 2>&1
  rc=$?
  result=$([ "$rc" -eq 2 ] && echo BLOCK || echo ALLOW)
  if [ "$result" = "$expect" ]; then
    echo "ok   $expect  $json"
  else
    echo "FAIL expected $expect, got $result (rc=$rc): $json"
    fail=1
  fi
}

bash_cmd() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"; }
write_file() { printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$ROOT/$1"; }

check BLOCK guard-bash.sh "$(bash_cmd "git commit -m 'feat: add board'")"
check ALLOW guard-bash.sh "$(bash_cmd "git commit -m 'feat(#12): add board'")"
check BLOCK guard-bash.sh "$(bash_cmd "git add . && git commit --no-verify -m 'fix(#3): x'")"
check ALLOW guard-bash.sh "$(bash_cmd "git commit --help")"
check ALLOW guard-bash.sh "$(bash_cmd "git log --oneline")"
check BLOCK guard-bash.sh "$(bash_cmd "git push origin main")"
check BLOCK guard-bash.sh "$(bash_cmd "git push -u origin HEAD:main")"
check BLOCK guard-bash.sh "$(bash_cmd "git push --force origin 12-board")"
check BLOCK guard-bash.sh "$(bash_cmd "git push -f origin 12-board")"
check BLOCK guard-bash.sh "$(bash_cmd "git push origin +12-board")"
check ALLOW guard-bash.sh "$(bash_cmd "git push -u origin 12-board-view")"
check ALLOW guard-bash.sh "$(bash_cmd "git push -u origin maintenance-fix")"
check BLOCK guard-bash.sh "$(bash_cmd "npx supabase db push")"
check BLOCK guard-bash.sh "$(bash_cmd "vercel deploy --prod")"
check ALLOW guard-bash.sh "$(bash_cmd "npm test")"
check ALLOW guard-bash.sh '{"tool_name":"Read","tool_input":{"file_path":"x"}}'

committed_migration="$(git -C "$ROOT" ls-files 'supabase/migrations/*.sql' | head -1)"
if [ -n "$committed_migration" ]; then
  check BLOCK guard-files.sh "$(write_file "$committed_migration")"
fi
check ALLOW guard-files.sh "$(write_file supabase/migrations/99991231000000_new.sql)"
check BLOCK guard-files.sh "$(write_file .env.local)"
check BLOCK guard-files.sh "$(write_file .env)"
check ALLOW guard-files.sh "$(write_file .env.example)"
check ALLOW guard-files.sh "$(write_file src/app/page.tsx)"

[ "$fail" -eq 0 ] && echo "All hook tests passed." || { echo "Hook tests FAILED." >&2; exit 1; }

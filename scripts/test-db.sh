#!/usr/bin/env bash
# Applies all migrations to a fresh throwaway database and runs the SQL tests.
#
#   DATABASE_URL=postgres://postgres@localhost:5432/postgres npm run test:db
#
# DATABASE_URL must point at a disposable Postgres (local or CI service), never
# at a Supabase project: the script creates and drops a database named pmhub_test.
set -euo pipefail

: "${DATABASE_URL:?Set DATABASE_URL to a disposable Postgres server (admin connection)}"

# Allow-list: the effective server must be local (loopback or a unix socket).
# Anything else, including hosted Supabase, poolers and unset-host oddities, is refused.
if [ -n "${PGSERVICE:-}" ]; then
  echo "Refusing to run: PGSERVICE is set (its host cannot be verified)." >&2
  exit 1
fi
if ! python3 - "$DATABASE_URL" <<'PY'
import os, sys, urllib.parse as u
url = sys.argv[1]
if url.lower().startswith(("postgres://", "postgresql://")):
    p = u.urlparse(url)
    q = {k.lower(): v[-1] for k, v in u.parse_qs(p.query).items()}
    hosts = u.unquote(p.netloc.rpartition("@")[2])
    # Strip a single trailing :port; a bracketed IPv6 literal keeps its brackets.
    if hosts.startswith("["):
        hosts = hosts[1:].split("]")[0]
    elif hosts.count(":") <= 1:
        hosts = hosts.split(":")[0]
    host = q.get("host", hosts)
    hostaddr = q.get("hostaddr", "")
    if "service" in q:
        sys.exit(1)
else:
    sys.exit(1)  # key=value DSNs are not supported; use a postgres:// URL
if host == "":
    host = os.environ.get("PGHOST", "")
    if host == "" and "host" not in q and not hosts:
        host = "/"  # libpq default: local unix socket
def local(h):
    h = h.strip().lower()
    return h in ("localhost", "127.0.0.1", "::1") or h.startswith("/")
if "," in host or not local(host):
    sys.exit(1)
if hostaddr and hostaddr.strip().lower() not in ("127.0.0.1", "::1"):
    sys.exit(1)
if os.environ.get("PGHOSTADDR", "") and not hostaddr and os.environ["PGHOSTADDR"] not in ("127.0.0.1", "::1"):
    sys.exit(1)
PY
then
  echo "Refusing to run: DATABASE_URL must target localhost, 127.0.0.1, ::1 or a unix socket." >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEST_DB=pmhub_test
ADMIN_URL="$DATABASE_URL"
TEST_URL="$(python3 -c 'import sys,urllib.parse as u; p=u.urlparse(sys.argv[1]); print(p._replace(path="/"+sys.argv[2]).geturl())' "$DATABASE_URL" "$TEST_DB")"

psql_q() { psql -v ON_ERROR_STOP=1 -q -X "$@"; }

run_file() {
  local file="$1"
  # The admin DSN reaches the test session as a GUC (never printed) so tests that
  # open extra superuser connections via dblink work over sockets and TCP alike.
  # PGOPTIONS is split on spaces: escape backslashes and spaces per libpq rules.
  local dsn="${TEST_URL//\\/\\\\}"; dsn="${dsn// /\\ }"
  PGOPTIONS="-c test.admin_dsn=$dsn" psql_q "$TEST_URL" -f "$file" 2>&1 | sed -n 's/^psql:[^ ]* NOTICE:  /  /p; /ERROR\|FAIL/p'
  return "${PIPESTATUS[0]}"
}

fresh_db() {
  psql_q "$ADMIN_URL" -c "drop database if exists $TEST_DB with (force)" -c "create database $TEST_DB"
  # Roles are cluster-wide; create the stub only once per cluster.
  if ! psql_q "$TEST_URL" -tAc "select 1 from pg_roles where rolname = 'authenticated'" | grep -q 1; then
    psql_q "$TEST_URL" -f "$ROOT/supabase/tests/_supabase_stub.sql"
  else
    sed '/^create role/d' "$ROOT/supabase/tests/_supabase_stub.sql" | psql_q "$TEST_URL"
  fi
  for m in "$ROOT"/supabase/migrations/*.sql; do
    psql_q "$TEST_URL" -f "$m"
  done
  psql_q "$TEST_URL" -f "$ROOT/supabase/tests/_helpers.sql"
}

status=0
for t in "$ROOT"/supabase/tests/*.test.sql; do
  echo "# $(basename "$t")"
  fresh_db
  if ! run_file "$t"; then
    status=1
  fi
done

psql_q "$ADMIN_URL" -c "drop database if exists $TEST_DB with (force)"
[ "$status" -eq 0 ] && echo "All database tests passed." || echo "Database tests FAILED." >&2
exit "$status"

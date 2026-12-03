#!/usr/bin/env bash
# Applies all migrations to a fresh throwaway database and runs the SQL tests.
#
#   DATABASE_URL=postgres://postgres@localhost:5432/postgres npm run test:db
#
# DATABASE_URL must point at a disposable Postgres (local or CI service), never
# at a Supabase project: the script creates and drops a database named pmhub_test.
set -euo pipefail

: "${DATABASE_URL:?Set DATABASE_URL to a disposable Postgres server (admin connection)}"

case "$DATABASE_URL" in
  *supabase.co*|*supabase.com*|*pooler*)
    echo "Refusing to run against what looks like a hosted Supabase URL." >&2
    exit 1
    ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEST_DB=pmhub_test
ADMIN_URL="$DATABASE_URL"
TEST_URL="$(python3 -c 'import sys,urllib.parse as u; p=u.urlparse(sys.argv[1]); print(p._replace(path="/"+sys.argv[2]).geturl())' "$DATABASE_URL" "$TEST_DB")"

psql_q() { psql -v ON_ERROR_STOP=1 -q -X "$@"; }

run_file() {
  local file="$1"
  # The admin DSN reaches the test session as a GUC (never printed) so tests that
  # open extra superuser connections via dblink work over sockets and TCP alike.
  PGOPTIONS="-c test.admin_dsn=$TEST_URL" psql_q "$TEST_URL" -f "$file" 2>&1 | sed -n 's/^psql:[^ ]* NOTICE:  /  /p; /ERROR\|FAIL/p'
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

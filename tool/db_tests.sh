#!/usr/bin/env bash
# Runs the database tests (supabase/tests/*.test.sql, pgTAP) against a
# throwaway copy of the local database, never against the hospital's.
#
#   tool/db_tests.sh                  every test
#   tool/db_tests.sh discharge        the tests whose file name contains it
#
# The copy is restored from a fresh dump of the local stack, so it has every
# migration applied and the roles and settings they seed. Each test builds
# what it needs in its own transaction and rolls it back; the copy is dropped
# at the end, pass or fail.
set -euo pipefail

cd "$(dirname "$0")/.."
CONTAINER=supabase_db_icrc_fieldhospital
DB="db_tests_$$"
DUMP="$(mktemp -t db_tests).dump"

cleanup() {
  docker exec "$CONTAINER" psql -U postgres -qc "drop database if exists $DB" >/dev/null 2>&1 || true
  rm -f "$DUMP"
}
trap cleanup EXIT

echo "Copying the local database into $DB..."
docker exec "$CONTAINER" pg_dump -U postgres -Fc postgres > "$DUMP"
docker exec "$CONTAINER" psql -U postgres -qc "create database $DB" >/dev/null
# Supabase-owned objects the copy cannot recreate report errors; harmless.
docker exec -i "$CONTAINER" pg_restore -U postgres --no-owner -d "$DB" < "$DUMP" >/dev/null 2>&1 || true
docker exec -i "$CONTAINER" psql -U postgres -d "$DB" -q -v ON_ERROR_STOP=1 \
  < supabase/tests/helpers/setup.sql >/dev/null

PATTERN="${1:-}"
FAILED=0
PASSED=0
for f in supabase/tests/*"$PATTERN"*.test.sql; do
  out=$(docker exec -i "$CONTAINER" psql -U postgres -d "$DB" -q -t -A -v ON_ERROR_STOP=1 < "$f" 2>&1) || true
  # pgTAP prints "not ok" for a failed assertion, and finish() a "# Looks
  # like" line when the plan and the count disagree; psql an ERROR when the
  # file itself breaks.
  if grep -qE '^not ok|^# Looks like|ERROR:' <<<"$out"; then
    FAILED=$((FAILED + 1))
    echo "FAIL $(basename "$f")"
    grep -E '^not ok|^#|ERROR:|DETAIL:|CONTEXT:' <<<"$out" | sed 's/^/    /'
  else
    PASSED=$((PASSED + 1))
    echo "ok   $(basename "$f") ($(grep -c '^ok' <<<"$out") assertions)"
  fi
done

echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]

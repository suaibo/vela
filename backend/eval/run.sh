#!/usr/bin/env bash
set -euo pipefail

db_dir=$(mktemp -d)
socket_dir=$(mktemp -d)
initdb -D "$db_dir" --no-locale -E UTF8 --auth-local=trust >/dev/null
pg_ctl -D "$db_dir" -l "$db_dir/server.log" -o "-k $socket_dir -c listen_addresses=''" -w start
trap 'pg_ctl -D "$db_dir" -m fast -w stop' EXIT
export PGHOST="$socket_dir"
psql -X -v ON_ERROR_STOP=1 -f /vela/migrations/001_memory.sql
psql -X -v ON_ERROR_STOP=1 -f /vela/eval/temporal.sql

#!/usr/bin/env bash
# Give replica placement and HAProxy's checks time to settle on a fresh cluster.
set -euo pipefail

cd "$(dirname "$0")/.."
source scripts/lib.sh

deadline=$((SECONDS + 120))
while :; do
    if ! states=$(proxy_states 2>/dev/null) || ! proxy_matches "$states"; then
        states=${states//$'\n'/, }
        reason="HAProxy needs all three backends UP (${states:-no stats response})"
    elif ! node=$(pick_node 2>/dev/null); then
        reason="no running CockroachDB node accepts SQL"
    elif ! count=$(replica_gaps "$node" 2>/dev/null) || [ "$count" != 0 ]; then
        reason="range replica placement incomplete (under_replicated=${count:-unknown})"
    elif ! sql "$node" --host=haproxy:26257 -e 'select 1' >/dev/null 2>&1; then
        reason="SQL query through HAProxy failed"
    elif ! published_sql_ready 2>/dev/null; then
        reason="no PostgreSQL response on the published HAProxy port"
    else
        printf 'all ranges replicated; HAProxy ready\nunder_replicated=0\n%s\n' "$states"
        exit 0
    fi
    if (( SECONDS >= deadline )); then
        printf 'cluster not ready: %s; check make logs\n' "$reason" >&2
        exit 1
    fi
    sleep 1
done

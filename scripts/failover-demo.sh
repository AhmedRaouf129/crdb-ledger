#!/usr/bin/env bash
# Stop one node, confirm reads through HAProxy, then wait for it to rejoin.
set -euo pipefail

cd "$(dirname "$0")/.."
source scripts/lib.sh

node="${1:-crdb2}"
if (( $# > 1 )) || [[ ! "$node" =~ ^crdb[123]$ ]]; then
    echo "usage: $0 [crdb1|crdb2|crdb3]" >&2
    exit 1
fi

# Two overlapping demos could stop two nodes and lose quorum.
exec 9<scripts/failover-demo.sh
if ! flock -n 9; then
    echo "a failover demo is already running from this checkout" >&2
    exit 1
fi

echo "### baseline"
if ! states=$(proxy_states) || ! proxy_matches "$states"; then
    printf 'start with all three backends UP (make up)\n%s\n' "$states" >&2
    exit 1
fi
if ! client=$(pick_node) || ! count=$(replica_gaps "$client" 2>/dev/null) || [ "$count" != 0 ]; then
    echo "start with a SQL-ready cluster and three replicas per range (make up)" >&2
    exit 1
fi
printf 'under_replicated=%s\n%s\n' "$count" "$states"
published_sql_ready
sql "$client" --host=haproxy:26257 -e "select 'ok via haproxy' as check from system.namespace limit 1;"

restore_node() {
    local status=$?
    trap - EXIT
    echo "restoring $node after the interrupted demo" >&2
    if ! timeout -k 2s 30s docker compose start "$node"; then
        echo "could not start $node; run make up to recover" >&2
        status=1
    fi
    exit "$status"
}
trap restore_node EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo
echo "### killing $node"
make kill-node node="$node" >/dev/null
deadline=$((SECONDS + 30))
until states=$(proxy_states 2>/dev/null) && proxy_matches "$states" "$node"; do
    if (( SECONDS >= deadline )); then
        printf 'HAProxy did not confirm that only %s is out of rotation:\n%s\n' "$node" "$states" >&2
        exit 1
    fi
    sleep 1
done
printf '%s\n' "$states"
if ! client=$(pick_node); then
    echo "no surviving CockroachDB node accepts SQL" >&2
    exit 1
fi
sql "$client" --host=haproxy:26257 -e "select 'still serving after node loss' as check from system.namespace limit 1;"

echo
echo "### restarting $node"
make restart-node node="$node" >/dev/null
trap - EXIT INT TERM
bash scripts/wait-ready.sh
sql "$client" --host=haproxy:26257 -e "select 'healthy again' as check from system.namespace limit 1;"

#!/usr/bin/env bash
# failover demo for the report: kill a node, show haproxy drops it and the
# survivors keep serving, then restart and show ranges re-replicate.
# run with the cluster already up:  make up && ./scripts/failover-demo.sh [node]
set -euo pipefail

cd "$(dirname "$0")/.."
source scripts/lib.sh

node="${1:-crdb2}"

# everything goes through haproxy, exactly like the app will.
# a live node is re-picked each call so this still works if we kill crdb1.
q() {
    local n; n="$(pick_node)"
    docker compose exec -T "$n" cockroach sql --insecure --host=haproxy:26257 -e "$1" 2>/dev/null
}
ur() {
    local n; n="$(pick_node)"
    docker compose exec -T "$n" cockroach sql --insecure --format=csv -e \
        "select count(*) from crdb_internal.ranges where coalesce(array_length(replicas,1),0) < 3;" 2>/dev/null | tail -n1
}
backends() {
    curl -s 'http://localhost:8025/;csv' | awk -F, '$1=="crdb_nodes"{printf "  %-8s %s\n",$2,$18}'
}

echo "### baseline"
echo "under_replicated=$(ur)"
backends
q "select 'ok via haproxy' as check;"

echo
echo "### killing $node"
make kill-node node="$node" >/dev/null
sleep 6
echo "under_replicated=$(ur)   (>0 is expected while ranges re-replicate)"
backends
q "select 'still serving after node loss' as check;"

echo
echo "### restarting $node"
make restart-node node="$node" >/dev/null
bash scripts/wait-ready.sh
sleep 5   # let haproxy re-run its health check against the restarted node
echo "under_replicated=$(ur)"
backends
q "select 'healthy again' as check;"
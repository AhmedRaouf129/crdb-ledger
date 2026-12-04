#!/usr/bin/env bash
# quick health snapshot. run from the repo root: ./scripts/node-status.sh
set -euo pipefail

cd "$(dirname "$0")/.."

echo "== node status =="
docker compose exec -T crdb1 cockroach node status --insecure

echo
echo "== under-replicated ranges (want 0) =="
ur=$(docker compose exec -T crdb1 cockroach sql --insecure --format=csv -e \
    "select count(*) from crdb_internal.ranges where coalesce(array_length(replicas,1),0) < 3;" 2>/dev/null | tail -n1)
echo "under_replicated=$ur"

echo
echo "== leaseholders per node =="
docker compose exec -T crdb1 cockroach sql --insecure -e \
    "select lease_holder, count(*) as ranges from crdb_internal.ranges group by lease_holder order by lease_holder;" 2>/dev/null

if [ "$ur" != "0" ]; then
    echo
    echo "note: under-replicated > 0, ranges may still be settling after a node change"
fi
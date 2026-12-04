#!/usr/bin/env bash
# block until every range has all its replicas (or give up after ~60s).
# right after `make up` the ranges are still being placed, so status would
# otherwise show a scary under-replicated count that is about to go to 0.
set -euo pipefail

cd "$(dirname "$0")/.."
source scripts/lib.sh

for _ in $(seq 1 60); do
    node="$(pick_node)"
    [ -n "$node" ] || { sleep 1; continue; }
    ur=$(docker compose exec -T "$node" cockroach sql --insecure --format=csv -e \
        "select count(*) from crdb_internal.ranges where coalesce(array_length(replicas,1),0) < 3;" 2>/dev/null | tail -n1)
    if [ "$ur" = "0" ]; then
        echo "all ranges replicated"
        exit 0
    fi
    sleep 1
done

echo "still under-replicated after 60s (count=$ur)"
exit 0
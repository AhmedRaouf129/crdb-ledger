#!/usr/bin/env bash
# quick health snapshot. run from the repo root: ./scripts/node-status.sh
set -euo pipefail

cd "$(dirname "$0")/.."
source scripts/lib.sh

if ! node=$(pick_node); then
    echo "no running CockroachDB node accepts SQL. is the cluster up? (make up)" >&2
    exit 1
fi

echo "== node status =="
crdb_exec "$node" cockroach node status --insecure

echo
echo "== ranges with fewer than 3 replicas listed (want 0) =="
if ! ur=$(replica_gaps "$node" 2>/dev/null); then
    echo "could not read replica placement from $node" >&2
    exit 1
fi
echo "under_replicated=$ur"

echo
echo "== leaseholders per node =="
sql "$node" -e \
    "select lease_holder, count(*) as ranges from crdb_internal.ranges group by lease_holder order by lease_holder;" 2>/dev/null

if [ "$ur" != "0" ]; then
    echo
    echo "note: under-replicated > 0, ranges may still be settling after a node change"
fi

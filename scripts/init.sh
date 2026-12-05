#!/bin/sh
set -eu

# Bootstrap at one seed. Any node can tell us if SQL is already available.
seed="${1:-crdb1:26257}"
if [ -n "${1:-}" ]; then
    set -- "$seed"
else
    set -- "$seed" crdb2:26257 crdb3:26257
fi

deadline=$(( $(date +%s) + 45 ))
initialized=false
while [ "$(date +%s)" -lt "$deadline" ]; do
    for host in "$@"; do
        if timeout -k 1s 3s cockroach sql --insecure --host="$host" -e 'select 1' >/dev/null 2>&1; then
            echo "cluster ready"
            exit 0
        fi
    done
    if [ "$initialized" = false ] &&
        timeout -k 1s 3s cockroach init --insecure --host="$seed" >/dev/null 2>&1; then
        initialized=true
    fi
    sleep 1
done

echo "timed out waiting for CockroachDB SQL (init target: $seed); check make logs" >&2
exit 1

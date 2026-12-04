#!/bin/sh
# idempotent cluster init: wait until a node answers, then init if needed.
# safe to run more than once.
host="${1:-crdb1:26257}"

until cockroach sql --insecure --host="$host" -e 'select 1' >/dev/null 2>&1; do
    cockroach init --insecure --host="$host" >/dev/null 2>&1 || true
    sleep 1
done

echo "cluster ready"
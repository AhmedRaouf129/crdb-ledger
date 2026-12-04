# shared helpers, sourced by the other scripts.

# echo the name of a running cockroach node (crdb1/2/3), or nothing if none are up.
# used so the ops scripts keep working even when the node we'd normally pick is down.
pick_node() {
    docker compose ps --format '{{.Service}} {{.State}}' 2>/dev/null \
        | awk '$2 == "running" && $1 ~ /^crdb[123]$/ { print $1; exit }'
}
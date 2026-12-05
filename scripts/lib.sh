# shared helpers, sourced by the other scripts.

crdb_exec() {
    timeout -k 1s 6s docker compose exec -T --interactive=false "$@"
}

sql() {
    local node="$1"
    shift
    crdb_exec "$node" cockroach sql --insecure "$@"
}

pick_node() {
    local running node
    running=$(timeout -k 1s 3s docker compose ps --status running --services) || return 1
    for node in $running; do
        if [[ "$node" =~ ^crdb[123]$ ]] && sql "$node" -e 'select 1' >/dev/null 2>&1; then
            printf '%s\n' "$node"
            return 0
        fi
    done
    return 1
}

replica_gaps() {
    sql "$1" --format=csv -e \
        "select count(*) from crdb_internal.ranges where coalesce(array_length(replicas,1),0) < 3;" \
        | tail -n 1
}

proxy_states() {
    local address
    address=$(timeout -k 1s 3s docker compose port haproxy 8025) || return 1
    curl -fsS --max-time 3 "http://$address/;csv" |
        awk -F, '$1 == "crdb_nodes" && $2 ~ /^crdb[123]$/ { print $2, $18 }'
}

proxy_matches() {
    local states="$1" stopped="${2:-}" node
    for node in crdb1 crdb2 crdb3; do
        if [ "$node" = "$stopped" ]; then
            grep -Eq "^$node (DOWN|MAINT)( |$)" <<< "$states" || return 1
        else
            grep -Fxq "$node UP" <<< "$states" || return 1
        fi
    done
}

published_sql_ready() {
    local address
    address=$(timeout -k 1s 3s docker compose port haproxy 26257) || return 1
    # Send a PostgreSQL SSLRequest over the WSL host port. Insecure CockroachDB
    # responds with N; a port forward alone can accept TCP and then close it.
    timeout -k 1s 3s bash -c '
        exec 3<>"/dev/tcp/$1/$2"
        printf "\x00\x00\x00\x08\x04\xd2\x16\x2f" >&3
        IFS= read -r -N 1 reply <&3 && [ "$reply" = N ]
    ' _ "${address%:*}" "${address##*:}"
}

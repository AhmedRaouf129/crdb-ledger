# Failover runbook

How we show the cluster survives losing a node. This is the infra half of the
chaos story; the app-level "no lost / no doubled transfers" check is done by the
report/chaos work once the API exists.

## one-shot demo

Start with all three nodes up. The demo stops one node at a time:

```bash
make cluster-up
make demo                         # stops crdb2 by default
make demo node=crdb1
./scripts/failover-demo.sh crdb3    # or pick a node
```

The demo checks the baseline, waits for HAProxy to take the stopped node out
of rotation (`DOWN` or `MAINT`), then reads from CockroachDB over a new HAProxy
connection. After restart it waits for all three backends to be `UP` and
checks replica placement and SQL again before printing `healthy again`.
If a check fails after stopping a node, the script tries to bring it back
before exiting with an error.

From a `make demo` run:

```text
### killing crdb2
crdb1 UP
crdb2 DOWN
crdb3 UP
check
still serving after node loss

### restarting crdb2
all ranges replicated; HAProxy ready
under_replicated=0
crdb1 UP
crdb2 UP
crdb3 UP
check
healthy again
```

## manual version

```bash
make status
make kill-node node=crdb2
# Wait for crdb2 to leave rotation: http://localhost:8025
docker compose exec -T crdb1 cockroach sql --insecure --host=haproxy:26257 \
    -e 'select count(*) from system.namespace;'
make restart-node node=crdb2
bash scripts/wait-ready.sh
make status
```

## reading the numbers

`under_replicated` here counts ranges whose metadata lists fewer than three
replicas. It can stay `0` throughout a node outage because the metadata still
lists the unreachable replica. Use HAProxy's backend states and the SQL read
to show failover and recovery.

Connections already on the stopped node must reconnect. HAProxy sends new
connections to the surviving nodes; it also closes idle sessions after 30s.
If Compose recreates a node at a new IP, HAProxy resolves its service name
again and brings it back into rotation after it passes readiness checks.

## what to put in the report

- the `make demo` output, including the out-of-rotation and recovered backend states
- the app-side invariant: `select sum(balance_minor) from accounts;` unchanged
  across the kill, plus zero duplicated transfers (idempotency keys)

(app-level evidence gets linked here once the API lands)

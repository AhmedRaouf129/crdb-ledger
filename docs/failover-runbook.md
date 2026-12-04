# Failover runbook

How we show the cluster survives losing a node. This is the infra half of the
chaos story; the app-level "no lost / no doubled transfers" check is done by the
report/chaos work once the API exists.

## one-shot demo

With the cluster up:

```bash
make up
./scripts/failover-demo.sh          # kills crdb2 by default
./scripts/failover-demo.sh crdb3    # or pick a node
```

It prints, in order: baseline, the kill, a query that still succeeds through
HAProxy, the restart, and re-replication back to 0. Real output from a run:

```
### baseline
under_replicated=0
  crdb1    UP
  crdb2    UP
  crdb3    UP
  BACKEND  UP
check
ok via haproxy

### killing crdb2
under_replicated=0   (>0 is expected while ranges re-replicate)
  crdb1    UP
  crdb2    DOWN
  crdb3    UP
  BACKEND  UP
check
still serving after node loss

### restarting crdb2
all ranges replicated
under_replicated=0
  crdb1    UP
  crdb2    UP
  crdb3    UP
  BACKEND  UP
check
healthy again
```

## manual version

```bash
make status                       # 3 nodes, under_replicated=0
make kill-node node=crdb2         # HAProxy marks it DOWN in ~2s
# watch it: http://localhost:8025
make restart-node node=crdb2
make status                       # under_replicated back to 0
```

## reading the numbers

`under_replicated` here is `ranges with fewer than 3 replicas`. It stays `0`
while a node is down, because the range metadata still lists all 3 replicas
(one just happens to be unreachable). So a `0` during a kill is expected — it
is *not* the proof of survival. The real proof is app-level: requests keep
succeeding and `sum(balance_minor)` never changes.

## what to put in the report

- the `failover-demo.sh` output above (or a screenshot of :8025 mid-kill)
- the app-side invariant: `select sum(balance_minor) from accounts;` unchanged
  across the kill, plus zero duplicated transfers (idempotency keys)

(app-level evidence gets linked here once the API lands)
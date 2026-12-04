# Failover runbook

How to demo that the cluster survives losing a node. Used by the chaos/report
work too, so keep the commands here copy-pasteable.

## 1. baseline

```bash
make up
make status        # 3 nodes, under_replicated = 0
```

## 2. kill a node while the app runs

```bash
make kill-node node=crdb2
```

Expected:
- HAProxy marks crdb2 DOWN within a couple seconds (see http://localhost:8025).
- New connections land on crdb1/crdb3. In-flight requests get a connection
  error and are retried by the app, so no transfer is lost or doubled.

## 3. bring it back

```bash
make restart-node node=crdb2
make status        # under_replicated returns to 0 as ranges re-replicate
```

## invariant

At every step `select sum(balance_minor) from accounts;` must be unchanged.
That's the money-conservation check the report leans on.

(flows get filled in once the app exists)
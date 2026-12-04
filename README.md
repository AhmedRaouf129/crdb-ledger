# crdb-ledger

Distributed database final project — a simple banking/ledger app on a real
multi-node CockroachDB cluster. Course: Distributed Database Systems, Fall 2026.

## Quick start (WSL)

Prereqs: docker + docker compose + make. Everything runs in WSL.

```bash
git clone https://github.com/mahrfy/crdb-ledger.git
cd crdb-ledger
make up          # 3 nodes + haproxy, waits for init
make status      # node status + under-replicated check
```

That's it. The cluster is reachable through HAProxy only:

```
postgresql://root@localhost:26257/defaultdb?sslmode=disable
```

- DB console per node: http://localhost:8080 , :8081 , :8082
- HAProxy stats: http://localhost:8025

## Layout

```
docker-compose.yml     3x cockroach + 1x haproxy + one-shot init
haproxy/haproxy.cfg    front :26257, health checks, stats :8025
scripts/init.sh        idempotent cluster init (safe to re-run)
scripts/wait-ready.sh  waits until all ranges are replicated
scripts/node-status.sh node status + under-replicated check
scripts/failover-demo.sh  kill a node, prove it survives, bring it back
Makefile               up / down / status / kill-node / restart-node
docs/failover-runbook.md
```

## Makefile targets

| target | what it does |
|---|---|
| `make up` | start everything, run init, print status |
| `make down` | stop, keep data |
| `make clean` | stop and wipe volumes |
| `make status` | node + range health |
| `make kill-node node=crdb2` | stop one node (chaos) |
| `make restart-node node=crdb2` | bring it back |
| `make logs` | follow all logs |

Failover demo (writes the evidence the report needs):

```bash
./scripts/failover-demo.sh          # kills crdb2, shows it recovers
```

## Status

Infra skeleton only so far. Schema, app and tests land next.
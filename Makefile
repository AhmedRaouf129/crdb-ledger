COMPOSE := docker compose
export node

.PHONY: up down cluster-up cluster-down status logs init-check demo clean restart-node kill-node

up:
	$(COMPOSE) up -d crdb1 crdb2 crdb3 haproxy
	@echo "waiting for init to finish..."
	$(COMPOSE) run --rm init
	@bash scripts/wait-ready.sh
	@bash scripts/node-status.sh

down:
	$(COMPOSE) down

cluster-up: up
cluster-down: down

status:
	bash scripts/node-status.sh

logs:
	$(COMPOSE) logs -f

init-check:
	$(COMPOSE) run --rm init

demo:
	bash scripts/failover-demo.sh "$$node"

kill-node: action := stop
restart-node: action := restart
kill-node restart-node:
	@case "$$node" in crdb1|crdb2|crdb3) ;; \
		*) echo "usage: make $@ node=crdb2 (crdb1, crdb2, or crdb3)" >&2; exit 1 ;; esac
	$(COMPOSE) $(action) "$$node"

clean:
	$(COMPOSE) down -v

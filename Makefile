COMPOSE := docker compose

.PHONY: up down status logs init-check clean restart-node kill-node

up:
	$(COMPOSE) up -d crdb1 crdb2 crdb3 haproxy
	@echo "waiting for init to finish..."
	$(COMPOSE) run --rm init
	@bash scripts/wait-ready.sh
	@bash scripts/node-status.sh

down:
	$(COMPOSE) down

status:
	bash scripts/node-status.sh

logs:
	$(COMPOSE) logs -f

init-check:
	$(COMPOSE) run --rm init

# node = crdb1 | crdb2 | crdb3
restart-node:
	@test -n "$(node)" || (echo "usage: make restart-node node=crdb2"; exit 1)
	$(COMPOSE) restart $(node)

kill-node:
	@test -n "$(node)" || (echo "usage: make kill-node node=crdb2"; exit 1)
	$(COMPOSE) stop $(node)

clean:
	$(COMPOSE) down -v
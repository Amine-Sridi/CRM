.DEFAULT_GOAL := help
SHELL := /usr/bin/env bash

.PHONY: help tools cluster platform build deploy up test test-unit status port-forward canary clean

help: ## Affiche cette aide
	@grep -hE '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

tools: ## Télécharge kind, kubectl, helm et istioctl dans .tools/bin
	scripts/install-tools.sh

cluster: ## Crée le cluster Kind
	scripts/cluster-up.sh

platform: ## Installe metrics-server, Istio et Dapr
	scripts/install-platform.sh

build: ## Construit les images des microservices
	scripts/build.sh

deploy: ## Déploie données, supervision, règles et microservices
	scripts/deploy.sh

up: cluster platform build deploy ## Enchaîne tout, du cluster aux microservices

test: ## Exécute les six expérimentations sur le cluster
	tests/run-all.sh

test-unit: ## Exécute les tests unitaires dans Docker
	docker run --rm -v "$(CURDIR)/services/order-service:/src:ro" maven:3.10.3-eclipse-temurin-21-noble \
		bash -c 'cp -r /src /tmp/app && cd /tmp/app && mvn -B -q test'
	docker run --rm -v "$(CURDIR)/services/inventory-service:/src:ro" python:3.13.18-slim \
		bash -c 'cp -r /src /tmp/app && cd /tmp/app && pip install -q -r requirements-dev.txt && python -m pytest -q'

status: ## Affiche l'état de la plateforme
	scripts/status.sh

port-forward: ## Ouvre Grafana (3000) et Prometheus (9090)
	scripts/port-forward.sh

canary: ## Change le canari : make canary WEIGHT=25
	scripts/canary.sh $(WEIGHT)

clean: ## Supprime le cluster et les images (KEEP_CLUSTER=1 pour garder le cluster)
	scripts/clean.sh

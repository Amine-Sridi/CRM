#!/usr/bin/env bash
# Construit les images. v1 et v2 viennent du même code : seule la version embarquée change.
source "$(dirname "$0")/lib.sh"
require docker

step "Images Docker"
docker build --build-arg APP_VERSION=v1 -t order-service:1.0.0 "$ROOT/services/order-service"
docker build --build-arg APP_VERSION=v2 -t order-service:2.0.0 "$ROOT/services/order-service"
docker build -t inventory-service:1.0.0 "$ROOT/services/inventory-service"

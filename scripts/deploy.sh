#!/usr/bin/env bash
# Déploie les données, la supervision, puis les services. Relançable sans risque.
source "$(dirname "$0")/lib.sh"
require kubectl

if [[ ${SKIP_IMAGE_LOAD:-} != 1 ]]; then
  require docker kind
  step "Chargement des images dans Kind"
  kind load docker-image --name "$CLUSTER_NAME" order-service:1.0.0 order-service:2.0.0 inventory-service:1.0.0
fi

"$ROOT/scripts/secrets.sh"

step "Politiques réseau"
# Appliquées en premier : aucun Pod n'existe sans protection, même brièvement.
kubectl apply -k "$ROOT/network-policies"

step "PostgreSQL, Redis et Kafka"
kubectl apply -k "$ROOT/kubernetes/postgresql"
kubectl apply -k "$ROOT/kubernetes/redis"
# Un Job est immuable : on supprime l'exécution précédente avant de le réappliquer.
kubectl -n data delete job kafka-topics --ignore-not-found
kubectl apply -k "$ROOT/kubernetes/kafka"
wait_ready data
kubectl -n data wait --for=condition=complete job/kafka-topics --timeout=300s

step "Prometheus et Grafana"
kubectl apply -k "$ROOT/monitoring"

step "Composants Dapr et règles Istio"
kubectl apply -k "$ROOT/dapr"
kubectl apply -k "$ROOT/istio"

step "Microservices"
kubectl apply -k "$ROOT/kubernetes/inventory-service"
kubectl apply -k "$ROOT/kubernetes/order-service"
wait_ready commerce
wait_ready monitoring

step "Terminé"
info "API      : $GATEWAY_URL/api/inventory"
info "Grafana  : make port-forward, puis http://localhost:3000"

#!/usr/bin/env bash
# Ouvre Grafana et Prometheus sur le poste local jusqu'à Ctrl+C.
source "$(dirname "$0")/lib.sh"
require kubectl

trap 'kill 0' EXIT
kubectl -n monitoring port-forward service/grafana 3000:3000 >/dev/null &
kubectl -n monitoring port-forward service/prometheus 9090:9090 >/dev/null &
info "Grafana    : http://localhost:3000 (lecture seule sans connexion)"
info "Prometheus : http://localhost:9090"
info "Compte admin Grafana : kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d"
info "Ctrl+C pour arrêter"
wait

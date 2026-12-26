#!/usr/bin/env bash
# Vue d'ensemble de la plateforme.
source "$(dirname "$0")/lib.sh"
require kubectl

for ns in commerce data istio-system istio-ingress dapr-system monitoring; do
  step "$ns"
  kubectl -n "$ns" get pods 2>/dev/null || true
done

step "Conteneurs par Pod applicatif"
# Istio s'exécute comme « sidecar natif » : Kubernetes le range parmi les initContainers à redémarrage permanent.
kubectl -n commerce get pods -o go-template='{{range .items}}{{.metadata.name}}:{{range .spec.containers}} {{.name}}{{end}}{{range .spec.initContainers}}{{if .restartPolicy}} {{.name}}{{end}}{{end}}{{"\n"}}{{end}}'

step "Répartition du trafic (VirtualService)"
kubectl -n commerce get virtualservice commerce \
  -o jsonpath='{range .spec.http[0].route[*]}{.destination.subset}{" : "}{.weight}{" %\n"}{end}'

step "Autoscaling"
kubectl -n commerce get hpa

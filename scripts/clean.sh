#!/usr/bin/env bash
# Supprime tout l'environnement. Par défaut le cluster Kind entier ; avec KEEP_CLUSTER=1, seulement le projet.
source "$(dirname "$0")/lib.sh"

if [[ ${KEEP_CLUSTER:-} == 1 ]]; then
  require kubectl helm istioctl
  step "Suppression du projet (le cluster est conservé)"
  kubectl delete namespace commerce monitoring data --ignore-not-found
  helm uninstall dapr --namespace dapr-system --ignore-not-found --wait
  kubectl get crd -o name | grep '\.dapr\.io$' | xargs -r kubectl delete
  istioctl uninstall --purge -y
  kubectl delete namespace istio-ingress istio-system dapr-system --ignore-not-found
  kubectl delete clusterrole,clusterrolebinding prometheus kube-state-metrics --ignore-not-found
else
  require kind
  step "Suppression du cluster Kind « $CLUSTER_NAME »"
  kind delete cluster --name "$CLUSTER_NAME"
  docker image rm order-service:1.0.0 order-service:2.0.0 inventory-service:1.0.0 2>/dev/null || true
fi

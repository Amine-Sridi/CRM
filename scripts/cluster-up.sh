#!/usr/bin/env bash
# Crée le cluster Kind s'il n'existe pas.
source "$(dirname "$0")/lib.sh"
require docker kind kubectl

step "Cluster Kind « $CLUSTER_NAME »"
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"; then
  info "déjà présent"
else
  kind create cluster --name "$CLUSTER_NAME" --image "$KIND_NODE_IMAGE" \
    --config "$ROOT/kubernetes/kind-cluster.yaml" --wait 180s
fi
kubectl config use-context "kind-$CLUSTER_NAME" >/dev/null
kubectl get nodes

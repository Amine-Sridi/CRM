#!/usr/bin/env bash
# Installe les plans de contrôle : metrics-server, Istio et Dapr.
source "$(dirname "$0")/lib.sh"
require kubectl helm istioctl

step "Namespaces"
kubectl apply -f "$ROOT/kubernetes/namespace.yaml"

step "metrics-server (nécessaire au HorizontalPodAutoscaler)"
if kubectl get apiservice v1beta1.metrics.k8s.io >/dev/null 2>&1; then
  info "déjà fourni par le cluster"
else
  kubectl apply -f "https://github.com/kubernetes-sigs/metrics-server/releases/download/v$METRICS_SERVER_VERSION/components.yaml"
  # Le kubelet de Kind présente un certificat auto-signé.
  kubectl -n kube-system patch deployment metrics-server --type=json \
    -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
fi

step "Istio $ISTIO_VERSION"
istioctl install -y -f "$ROOT/istio/istio-operator.yaml"
wait_ready istio-system
wait_ready istio-ingress

step "Dapr $DAPR_VERSION"
# DAPR_CHART permet une installation hors ligne à partir d'une copie locale du chart.
if [[ -n ${DAPR_CHART:-} ]]; then
  chart=("$DAPR_CHART" --set "global.tag=$DAPR_VERSION")
else
  chart=(dapr --repo https://dapr.github.io/helm-charts/ --version "$DAPR_VERSION")
fi
helm upgrade --install dapr "${chart[@]}" --namespace dapr-system --create-namespace \
  --values "$ROOT/dapr/values.yaml" --wait --timeout 5m >/dev/null
wait_ready dapr-system

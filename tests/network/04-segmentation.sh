#!/usr/bin/env bash
# Test 4 : effet réel des NetworkPolicies, avec, sans, puis à nouveau avec.
source "$(dirname "$0")/../lib.sh"
begin 04-segmentation "Test 4 : segmentation réseau"

cleanup() {
  kubectl apply -k "$ROOT/network-policies" >/dev/null
  kubectl delete -f "$ROOT/tests/security/client.yaml" --ignore-not-found >/dev/null
}
trap cleanup EXIT

# Tente une connexion TCP depuis un Pod sans sidecar : la réponse vient donc du réseau et non d'Envoy.
probe() {
  kubectl -n intrus exec -i intrus -- python - "$1" "$2" <<'PY'
import socket, sys
try:
    socket.create_connection((sys.argv[1], int(sys.argv[2])), timeout=4).close()
    print("ouvert")
except TimeoutError:
    print("bloqué (délai dépassé)")
except ConnectionRefusedError:
    print("bloqué (refus)")
except OSError as e:
    print("erreur", e)
PY
}
# Derrière un sidecar, connect() réussit toujours (c'est Envoy qui répond) : on attend donc une réponse de Redis.
redis_from() {
  kubectl -n commerce exec -i "deploy/$1" -c "$2" -- timeout 8 bash -c '
    exec 3<>/dev/tcp/redis.data.svc.cluster.local/6379
    printf "PING\r\n" >&3
    IFS= read -r -t 5 line <&3 && echo "réponse : ${line%?}"' 2>/dev/null || echo "aucune réponse"
}
TARGETS="postgresql.data.svc.cluster.local:5432 redis.data.svc.cluster.local:6379 kafka.data.svc.cluster.local:9092 inventory-service.commerce.svc.cluster.local:80"

step "CNI utilisé"
kubectl -n kube-system get daemonsets -o wide 2>/dev/null | grep -Ei 'kindnet|calico|cilium' ||
  info "contrôleur intégré au nœud ($(kubectl get nodes -o jsonpath='{.items[0].status.nodeInfo.kubeletVersion}'))"
kubectl get networkpolicies -A | tee "$OUT/politiques.txt"

kubectl apply -f "$ROOT/tests/security/client.yaml" >/dev/null
kubectl -n intrus wait --for=condition=Ready pod/intrus --timeout=120s >/dev/null
declare -A with without again

step "Avec les politiques : un Pod étranger ne joint rien"
for t in $TARGETS; do with[$t]=$(probe "${t%:*}" "${t#*:}"); check "intrus -> $t" "${with[$t]}" '~' '^bloqué'; done

step "Sans les politiques (retirées temporairement)"
kubectl delete -k "$ROOT/network-policies" >/dev/null
sleep 8
for t in $TARGETS; do without[$t]=$(probe "${t%:*}" "${t#*:}"); check "intrus -> $t" "${without[$t]}" = ouvert; done

step "Politiques rétablies"
kubectl apply -k "$ROOT/network-policies" >/dev/null
sleep 8
echo "cible,avec_politiques,sans_politiques,apres_retablissement" > "$OUT/matrice.csv"
for t in $TARGETS; do
  again[$t]=$(probe "${t%:*}" "${t#*:}"); check "intrus -> $t" "${again[$t]}" '~' '^bloqué'
  echo "$t,${with[$t]},${without[$t]},${again[$t]}" >> "$OUT/matrice.csv"
done

step "Moindre privilège entre services autorisés"
check "Inventory Service joint Redis" "$(redis_from inventory-service inventory-service)" '~' 'NOAUTH'
check "Order Service ne joint pas Redis" "$(redis_from order-service-v1 order-service)" = "aucune réponse"

step "Communications autorisées : parcours complet"
id=$(create_order KEYBOARD-01 1 | json 'd["id"]')
check "commande créée puis traitée avec toutes les politiques" "$(wait_processed "$id")" = RESERVED

finish

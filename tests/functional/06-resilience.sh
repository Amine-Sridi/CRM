#!/usr/bin/env bash
# Test 6 : perte d'un Pod sous charge, puis indisponibilité de Kafka.
source "$(dirname "$0")/../lib.sh"
begin 06-resilience "Test 6 : résilience"

restore() {
  kubectl apply -k "$ROOT/kubernetes/order-service" >/dev/null
  kubectl -n data scale statefulset kafka --replicas=1 >/dev/null
}
trap restore EXIT

# kill_under_load NOM : arrête brutalement un Pod v1 pendant 70 s de trafic à 10 requêtes/s
kill_under_load() {
  local name=$1 pod begin end load
  python3 "$ROOT/tests/load/load.py" "$GATEWAY_URL" --duration 70 --rate 10 --concurrency 20 --timeline "$OUT/$name.csv" > "$OUT/$name.json" &
  load=$!
  sleep 10
  pod=$(kubectl -n commerce get pods -l app=order-service,version=v1 -o jsonpath='{.items[0].metadata.name}')
  begin=$(date +%s)
  # Sans délai de grâce : pas de vidage des connexions, comme lors d'une panne.
  kubectl -n commerce delete pod "$pod" --grace-period=0 --force 2>/dev/null
  sleep 1
  kubectl -n commerce rollout status deployment/order-service-v1 --timeout=180s >/dev/null
  end=$(date +%s)
  echo "    Pod $pod remplacé, Deployment de nouveau complet après $((end - begin)) s"
  echo "$name,$((end - begin))" >> "$OUT/temps-de-remplacement.csv"
  wait "$load"
  cat "$OUT/$name.json"
}
errors() { json 'd["requests"] - d["status"].get("201", 0)' < "$OUT/$1.json"; }

echo "scenario,secondes" > "$OUT/temps-de-remplacement.csv"
step "Arrêt brutal d'un Pod v1, un seul réplica"
kubectl -n commerce patch hpa order-service-v1 --type=merge -p '{"spec":{"minReplicas":1,"maxReplicas":1}}' >/dev/null
kubectl -n commerce scale deployment order-service-v1 --replicas=1 >/dev/null; sleep 5
kill_under_load un-replica
info "requêtes en échec : $(errors un-replica)"

step "Même arrêt avec deux réplicas"
kubectl -n commerce patch hpa order-service-v1 --type=merge -p '{"spec":{"maxReplicas":3,"minReplicas":2}}' >/dev/null
kubectl -n commerce scale deployment order-service-v1 --replicas=2 >/dev/null
kubectl -n commerce rollout status deployment/order-service-v1 --timeout=180s >/dev/null; sleep 10
kill_under_load deux-replicas
info "requêtes en échec : $(errors deux-replicas)"
check "le second réplica réduit les échecs" "$(errors deux-replicas)" '<=' "$(errors un-replica)"
check "au plus 1 % d'échecs avec deux réplicas" "$(python3 -c "print(round(100 * $(errors deux-replicas) / 700, 2))")" '<=' 1
sleep 15
check "recréation visible dans Prometheus (Pods v1 distincts vus en 10 min)" \
  "$(prom 'count(count by (pod) (last_over_time(kube_pod_info{namespace="commerce",pod=~"order-service-v1-.*"}[10m])))')" '>=' 3

step "Kafka indisponible"
kubectl -n data scale statefulset kafka --replicas=0
kubectl -n data wait --for=delete pod/kafka-0 --timeout=120s
codes=""; ids=()
for _ in 1 2 3 4 5; do
  response=$(create_order PHONE-01 1); ids+=("$(json 'd["id"]' <<<"$response")"); codes+="$(json 'd["status"]' <<<"$response") "
done
check "les commandes restent acceptées" "$codes" = "CREATED CREATED CREATED CREATED CREATED "
list=$(printf "'%s'," "${ids[@]}"); list=${list%,}
check "événements en attente de publication" "$(sql orders "SELECT count(*) FROM orders WHERE id IN ($list) AND event_published_at IS NULL")" = 5
sleep 20
kubectl -n data scale statefulset kafka --replicas=1
kubectl -n data rollout status statefulset/kafka --timeout=240s
begin=$(date +%s)
for _ in $(seq 90); do
  done_count=$(sql inventory "SELECT count(*) FROM order_processing WHERE order_id IN ($list)")
  [[ $done_count == 5 ]] && break; sleep 2
done
echo "    rattrapage terminé $(($(date +%s) - begin)) s après le retour de Kafka"
check "aucune commande perdue" "$done_count" = 5

step "Cohérence globale"
sleep 10
check "aucun événement en attente" "$(sql orders "SELECT count(*) FROM orders WHERE event_published_at IS NULL")" = 0
check "autant de commandes traitées que créées" "$(sql inventory 'SELECT count(*) FROM order_processing')" = "$(sql orders 'SELECT count(*) FROM orders')"
check "stock réservé égal aux quantités acceptées" \
  "$(sql inventory "SELECT 300000 - sum(available) FROM stock")" = "$(sql inventory "SELECT sum(quantity) FROM order_processing WHERE status='RESERVED'")"

finish

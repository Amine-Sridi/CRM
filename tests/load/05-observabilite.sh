#!/usr/bin/env bash
# Test 5 : des anomalies provoquées doivent apparaître dans les métriques, les alertes et le tableau de bord.
source "$(dirname "$0")/../lib.sh"
begin 05-observabilite "Test 5 : observabilité"
trap 'kubectl apply -k "$ROOT/istio" >/dev/null' EXIT
ERRORS='(sum(rate(istio_requests_total{reporter="source",source_workload="istio-ingressgateway",destination_service_name="order-service",response_code=~"5.."}[1m])) or vector(0)) / sum(rate(istio_requests_total{reporter="source",source_workload="istio-ingressgateway",destination_service_name="order-service"}[1m]))'
load() { python3 "$ROOT/tests/load/load.py" "$GATEWAY_URL" "$@"; }

step "Trafic nominal (75 s à 20 requêtes/s)"
load --duration 75 --rate 20 | tee "$OUT/nominal.json"
check "taux d'erreurs 5xx nominal" "$(prom "$ERRORS")" = 0

step "Erreurs contrôlées : 30 % de 503 injectées par Istio (100 s)"
kubectl apply -f "$ROOT/tests/load/fautes.yaml"
load --duration 100 --rate 20 > "$OUT/fautes.json" &
sleep 95
rate=$(prom "$ERRORS")
check "taux mesuré par Prometheus (attendu proche de 0,30)" "$rate" '>=' 0.24
check "taux mesuré par Prometheus (attendu proche de 0,30)" "$rate" '<=' 0.36
check "alerte TauxErreurs5xxEleve déclenchée" "$(prom 'count(ALERTS{alertname="TauxErreurs5xxEleve",alertstate="firing"})')" = 1
wait $!; cat "$OUT/fautes.json"
kubectl apply -k "$ROOT/istio" >/dev/null

step "Événement invalide"
before=$(prom 'sum(inventory_processing_errors_total{reason="invalid_event"})')
marker="invalide-$(date +%s)"
in_inventory <<PY
import httpx
httpx.post("http://localhost:3500/v1.0/publish/order-pubsub/order-events?metadata.cloudevent.type=order.created",
           json={"note": "$marker"}).raise_for_status()
PY
sleep 25
check "compteur d'erreurs incrémenté" "$(python3 -c "print(int($(prom 'sum(inventory_processing_errors_total{reason="invalid_event"})') - $before))")" = 1
dlq=$(kubectl -n data exec kafka-0 -- bash -c "KAFKA_HEAP_OPTS=-Xmx128m /opt/kafka/bin/kafka-console-consumer.sh --bootstrap-server localhost:9092 \
  --topic order-events-dlq --from-beginning --timeout-ms 15000 2>/dev/null | grep -c '$marker'" || true)
check "message présent dans order-events-dlq" "$dlq" = 1

step "Retour à la normale"
load --duration 75 --rate 20 > "$OUT/retour.json"
check "taux d'erreurs 5xx après correction" "$(prom "$ERRORS")" = 0
sleep 20
check "alerte refermée" "$(prom 'count(ALERTS{alertname="TauxErreurs5xxEleve",alertstate="firing"}) or vector(0)')" = 0

step "Tableau de bord : chaque requête renvoie des données"
python3 - "$ROOT/monitoring/grafana/dashboards/commerce.json" > "$OUT/requetes.tsv" <<'PY'
import json, sys
for panel in json.load(open(sys.argv[1]))["panels"]:
    for target in panel.get("targets", []):
        expr = target["expr"].replace("$__rate_interval", "2m").replace("$__range", "15m")
        print(panel["title"], expr, sep="\t")
PY
empty=0; total=0
while IFS=$'\t' read -r title expr; do
  total=$((total + 1))
  encoded=$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$expr")
  series=$(kubectl get --raw "/api/v1/namespaces/monitoring/services/prometheus:9090/proxy/api/v1/query?query=$encoded" </dev/null | json 'len(d["data"]["result"])')
  [[ $series -gt 0 ]] || { empty=$((empty + 1)); echo "    vide : $title"; }
done < "$OUT/requetes.tsv"
check "requêtes du tableau de bord sans résultat, sur $total" "$empty" = 0

finish

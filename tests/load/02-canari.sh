#!/usr/bin/env bash
# Test 2 : répartition 90/10, mesurée côté client puis comparée à Prometheus.
source "$(dirname "$0")/../lib.sh"
begin 02-canari "Test 2 : routage canari"
REQUESTS=${REQUESTS:-3000}
COUNT='sum(istio_requests_total{reporter="source",source_workload="istio-ingressgateway",destination_service_name="order-service",response_code="201",destination_version="%s"})'

load() { python3 "$ROOT/tests/load/load.py" "$GATEWAY_URL" "$@"; }
v2_share() { json 'round(100 * d["versions"].get("v2", 0) / d["requests"], 2)'; }
# Écart toléré : trois écarts-types d'une loi binomiale (99,7 % des tirages).
tolerance() { python3 -c "print(round(300 * ($1 * (1 - $1) / $2) ** 0.5, 2))"; }
trap 'kubectl apply -k "$ROOT/istio" >/dev/null' EXIT

kubectl apply -k "$ROOT/istio" >/dev/null
step "Configuration appliquée"
kubectl -n commerce get virtualservice commerce -o jsonpath='{.spec.http[0].route}' | tee "$OUT/virtualservice.json"; echo

step "Petits échantillons : 10 séries de 20 requêtes"
echo "serie,v2_pourcent" > "$OUT/petits-echantillons.csv"
for i in $(seq 10); do
  share=$(load --requests 20 --concurrency 2 | v2_share)
  echo "$i,$share" >> "$OUT/petits-echantillons.csv"
  printf '    série %2s : %5s %% vers v2\n' "$i" "$share"
done

step "Grand échantillon : $REQUESTS requêtes"
sleep 15
before_v1=$(prom "$(printf "$COUNT" v1)"); before_v2=$(prom "$(printf "$COUNT" v2)")
load --requests "$REQUESTS" --concurrency 10 | tee "$OUT/charge-90-10.json"
share=$(v2_share < "$OUT/charge-90-10.json")
tol=$(tolerance 0.10 "$REQUESTS")
check "toutes les requêtes ont réussi" "$(json 'd["status"]' < "$OUT/charge-90-10.json")" = "{'201': $REQUESTS}"
check "écart à 10 % inférieur à $tol points" "$(python3 -c "print(round(abs($share - 10), 2))")" '<=' "$tol"

step "Même mesure vue par Istio (Prometheus)"
sleep 25
prom_v1=$(python3 -c "print(int($(prom "$(printf "$COUNT" v1)") - $before_v1))")
prom_v2=$(python3 -c "print(int($(prom "$(printf "$COUNT" v2)") - $before_v2))")
printf 'source,v1,v2\nclient,%s,%s\nprometheus,%s,%s\n' "$(json 'd["versions"]["v1"]' < "$OUT/charge-90-10.json")" \
  "$(json 'd["versions"]["v2"]' < "$OUT/charge-90-10.json")" "$prom_v1" "$prom_v2" | tee "$OUT/comparaison.csv"
check "Prometheus et le client comptent autant de réponses v2" "$prom_v2" = "$(json 'd["versions"]["v2"]' < "$OUT/charge-90-10.json")"

step "Progression du canari sans redéploiement"
"$ROOT/scripts/canary.sh" 50; sleep 5
load --requests 1000 | tee "$OUT/charge-50-50.json"
check "écart à 50 % inférieur à $(tolerance 0.5 1000) points" \
  "$(python3 -c "print(round(abs($(v2_share < "$OUT/charge-50-50.json") - 50), 2))")" '<=' "$(tolerance 0.5 1000)"

step "Retour arrière"
"$ROOT/scripts/canary.sh" 0; sleep 5
load --requests 300 | tee "$OUT/charge-100-0.json"
check "plus aucune requête vers v2" "$(v2_share < "$OUT/charge-100-0.json")" = 0.0

finish

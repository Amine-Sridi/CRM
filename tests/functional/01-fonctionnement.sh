#!/usr/bin/env bash
# Test 1 : parcours complet d'une commande, vérifié à chaque étape.
source "$(dirname "$0")/../lib.sh"
begin 01-fonctionnement "Test 1 : fonctionnement général"

step "Création d'une commande"
response=$(create_order LAPTOP-01 2)
echo "    $response"
id=$(json 'd["id"]' <<<"$response")
check "statut initial" "$(json 'd["status"]' <<<"$response")" = CREATED
check "version du service présente" "$(json 'd["serviceVersion"]' <<<"$response")" '~' '^v[12]$'

step "Enregistrement dans PostgreSQL (base orders)"
row=$(sql orders "SELECT sku, quantity, status, event_published_at IS NOT NULL FROM orders WHERE id='$id'")
check "ligne enregistrée et événement marqué publié" "$row" = 'LAPTOP-01|2|CREATED|t'

step "Message dans le topic Kafka order-events"
message=$(kubectl -n data exec kafka-0 -- bash -c "KAFKA_HEAP_OPTS=-Xmx128m /opt/kafka/bin/kafka-console-consumer.sh --bootstrap-server localhost:9092 \
  --topic order-events --from-beginning --timeout-ms 15000 2>/dev/null | grep -m1 '$id'" || true)
echo "    $message"
check "type CloudEvent" "$(json 'd["type"]' <<<"$message")" = order.created
check "identifiant dans l'événement" "$(json 'd["data"]["orderId"]' <<<"$message")" = "$id"
check "nom du client absent de l'événement" "$(json '"customer" in d["data"]' <<<"$message")" = False

step "Consommation par Inventory Service"
check "statut après traitement" "$(wait_processed "$id")" = RESERVED
check "ligne dans la base inventory" "$(sql inventory "SELECT status FROM order_processing WHERE order_id='$id'")" = RESERVED

step "State Store Dapr (Redis)"
check "résultat relu depuis Redis par l'API Dapr" \
  "$(curl -sS -D - -o /dev/null "$GATEWAY_URL/api/inventory/orders/$id" | tr -d '\r' | awk 'tolower($1)=="x-data-source:" {print $2}')" = state-store
state=$(in_inventory <<'PY'
import httpx
api = "http://localhost:3500/v1.0/state/inventory-statestore"
save = httpx.post(api, json=[{"key": "demonstration", "value": {"message": "bonjour"}}]).status_code
read = httpx.get(f"{api}/demonstration")
delete = httpx.delete(f"{api}/demonstration").status_code
gone = httpx.get(f"{api}/demonstration").status_code
print(save, read.status_code, read.json()["message"], delete, gone)
PY
)
check "sauvegarde, lecture, suppression par l'API State" "$state" = "204 200 bonjour 204 204"

step "Cas d'erreur"
rejected=$(create_order RARE-01 1 | json 'd["id"]')
check "article en rupture" "$(wait_processed "$rejected")" = REJECTED
check "quantité invalide" "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$GATEWAY_URL/api/orders" -H 'Content-Type: application/json' -d '{"customer":"A","sku":"LAPTOP-01","quantity":0}')" = 400
check "commande inconnue" "$(curl -s -o /dev/null -w '%{http_code}' "$GATEWAY_URL/api/orders/00000000-0000-0000-0000-000000000000")" = 404

step "Idempotence : le même événement livré deux fois"
before=$(sql inventory "SELECT available FROM stock WHERE sku='LAPTOP-01'")
in_inventory <<PY
import httpx
httpx.post("http://localhost:3500/v1.0/publish/order-pubsub/order-events?metadata.cloudevent.type=order.created",
           json={"orderId": "$id", "sku": "LAPTOP-01", "quantity": 2}).raise_for_status()
PY
sleep 5
check "stock inchangé après la relivraison" "$(sql inventory "SELECT available FROM stock WHERE sku='LAPTOP-01'")" = "$before"

step "Une base par service"
denied=$(kubectl -n data exec postgresql-0 -- psql -h 127.0.0.1 -U orders -d inventory -c 'SELECT 1' 2>&1 || true)
check "le rôle orders ne peut pas ouvrir la base inventory" "$denied" '~' 'permission denied for database'

finish

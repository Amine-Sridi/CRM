#!/usr/bin/env bash
# Test 3 : mTLS STRICT, identités, et refus des appels non autorisés.
source "$(dirname "$0")/../lib.sh"
require istioctl openssl
begin 03-mtls "Test 3 : sécurité mTLS"

cleanup() {
  kubectl apply -f "$ROOT/istio/peerauthentication.yaml" >/dev/null
  kubectl delete -f "$ROOT/tests/security/ouverture-reseau.yaml" -f "$ROOT/tests/security/client.yaml" --ignore-not-found >/dev/null
}
trap cleanup EXIT

# call NAMESPACE POD : code HTTP obtenu sur l'API d'Inventory Service, ou nom de l'erreur réseau
call() {
  kubectl -n "$1" exec -i "$2" -c client -- python - <<'PY'
import httpx
try:
    r = httpx.get("http://inventory-service.commerce.svc.cluster.local/api/inventory", timeout=5)
    print(r.status_code, r.text[:60] if r.status_code != 200 else "OK")
except httpx.HTTPError as e:
    print(type(e).__name__)
PY
}

step "Mode mTLS"
check "PeerAuthentication du namespace" "$(kubectl -n commerce get peerauthentication default -o jsonpath='{.spec.mtls.mode}')" = STRICT
pod=$(kubectl -n commerce get pod -l app=order-service,version=v1 -o jsonpath='{.items[0].metadata.name}')
istioctl x describe pod "$pod.commerce" 2>&1 | tee "$OUT/describe.txt" || true

step "Certificats et identités"
istioctl proxy-config secret "$pod.commerce" | tee "$OUT/secrets.txt"
for app in order-service inventory-service; do
  pod=$(kubectl -n commerce get pod -l app=$app -o jsonpath='{.items[0].metadata.name}')
  istioctl proxy-config secret "$pod.commerce" -o json |
    json '[s for s in d["dynamicActiveSecrets"] if s["name"]=="default"][0]["secret"]["tlsCertificate"]["certificateChain"]["inlineBytes"]' |
    base64 -d | openssl x509 -noout -ext subjectAltName -issuer -dates | tee "$OUT/certificat-$app.txt"
  check "identité SPIFFE de $app" "$(grep -o 'spiffe://[^ ,]*' "$OUT/certificat-$app.txt")" = "spiffe://cluster.local/ns/commerce/sa/$app"
done

step "Trafic réel : politique de sécurité constatée par les proxys"
create_order LAPTOP-01 1 >/dev/null; sleep 15
# Les 403 sont exclus : la contre-épreuve PERMISSIVE d'une exécution précédente en laisse un dans le compteur.
check "requêtes HTTP servies sans mTLS" "$(prom 'sum(istio_requests_total{reporter="destination",destination_service_namespace="commerce",connection_security_policy!="mutual_tls",response_code!="403"}) or vector(0)')" = 0
check "requêtes HTTP reçues en mTLS" "$(prom 'sum(istio_requests_total{reporter="destination",destination_service_namespace="commerce",connection_security_policy="mutual_tls"})')" '>=' 1

step "Clients non autorisés (réseau volontairement ouvert)"
kubectl apply -f "$ROOT/tests/security/client.yaml" -f "$ROOT/tests/security/ouverture-reseau.yaml" >/dev/null
kubectl -n intrus wait --for=condition=Ready pod/intrus --timeout=120s >/dev/null
kubectl -n commerce wait --for=condition=Ready pod/inconnu --timeout=120s >/dev/null
sleep 5
check "intrus sans certificat : connexion coupée" "$(call intrus intrus)" '~' '^(ReadError|RemoteProtocolError|ConnectError)$'
check "identité valide mais non autorisée : refus RBAC" "$(call commerce inconnu)" '~' '^403 RBAC'

step "Contre-épreuve : mode PERMISSIVE"
kubectl -n commerce patch peerauthentication default --type=merge -p '{"spec":{"mtls":{"mode":"PERMISSIVE"}}}'
sleep 8
check "l'appel en clair atteint alors le proxy, qui le refuse faute d'identité" "$(call intrus intrus)" '~' '^403 RBAC'
kubectl apply -f "$ROOT/istio/peerauthentication.yaml"
sleep 8
check "retour en STRICT : connexion coupée à nouveau" "$(call intrus intrus)" '~' '^(ReadError|RemoteProtocolError|ConnectError)$'

step "Client autorisé"
id=$(create_order LAPTOP-01 1 | json 'd["id"]')
check "Order Service lit Inventory Service en mTLS" "$(wait_processed "$id")" = RESERVED

finish

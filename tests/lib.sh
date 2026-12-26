# Outils communs aux expérimentations. Chaque test écrit ses preuves dans results/<nom>/.
source "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"
require kubectl curl python3

FAILURES=0
CHECKS=0

begin() {
  TEST_NAME=$1
  OUT=$RESULTS/$TEST_NAME
  mkdir -p "$OUT"
  exec > >(tee "$OUT/journal.txt") 2>&1
  printf '# %s\n# %s\n# %s\n' "$2" "$(date -u +%FT%TZ)" "$(kubectl version | tr '\n' ' ')"
}

finish() {
  printf '\n%s vérifications, %s échec(s)\n' "$CHECKS" "$FAILURES"
  printf '%s|%s|%s\n' "$TEST_NAME" "$CHECKS" "$FAILURES" > "$OUT/bilan.txt"
  # Laisse « tee » écrire la fin du journal avant de rendre la main.
  exec >&- 2>&-
  sleep 0.5
  [[ $FAILURES -eq 0 ]]
}

# check "description" valeur_obtenue opérateur valeur_attendue  (=, !=, ~ pour une expression régulière, <=, >=)
check() {
  local label=$1 got=$2 op=$3 want=$4 ok=1
  case $op in
    =) [[ $got == "$want" ]] || ok=0 ;;
    !=) [[ $got != "$want" ]] || ok=0 ;;
    '~') [[ $got =~ $want ]] || ok=0 ;;
    '<=' | '>=') python3 -c "import sys; sys.exit(not float(sys.argv[1]) $op float(sys.argv[2]))" "$got" "$want" 2>/dev/null || ok=0 ;;
  esac
  CHECKS=$((CHECKS + 1))
  if [[ $ok == 1 ]]; then
    printf '  [OK]    %s (obtenu : %s)\n' "$label" "$got"
  else
    FAILURES=$((FAILURES + 1))
    printf '  [ÉCHEC] %s (obtenu : %s ; attendu : %s %s)\n' "$label" "$got" "$op" "$want"
  fi
}

json() { python3 -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1"; }

# create_order SKU QUANTITÉ : affiche la réponse JSON
create_order() {
  curl -sS -m 10 -X POST "$GATEWAY_URL/api/orders" -H 'Content-Type: application/json' \
    -d "{\"customer\":\"Test\",\"sku\":\"$1\",\"quantity\":$2}"
}

# Attend que la commande soit traitée et affiche son statut côté stock.
wait_processed() {
  local id=$1 tries=${2:-30} status=PENDING
  while ((tries-- > 0)); do
    status=$(curl -sS -m 10 "$GATEWAY_URL/api/orders/$id" | json 'd.get("inventoryStatus")' 2>/dev/null || echo ERREUR)
    [[ $status == RESERVED || $status == REJECTED ]] && break
    sleep 1
  done
  echo "$status"
}

sql() { kubectl -n data exec postgresql-0 -- psql -U postgres -d "$1" -Atc "$2"; }

# Exécute du Python dans le conteneur d'Inventory Service (il partage le réseau du sidecar Dapr).
in_inventory() { kubectl -n commerce exec -i deploy/inventory-service -c inventory-service -- python -; }

# prom "requête" : première valeur, ou 0 si la série n'existe pas
prom() {
  local encoded
  encoded=$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$1")
  kubectl get --raw "/api/v1/namespaces/monitoring/services/prometheus:9090/proxy/api/v1/query?query=$encoded" |
    json '(d["data"]["result"] or [{"value":[0,"0"]}])[0]["value"][1]'
}

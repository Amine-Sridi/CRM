# Fonctions communes, à charger avec « source ».
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$ROOT/scripts/versions.env"
export PATH="$ROOT/.tools/bin:$PATH"

CLUSTER_NAME=${CLUSTER_NAME:-commerce}
GATEWAY_URL=${GATEWAY_URL:-http://localhost:8080}
RESULTS=${RESULTS:-$ROOT/results}

# Pas de couleur quand la sortie est redirigée vers un fichier.
if [[ -t 1 ]]; then BLUE=$'\033[1;34m'; RED=$'\033[1;31m'; RESET=$'\033[0m'; else BLUE=; RED=; RESET=; fi

step() { printf '\n%s==> %s%s\n' "$BLUE" "$*" "$RESET"; }
info() { printf '    %s\n' "$*"; }
die() { printf '%sErreur : %s%s\n' "$RED" "$*" "$RESET" >&2; exit 1; }

require() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null || die "« $tool » est introuvable. Lancez « make tools » ou installez-le (voir README)."
  done
}

# Attend que tous les Deployments et StatefulSets d'un namespace soient prêts.
wait_ready() {
  local ns=$1 timeout=${2:-300s} object
  for object in $(kubectl -n "$ns" get deployments,statefulsets -o name); do
    kubectl -n "$ns" rollout status "$object" --timeout="$timeout" >/dev/null || {
      kubectl -n "$ns" get pods
      die "$ns/$object n'est pas prêt après $timeout"
    }
    info "$ns/${object#*/} prêt"
  done
}

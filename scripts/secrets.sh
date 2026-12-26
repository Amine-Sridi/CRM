#!/usr/bin/env bash
# Génère les mots de passe directement dans le cluster : aucun secret n'est écrit sur le disque ni dans Git.
# Relancer le script ne change pas les secrets existants, sinon la base refuserait les nouvelles valeurs.
source "$(dirname "$0")/lib.sh"
require kubectl openssl

password() { openssl rand -hex 24; }
exists() { kubectl -n "$1" get secret "$2" >/dev/null 2>&1; }
read_key() { kubectl -n "$1" get secret "$2" -o "jsonpath={.data.$3}" | base64 -d; }
# Les valeurs passent par l'entrée standard : elles n'apparaissent pas dans la liste des processus.
put() {
  local ns=$1 name=$2; shift 2
  local pair
  {
    printf 'apiVersion: v1\nkind: Secret\nmetadata: {name: %s, namespace: %s}\nstringData:\n' "$name" "$ns"
    for pair in "$@"; do printf '  %s: "%s"\n' "${pair%%=*}" "${pair#*=}"; done
  } | kubectl apply -f - >/dev/null
  info "$ns/$name"
}

step "Secrets"
exists data postgresql-credentials ||
  put data postgresql-credentials "postgres-password=$(password)" "orders-password=$(password)" "inventory-password=$(password)"
exists data redis-credentials || put data redis-credentials "redis-password=$(password)"
exists monitoring grafana-admin || put monitoring grafana-admin "admin-password=$(password)"

# Copies dans le namespace applicatif : un Pod ne peut lire que les secrets de son propre namespace.
put commerce order-db "password=$(read_key data postgresql-credentials orders-password)"
put commerce inventory-db "password=$(read_key data postgresql-credentials inventory-password)"
put commerce redis-credentials "redis-password=$(read_key data redis-credentials redis-password)"

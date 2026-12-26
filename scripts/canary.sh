#!/usr/bin/env bash
# Change la part de trafic envoyée à la v2 : scripts/canary.sh 25  (0 = retour arrière, 100 = bascule complète)
source "$(dirname "$0")/lib.sh"
require kubectl

weight=${1:-}
[[ $weight =~ ^[0-9]+$ && $weight -le 100 ]] || die "Usage : $0 <pourcentage vers v2, de 0 à 100>"

kubectl -n commerce patch virtualservice commerce --type=json -p "[
  {\"op\":\"test\",\"path\":\"/spec/http/0/name\",\"value\":\"orders-canary\"},
  {\"op\":\"replace\",\"path\":\"/spec/http/0/route/0/weight\",\"value\":$((100 - weight))},
  {\"op\":\"replace\",\"path\":\"/spec/http/0/route/1/weight\",\"value\":$weight}]"
info "v1 : $((100 - weight)) %   v2 : $weight %"

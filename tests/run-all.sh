#!/usr/bin/env bash
# Exécute les six expérimentations dans l'ordre et écrit results/BILAN.md.
source "$(dirname "$0")/../scripts/lib.sh"

TESTS="functional/01-fonctionnement load/02-canari security/03-mtls network/04-segmentation load/05-observabilite functional/06-resilience"
mkdir -p "$RESULTS"
failed=0
rows=""
for test in $TESTS; do
  # Un script interrompu n'écrit pas de bilan : on ne relit donc le fichier que si le test est allé au bout.
  started=$(date +%s)
  "$ROOT/tests/$test.sh" || failed=1
  file=$RESULTS/${test#*/}/bilan.txt
  if [[ -f $file && $(python3 -c 'import os,sys; print(int(os.path.getmtime(sys.argv[1])))' "$file") -ge $started ]]; then
    IFS='|' read -r name checks failures < "$file"
    rows+="| $name | $checks | $failures |"$'\n'
  else
    rows+="| ${test#*/} | interrompu | - |"$'\n'
    failed=1
  fi
done

{
  printf '# Bilan des expérimentations\n\nExécution terminée le %s.\n\n| Test | Vérifications | Échecs |\n|---|---|---|\n' "$(date -u +'%F %H:%M UTC')"
  printf '%s' "$rows"
} | tee "$RESULTS/BILAN.md"
exit $failed

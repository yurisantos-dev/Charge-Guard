#!/bin/sh
# Roda toda a suíte do ChargeGuard com um sysfs falso.
# Uso: sh tests/run.sh   (SH=dash|mksh|bash para escolher o shell)
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
SH=${SH:-sh}
FAIL=0

for t in test-core test-settings test-daemon test-safety test-v12 test-v13 test-v14 test-v163 test-mtk test-discover test-phantom test-stop test-pause-hold test-watchdog test-notify test-envelope test-cli; do
  printf '\n=== %s ===\n' "$t"
  SH="$SH" "$SH" "$ROOT/tests/$t.sh" || FAIL=1
done

printf '\n'
if [ "$FAIL" -eq 0 ]; then
  echo "TODOS OS TESTES PASSARAM"
else
  echo "HOUVE FALHAS"
fi
exit "$FAIL"

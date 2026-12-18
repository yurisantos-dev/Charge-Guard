#!/bin/sh
# Regressão do flake do limite nativo: parar o daemon durante o sleep (TERM enquanto
# o cgd está no wait do sleep_tick) precisa restaurar o limite e remover o pidfile.
. "$(dirname "$0")/lib.sh"

_ts=1
while [ "$_ts" -le 4 ]; do
  make_data; make_sysfs; write_nodes
  echo 'USE_NATIVE_THRESHOLD=1' >> "$D/settings.conf"
  write_profiles 'total|64|60|0|0|0|0'
  write_schedule '00:00|total'
  run_daemon; wait_kv; sleep 4
  stop_daemon
  assert_eq "$(cat "$PS/battery/charge_control_end_threshold")" 100 "iter $_ts: limite nativo restaurado no stop"
  if [ -f "$D/state/cgd.pid" ]; then not_ok "iter $_ts: pidfile removido"; else ok "iter $_ts: pidfile removido"; fi
  _ts=$((_ts+1))
done
summary

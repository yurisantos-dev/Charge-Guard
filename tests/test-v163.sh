#!/bin/sh
# v1.6.3: pausa sobrevive ao reinício forçado do daemon; 'online' conta como presença.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
write_nodes
write_profiles 'total|80|60|0|0|0|0'
write_schedule '00:00|total'
echo 85 > "$PS/battery/capacity"

run_daemon
if wait_kv; then ok "daemon subiu (v1.6.3)"; else not_ok "daemon subiu (v1.6.3)"; fi
sleep 4
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "pausa aplicada acima de 80%"
assert_eq "$(kv PAUSED)" "1" "status registra pausa"

# mata o daemon à força (como o watchdog faria) e sobe outro: a pausa deve permanecer
touch "$D/state/stopped"
[ -f "$D/state/cgwatch.pid" ] && kill "$(cat "$D/state/cgwatch.pid")" 2>/dev/null
[ -n "${DPID:-}" ] && kill -9 "$DPID" 2>/dev/null
[ -n "${DPID:-}" ] && wait "$DPID" 2>/dev/null
DPID=
rm -f "$D/state/stopped"
sleep 1
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom \
  "$SH" "$CG_ROOT/bin/cgd" >>"$D/cgd2.out" 2>&1 &
DPID=$!
sleep 4
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "pausa preservada depois do reinício"
assert_eq "$(kv PAUSED)" "1" "status continua pausado"

# histerese: abaixo de retoma (60%) a carga volta
echo 50 > "$PS/battery/capacity"
sleep 6
assert_eq "$(cat "$PS/battery/input_suspend")" 0 "retoma abaixo do limite de histerese"

# 'online' conta como nó de presença quando não há 'present'
rm -f "$PS/usb/present"
( CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom; . "$CG_ROOT/lib/cg-common.sh"; cg_plugged; printf '%s' "$HAS_PRESENT" ) > "$D/hp.out"
assert_eq "$(cat "$D/hp.out")" 1 "online conta como nó de presença"

stop_daemon
summary

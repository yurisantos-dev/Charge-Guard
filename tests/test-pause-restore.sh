#!/bin/sh
# Regressão: a pausa e a histerese sobrevivem a um reinício forçado do daemon (kill -9 / watchdog).
# Antes o daemon restaurado voltava a carregar (a pausa era lida num subshell aninhado e o
# latch PAUSED_CAP não era persistido), então uma pausa em 80% recarregava até 80% de novo.
. "$(dirname "$0")/lib.sh"

make_data; make_sysfs; write_nodes
write_profiles 'total|80|60|0|0|0|0'
write_schedule '00:00|total'
echo 85 > "$PS/battery/capacity"
run_daemon; wait_kv
if wait_value "$PS/battery/input_suspend" 1 40; then ok "pausa aplicada (cap 85%)"; else not_ok "pausa aplicada (cap 85%)" "$(cat "$PS/battery/input_suspend")"; fi
assert_eq "$(kv PAUSED)" 1 "status pausado"
# bateria cai para 70% (abaixo da pausa 80, acima da retoma 60): continua pausado pela histerese
echo 70 > "$PS/battery/capacity"
sleep 4
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "segue pausado em 70% (histerese)"
assert_eq "$(kv PAUSED)" 1 "status continua pausado em 70%"

# reinício forçado, sem cleanup (como o watchdog faz): kill -9
touch "$D/state/stopped"
[ -f "$D/state/cgwatch.pid" ] && kill "$(cat "$D/state/cgwatch.pid")" 2>/dev/null
kill -9 "$DPID" 2>/dev/null; wait "$DPID" 2>/dev/null; DPID=
rm -f "$D/state/stopped"
sleep 1
if [ -f "$D/state/pause_state" ]; then ok "estado da pausa persistido (pause_state)"; else not_ok "estado da pausa persistido (pause_state)"; fi
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgd" >>"$D/cgd2.out" 2>&1 &
DPID=$!
sleep 4
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "pausa preservada após reinício forçado (cap 70%)"
assert_eq "$(kv PAUSED)" 1 "status continua pausado após reinício"
assert_file_has "$D/log/chargeguard.log" "pausa preservada após reinício do daemon" "log registra a pausa preservada"
if grep -q "carga RETOMADA" "$D/log/chargeguard.log"; then not_ok "não retomou ao reiniciar (histerese preservada)"; else ok "não retomou ao reiniciar (histerese preservada)"; fi

# a histerese continua valendo depois do reinício: só retoma ao cair para <= 60%
echo 50 > "$PS/battery/capacity"
if wait_value "$PS/battery/input_suspend" 0 60; then ok "retoma ao cair para 50% (<= 60%)"; else not_ok "retoma ao cair para 50% (<= 60%)" "$(cat "$PS/battery/input_suspend")"; fi
assert_file_has "$D/log/chargeguard.log" "carga RETOMADA" "log registra a retomada"
stop_daemon

# parada limpa (cgctl stop) não preserva pausa: o próximo start avalia do zero
make_data; make_sysfs; write_nodes
write_profiles 'total|80|60|0|0|0|0'
write_schedule '00:00|total'
echo 85 > "$PS/battery/capacity"
run_daemon; wait_kv
wait_value "$PS/battery/input_suspend" 1 40
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" stop >/dev/null 2>&1
DPID=
sleep 1
if [ -f "$D/state/pause_state" ]; then not_ok "parada limpa apaga pause_state"; else ok "parada limpa apaga pause_state"; fi
echo 70 > "$PS/battery/capacity"
run_daemon; wait_kv; sleep 3
assert_eq "$(cat "$PS/battery/input_suspend")" 0 "após parada limpa, novo start não herda pausa (70% < 80%)"
stop_daemon
summary

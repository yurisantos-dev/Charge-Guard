#!/bin/sh
# Fail-safe: temperatura ilegível pausa a carga; pausa presa sem 'present'
# é liberada pelo timeout PAUSE_UNPLUG_MAX_S.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
write_nodes
write_profiles 'noite|101|0|0|0|0|45'
write_schedule '00:00|noite'

# 1) temperatura ilegível -> fail-safe após 3 ciclos
: > "$PS/battery/temp"
run_daemon
if wait_kv; then ok "daemon subiu (sensor)"; else not_ok "daemon subiu (sensor)"; fi
sleep 8
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "temperatura ilegível pausa após 3 ciclos"
assert_file_has "$D/log/chargeguard.log" "fail-safe" "log registra o fail-safe"
echo 300 > "$PS/battery/temp"
sleep 6
assert_eq "$(cat "$PS/battery/input_suspend")" 0 "temperatura voltou: carga retomada"

# 2) sem nó de presença, o timeout NÃO libera (não dá para distinguir de entrada suspensa)
echo 'PAUSE_UNPLUG_MAX_S=3' >> "$D/settings.conf"
write_profiles 'noite|80|60|0|0|0|45'
echo 85 > "$PS/battery/capacity"
sleep 5
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "pausa por capacidade aplicada"
rm -rf "$PS/usb"
echo Discharging > "$PS/battery/status"
sleep 9
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "pausa sem presença confiável não é liberada por tempo"
assert_file_has "$D/log/chargeguard.log" "liberação por tempo desativada" "log explica a liberação desativada"
stop_daemon

summary

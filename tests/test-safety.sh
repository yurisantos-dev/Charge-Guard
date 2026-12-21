#!/bin/sh
# Fail-safe: temperatura ilegível pausa a carga; pausa do próprio daemon com 'present'
# ausente/ilegível não é tratada como remoção do cabo (o input_suspend pode zerar o nó).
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
wait_value "$PS/battery/input_suspend" 1 60
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "temperatura ilegível pausa após 3 ciclos"
assert_file_has "$D/log/chargeguard.log" "fail-safe" "log registra o fail-safe"
echo 300 > "$PS/battery/temp"
wait_value "$PS/battery/input_suspend" 0 60
assert_eq "$(cat "$PS/battery/input_suspend")" 0 "temperatura voltou: carga retomada"

# 2) pausa ativa sem nó de presença: não vira "carregador removido" nem é liberada pelo
#    timeout PAUSE_UNPLUG_MAX_S; sai pela histerese
echo 'PAUSE_UNPLUG_MAX_S=3' >> "$D/settings.conf"
write_profiles 'noite|80|60|0|0|0|45'
echo 85 > "$PS/battery/capacity"
wait_value "$PS/battery/input_suspend" 1 60
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "pausa por capacidade aplicada"
rm -rf "$PS/usb"
echo Discharging > "$PS/battery/status"
sleep 6
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "pausa sem presença confiável não é liberada por tempo"
if grep -q "carregador removido" "$D/log/chargeguard.log"; then not_ok "pausa ativa não é confundida com remoção"; else ok "pausa ativa não é confundida com remoção"; fi
echo 50 > "$PS/battery/capacity"
wait_value "$PS/battery/input_suspend" 0 60
assert_eq "$(cat "$PS/battery/input_suspend")" 0 "pausa sai pela histerese (cap <= 60%)"
stop_daemon

summary

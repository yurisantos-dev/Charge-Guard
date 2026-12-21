#!/bin/sh
# Envelope: o aviso mostra o valor original e o ajustado, não repete a cada reinício do
# daemon e volta a avisar quando o perfil acima do envelope é reativado.
. "$(dirname "$0")/lib.sh"

make_data; make_sysfs; write_nodes
echo 'HARD_MAX_W=10' >> "$D/settings.conf"
write_profiles 'total|101|0|0|100|0|0'
write_schedule '00:00|total'
run_daemon; wait_kv
if wait_log "acima do envelope" 40; then ok "avisa quando o perfil estoura o envelope"; else not_ok "avisa quando o perfil estoura o envelope"; fi
assert_file_has "$D/log/chargeguard.log" "W 100->10" "aviso mostra o valor original e o ajustado"
stop_daemon
run_daemon; wait_kv; sleep 4
assert_eq "$(grep -c 'acima do envelope' "$D/log/chargeguard.log")" 1 "aviso não repete no reinício do daemon"
write_profiles 'total|101|0|0|0|0|0'
_lw=0; while [ "$_lw" -lt 60 ] && [ -f "$D/state/hard_logged" ]; do sleep 0.25; _lw=$((_lw+1)); done
write_profiles 'total|101|0|0|100|0|0'
_lw=0; while [ "$_lw" -lt 80 ] && [ "$(grep -c 'acima do envelope' "$D/log/chargeguard.log")" -lt 2 ]; do sleep 0.25; _lw=$((_lw+1)); done
assert_eq "$(grep -c 'acima do envelope' "$D/log/chargeguard.log")" 2 "aviso volta quando o perfil clamped é reativado"
stop_daemon
summary

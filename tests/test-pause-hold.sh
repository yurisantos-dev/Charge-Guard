#!/bin/sh
# Regressão: em alguns kernels a própria pausa (input_suspend) zera present/online do USB.
# A pausa do daemon não pode virar "carregador removido"; só histerese/perfil/resume (ou o
# nó já resetado pelo kernel) encerram a pausa.
. "$(dirname "$0")/lib.sh"

_drop_present() { # simula o kernel zerando present/online e o status quando a pausa ativa
  echo 0 > "$PS/usb/present"; echo 0 > "$PS/usb/online"; echo 'Not charging' > "$PS/battery/status"
}

# 1) pausa por capacidade: present/online caem -> pausa segura; retoma pela histerese
make_data; make_sysfs; write_nodes
write_profiles 'total|80|60|0|0|0|0'
write_schedule '00:00|total'
echo 85 > "$PS/battery/capacity"
run_daemon; wait_kv
if wait_value "$PS/battery/input_suspend" 1 40; then ok "pausa por capacidade aplicada"; else not_ok "pausa por capacidade aplicada" "$(cat "$PS/battery/input_suspend")"; fi
_drop_present
if wait_log "não é remoção do cabo" 40; then ok "log explica que present=0 é a pausa"; else not_ok "log explica que present=0 é a pausa"; fi
sleep 4
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "present=0 do input_suspend não libera a pausa"
assert_eq "$(kv PAUSED)" 1 "status continua pausado"
if grep -q "carregador removido — pausa liberada" "$D/log/chargeguard.log"; then not_ok "pausa ativa não é confundida com remoção"; else ok "pausa ativa não é confundida com remoção"; fi
echo 55 > "$PS/battery/capacity"
if wait_value "$PS/battery/input_suspend" 0 60; then ok "retoma pela histerese (cap <= 60%)"; else not_ok "retoma pela histerese (cap <= 60%)" "$(cat "$PS/battery/input_suspend")"; fi
stop_daemon

# 2) cabo removido de verdade (kernel reseta o nó) durante a pausa -> libera
make_data; make_sysfs; write_nodes
write_profiles 'total|80|60|0|0|0|0'
write_schedule '00:00|total'
echo 85 > "$PS/battery/capacity"
run_daemon; wait_kv
if wait_value "$PS/battery/input_suspend" 1 40; then ok "pausa por capacidade aplicada (2)"; else not_ok "pausa por capacidade aplicada (2)" "$(cat "$PS/battery/input_suspend")"; fi
echo 0 > "$PS/battery/input_suspend"
echo 0 > "$PS/usb/present"; echo 0 > "$PS/usb/online"; echo Discharging > "$PS/battery/status"
if wait_log "carregador removido — pausa liberada" 60; then ok "cabo removido (nó resetado) libera a pausa"; else not_ok "cabo removido (nó resetado) libera a pausa" "$(tail -n 3 "$D/log/chargeguard.log")"; fi
sleep 1
assert_eq "$(kv PAUSED)" 0 "pausa liberada (PAUSED=0)"
stop_daemon

# 3) pausa por temperatura: present=0 também não libera; retoma quando esfria
make_data; make_sysfs; write_nodes
write_profiles 'total|101|0|0|0|0|45'
write_schedule '00:00|total'
echo 480 > "$PS/battery/temp"
run_daemon; wait_kv
if wait_value "$PS/battery/input_suspend" 1 40; then ok "pausa por temperatura aplicada"; else not_ok "pausa por temperatura aplicada" "$(cat "$PS/battery/input_suspend")"; fi
_drop_present
if wait_log "não é remoção do cabo" 40; then ok "log explica a pausa (temperatura)"; else not_ok "log explica a pausa (temperatura)"; fi
sleep 4
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "present=0 não libera a pausa por temperatura"
echo 300 > "$PS/battery/temp"
if wait_value "$PS/battery/input_suspend" 0 60; then ok "pausa térmica retoma quando esfria"; else not_ok "pausa térmica retoma quando esfria" "$(cat "$PS/battery/input_suspend")"; fi
stop_daemon
summary

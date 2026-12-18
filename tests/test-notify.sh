#!/bin/sh
# v1.2: notificações do sistema (bateria no alvo, pausa por temperatura, falha de sensor e watchdog).
. "$(dirname "$0")/lib.sh"

_cg() { CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" "$@"; }

make_fake_cmd() { # stub de 'cmd' que registra as chamadas de notificação
  mkdir -p "$D/fakebin"
  cat > "$D/fakebin/cmd" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$NOTIFY_LOG"
exit 0
EOF
  chmod 755 "$D/fakebin/cmd"
  NOTIFY_LOG=$D/notify.log
  : > "$NOTIFY_LOG"
  PATH="$D/fakebin:$PATH"; export PATH
  export NOTIFY_LOG
}
wait_notify() { # padrão [tentativas]
  _wn_p=$1; _wn_n=${2:-40}; _wn_i=0
  while [ "$_wn_i" -lt "$_wn_n" ]; do
    grep -q -- "$_wn_p" "$NOTIFY_LOG" 2>/dev/null && return 0
    sleep 0.25; _wn_i=$((_wn_i+1))
  done
  return 1
}

# 1) cg_notify: monta o comando certo e respeita NOTIFY=0
make_data; make_sysfs; write_nodes
make_fake_cmd
NOTIFY=1
. "$CG_ROOT/lib/cg-common.sh"
cg_notify "tag1" "Título" "Texto de teste"
if wait_notify "notification post -S bigtext -t Título tag1 Texto de teste"; then
  ok "cg_notify chama cmd notification post"
else
  not_ok "cg_notify chama cmd notification post" "$(cat "$NOTIFY_LOG" 2>/dev/null)"
fi
NOTIFY=0
cg_notify "tag2" "T2" "não deve notificar"
sleep 0.3
if grep -q "tag2" "$NOTIFY_LOG" 2>/dev/null; then not_ok "NOTIFY=0 não notifica"; else ok "NOTIFY=0 não notifica"; fi
if _out=$(_cg notify "notificação de teste" 2>&1) && wait_notify "notificação de teste"; then
  ok "cgctl notify envia teste"
else
  not_ok "cgctl notify envia teste" "$_out"
fi

# 2) bateria no alvo -> notificação
make_data; make_sysfs; write_nodes; make_fake_cmd
echo 'NOTIFY=1' >> "$D/settings.conf"
write_profiles 'total|64|60|0|0|0|0'
write_schedule '00:00|total'
run_daemon; wait_kv
if wait_notify "Bateria no alvo: 64%"; then ok "notifica bateria no alvo"; else not_ok "notifica bateria no alvo" "$(cat "$NOTIFY_LOG" 2>/dev/null)"; fi
stop_daemon

# 3) pausa por temperatura -> notificação
make_data; make_sysfs; write_nodes; make_fake_cmd
echo 'NOTIFY=1' >> "$D/settings.conf"
write_profiles 'total|101|0|0|0|0|45'
write_schedule '00:00|total'
echo 480 > "$PS/battery/temp"
run_daemon; wait_kv
if wait_notify "Carga pausada por temperatura"; then ok "notifica pausa por temperatura"; else not_ok "notifica pausa por temperatura" "$(cat "$NOTIFY_LOG" 2>/dev/null)"; fi
stop_daemon

# 4) falha de sensor (temperatura ilegível) -> notificação
make_data; make_sysfs; write_nodes; make_fake_cmd
echo 'NOTIFY=1' >> "$D/settings.conf"
write_profiles 'total|101|0|0|0|0|45'
write_schedule '00:00|total'
: > "$PS/battery/temp"
run_daemon; wait_kv
if wait_notify "Falha de sensor" 60; then ok "notifica falha de sensor"; else not_ok "notifica falha de sensor" "$(cat "$NOTIFY_LOG" 2>/dev/null)"; fi
stop_daemon

# 5) watchdog reiniciado -> notificação
make_data; make_sysfs; write_nodes; make_fake_cmd
echo 'NOTIFY=1' >> "$D/settings.conf"
echo 'WD_INTERVAL=5' >> "$D/settings.conf"
write_profiles 'total|101|0|0|0|0|0'
write_schedule '00:00|total'
run_daemon; wait_kv
_i=0; while [ "$_i" -lt 40 ] && ! cg_pid_alive "$D/state/cgwatch.pid" cgwatch; do sleep 0.25; _i=$((_i+1)); done
_cpid=$(cat "$D/state/cgd.pid" 2>/dev/null)
[ -n "$_cpid" ] && kill -9 "$_cpid" 2>/dev/null
if wait_notify "Watchdog reiniciou o daemon" 80; then ok "notifica watchdog reiniciado"; else not_ok "notifica watchdog reiniciado" "$(cat "$NOTIFY_LOG" 2>/dev/null)"; fi
_cg stop >/dev/null 2>&1
sleep 1

summary

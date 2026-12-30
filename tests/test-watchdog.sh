#!/bin/sh
# Regressão: heartbeat velho com o daemon VIVO respondendo a USR1 (aparelho suspenso) não pode
# reiniciar o daemon; daemon travado (SIGSTOP, não responde ao USR1) continua sendo reiniciado.
. "$(dirname "$0")/lib.sh"

make_data; make_sysfs; write_nodes
echo 'WD_INTERVAL=5' >> "$D/settings.conf"
write_profiles 'total|101|0|0|0|0|0'
write_schedule '00:00|total'

# "cgd" falso: grava heartbeat; ao receber USR1 (cg_kick) grava o heartbeat de novo.
# É o que um daemon dormindo faz quando o watchdog o acorda depois de uma suspensão.
cat > "$D/fake-cgd" <<'EOF'
#!/bin/sh
ST="$CG_DATA/state"
_hb() { echo "$(date +%s)" > "$ST/heartbeat"; _up=$(cut -d. -f1 /proc/uptime 2>/dev/null); echo "${_up:-0}" > "$ST/heartbeat_up"; }
echo $$ > "$ST/cgd.pid"
_hb
trap '_hb; echo usr1 >> "$ST/fake_usr1"' USR1
while :; do sleep 1; done
EOF
chmod 755 "$D/fake-cgd"

CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$D/fake-cgd" >/dev/null 2>&1 &
_lw=0; while [ "$_lw" -lt 40 ] && [ ! -s "$D/state/cgd.pid" ]; do sleep 0.25; _lw=$((_lw+1)); done
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgwatch" >/dev/null 2>&1 &
_lw=0; while [ "$_lw" -lt 40 ] && [ ! -s "$D/state/cgwatch.pid" ]; do sleep 0.25; _lw=$((_lw+1)); done
if [ -s "$D/state/cgwatch.pid" ]; then ok "watchdog subiu"; else not_ok "watchdog subiu"; fi
sleep 2
_fpid=$(cat "$D/state/cgd.pid" 2>/dev/null)

_stale() { # heartbeat velho (como depois de o aparelho dormir)
  _hb=$(cat "$D/state/heartbeat" 2>/dev/null); [ -n "$_hb" ] || _hb=$(date +%s)
  echo $(( _hb - 600 )) > "$D/state/heartbeat"
  _up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
  if [ -n "$_up" ] && [ "$_up" -gt 600 ]; then echo $(( _up - 600 )) > "$D/state/heartbeat_up"; else echo 0 > "$D/state/heartbeat_up"; fi
}

# 1) daemon vivo (dormindo): o watchdog manda USR1, o heartbeat renova e NÃO reinicia
_stale
if wait_log "respondeu ao USR1" 60; then ok "watchdog acorda o daemon com USR1 (sem reiniciar)"; else not_ok "watchdog acorda o daemon com USR1 (sem reiniciar)"; fi
assert_eq "$(cat "$D/state/cgd.pid" 2>/dev/null)" "$_fpid" "heartbeat velho com daemon vivo não reinicia o daemon"
assert_file_has "$D/log/chargeguard.log" "respondeu ao USR1" "log registra que o daemon respondeu ao USR1"
if grep -q "sem heartbeat" "$D/log/chargeguard.log"; then not_ok "não reinicia por heartbeat velho"; else ok "não reinicia por heartbeat velho"; fi

# 2) daemon travado (SIGSTOP) não responde ao USR1: o watchdog reinicia
_cur=$(cat "$D/state/cgd.pid" 2>/dev/null)
kill -STOP "$_cur" 2>/dev/null
_stale
_lw=0; while [ "$_lw" -lt 80 ]; do
  _np=$(cat "$D/state/cgd.pid" 2>/dev/null)
  [ -n "$_np" ] && [ "$_np" != "$_cur" ] && break
  sleep 0.5; _lw=$((_lw+1))
done
_np=$(cat "$D/state/cgd.pid" 2>/dev/null)
if [ -n "$_np" ] && [ "$_np" != "$_cur" ]; then ok "daemon travado é reiniciado pelo watchdog"; else not_ok "daemon travado é reiniciado pelo watchdog" "pid=$_np"; fi
assert_file_has "$D/log/chargeguard.log" "sem heartbeat" "log registra o reinício por heartbeat"
kill -9 "$_cur" 2>/dev/null   # garante que o processo parado não fica para trás

CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" stop >/dev/null 2>&1
DPID=
sleep 1

# 3) o watchdog não confunde suspensão com daemon travado: o sono do próprio watchdog esticou
_ws=$(CG_ROOT=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" -c '. "$CG_ROOT/lib/cg-common.sh"; watch_suspended 300 30 && printf S; watch_suspended 40 30 && printf X || printf N' 2>&1)
assert_eq "$_ws" "SN" "watch_suspended: 300s de parede p/ sono de 30s = suspensão; 40s = normal"

# 4) USR1 no cgd real renova o heartbeat mesmo no meio do sono (cg_kick e probe do watchdog)
make_data; make_sysfs; write_nodes
echo 'INTERVAL_CHARGING=30' >> "$D/settings.conf"
write_profiles 'total|101|0|0|0|0|0'
write_schedule '00:00|total'
run_daemon; wait_kv
# espera o relógio virar: o heartbeat é epoch em segundos; se o trap rodar no mesmo
# segundo do ciclo 1 o valor não muda e o teste não veria a renovação
sleep 1.2
_hb1=$(cat "$D/state/heartbeat" 2>/dev/null)
_cp=$(cat "$D/state/cgd.pid" 2>/dev/null)
kill -USR1 "$_cp" 2>/dev/null
_lw=0; while [ "$_lw" -lt 12 ] && [ "$(cat "$D/state/heartbeat" 2>/dev/null)" = "$_hb1" ]; do sleep 0.25; _lw=$((_lw+1)); done
if [ -n "$_hb1" ] && [ "$(cat "$D/state/heartbeat" 2>/dev/null)" != "$_hb1" ]; then ok "USR1 renova o heartbeat do cgd real durante o sono"; else not_ok "USR1 renova o heartbeat do cgd real durante o sono" "hb=$_hb1"; fi
stop_daemon
summary

#!/bin/sh
# Regressão: despertar para a agenda (SCHED_WAKE) — arma o alarme RTC para o próximo horário
# (horário - WAKE_LEAD_S), segura um wakelock na janela final, troca o perfil no horário e
# rearma para o próximo dia; sem RTC usa o wakelock como fallback; com SCHED_WAKE=0 não arma nada.
# Usa arquivos falsos (CG_RTC_WAKEALARM / CG_WAKE_LOCK / CG_WAKE_UNLOCK) no lugar de /sys.
. "$(dirname "$0")/lib.sh"

_next_hhmm() { # define _bt (epoch do próximo minuto, >=20s) e _hhmm (HH:MM)
  _n=$(date +%s); _bt=$(( _n - _n % 60 + 60 ))
  [ $(( _bt - _n )) -lt 30 ] && _bt=$(( _bt + 60 ))
  _hhmm=$(date -d "@$_bt" +%H:%M)
  if [ "$_hhmm" = "00:00" ]; then   # evita colidir com a linha 00:00|noite da agenda
    _bt=$(( _bt + 60 )); _hhmm=$(date -d "@$_bt" +%H:%M)
  fi
}
_armed() { _v=$(cat "$1" 2>/dev/null); [ -n "$_v" ] && [ "$_v" != "0" ]; }

# 1) RTC + wakelock: alarme armado, lock na janela, troca no horário, rearmado p/ amanhã
make_data; make_sysfs; write_nodes
_next_hhmm
echo 'SCHED_WAKE=1' >> "$D/settings.conf"
echo 'WAKE_LEAD_S=20' >> "$D/settings.conf"
write_profiles 'noite|80|60|0|0|0|0' 'carga_total|101|0|0|0|0|0'
write_schedule '00:00|noite' "$_hhmm|carga_total"
mkdir -p "$S/rtc0"; : > "$S/rtc0/wakealarm"; : > "$S/wake_lock"; : > "$S/wake_unlock"
export CG_RTC_WAKEALARM="$S/rtc0/wakealarm" CG_WAKE_LOCK="$S/wake_lock" CG_WAKE_UNLOCK="$S/wake_unlock"
run_daemon; wait_kv

_lw=0; while [ "$_lw" -lt 40 ]; do _armed "$S/rtc0/wakealarm" && break; sleep 0.25; _lw=$((_lw+1)); done
_a=$(cat "$S/rtc0/wakealarm" 2>/dev/null); _exp=$(( _bt - 20 ))
if _armed "$S/rtc0/wakealarm" && [ "$_a" -ge $(( _exp - 2 )) ] && [ "$_a" -le $(( _exp + 2 )) ]; then ok "alarme RTC armado para horário - WAKE_LEAD_S ($_exp)"; else not_ok "alarme RTC armado para horário - WAKE_LEAD_S" "armado=$_a exp=$_exp"; fi
assert_file_has "$D/log/chargeguard.log" "alarme RTC armado" "log registra o alarme RTC"
: > "$S/wake_unlock"   # limpa eventual soltura do startup

_lw=0; while [ "$_lw" -lt 400 ] && [ ! -s "$S/wake_lock" ]; do sleep 0.25; _lw=$((_lw+1)); done
if [ -s "$S/wake_lock" ]; then ok "wakelock segurado na janela final"; else not_ok "wakelock segurado na janela final"; fi

_lw=0; while [ "$_lw" -lt 240 ]; do
  [ "$(kv PROFILE 2>/dev/null)" = "carga_total" ] && break
  sleep 0.25; _lw=$((_lw+1))
done
_late=$(( $(date +%s) - _bt ))
# CI (Linux) troca em ~1-2s; ambiente lento (MSYS) pode chegar a ~8s — o importante é não atrasar minutos
if [ "$(kv PROFILE)" = "carga_total" ] && [ "$_late" -le 10 ]; then ok "perfil trocado no horário (${_late}s de atraso)"; else not_ok "perfil trocado no horário" "perfil=$(kv PROFILE) atraso=${_late}s"; fi
assert_file_has "$D/log/chargeguard.log" "noite -> carga_total (schedule" "log registra a troca de perfil da agenda"

_lw=0; while [ "$_lw" -lt 40 ] && [ ! -s "$S/wake_unlock" ]; do sleep 0.25; _lw=$((_lw+1)); done
if [ -s "$S/wake_unlock" ]; then ok "wakelock solto depois da troca"; else not_ok "wakelock solto depois da troca"; fi

_lw=0; _a2=
while [ "$_lw" -lt 60 ]; do
  _a2=$(cat "$S/rtc0/wakealarm" 2>/dev/null)
  [ -n "$_a2" ] && [ "$_a2" != "$_a" ] && [ "$_a2" != "0" ] && break
  sleep 0.25; _lw=$((_lw+1))
done
# próximo alvo depois do horário = o que vier primeiro: meia-noite (00:00|noite) ou o HH:MM do dia seguinte
_mid=$(date -d "$(date -d "@$_bt" +%F) 00:00" +%s); [ "$_mid" -le "$_bt" ] && _mid=$(( _mid + 86400 ))
_nxt2=$(( _bt + 86400 )); [ "$_mid" -lt "$_nxt2" ] && _nxt2=$_mid
_exp2=$(( _nxt2 - 20 ))
if [ -n "$_a2" ] && [ "$_a2" -ge $(( _exp2 - 3 )) ] && [ "$_a2" -le $(( _exp2 + 3 )) ]; then ok "alarme rearmado para o próximo dia ($_exp2)"; else not_ok "alarme rearmado para o próximo dia" "armado=$_a2 exp=$_exp2"; fi
stop_daemon

# 2) sem RTC: fallback wakelock (janela = WAKE_LEAD_S) — não espera o horário
make_data; make_sysfs; write_nodes
_next_hhmm
echo 'SCHED_WAKE=1' >> "$D/settings.conf"
echo 'WAKE_LEAD_S=300' >> "$D/settings.conf"
write_profiles 'noite|80|60|0|0|0|0' 'carga_total|101|0|0|0|0|0'
write_schedule '00:00|noite' "$_hhmm|carga_total"
: > "$S/wake_lock"; : > "$S/wake_unlock"
export CG_RTC_WAKEALARM="$S/rtc0/nao-existe" CG_WAKE_LOCK="$S/wake_lock" CG_WAKE_UNLOCK="$S/wake_unlock"
run_daemon; wait_kv
_lw=0; while [ "$_lw" -lt 40 ] && [ ! -s "$S/wake_lock" ]; do sleep 0.25; _lw=$((_lw+1)); done
if [ -s "$S/wake_lock" ]; then ok "fallback: wakelock segurado sem RTC"; else not_ok "fallback: wakelock segurado sem RTC"; fi
assert_file_has "$D/log/chargeguard.log" "sem wakealarm RTC" "log avisa que está sem RTC"
: > "$S/wake_unlock"
stop_daemon
if [ -s "$S/wake_unlock" ]; then ok "fallback: wakelock solto no stop"; else not_ok "fallback: wakelock solto no stop"; fi

# 3) SCHED_WAKE=0: não arma alarme nem segura wakelock
make_data; make_sysfs; write_nodes
_next_hhmm
echo 'SCHED_WAKE=0' >> "$D/settings.conf"
write_profiles 'noite|80|60|0|0|0|0' 'carga_total|101|0|0|0|0|0'
write_schedule '00:00|noite' "$_hhmm|carga_total"
: > "$S/wakealarm3"; : > "$S/wake_lock3"; : > "$S/wake_unlock3"
export CG_RTC_WAKEALARM="$S/wakealarm3" CG_WAKE_LOCK="$S/wake_lock3" CG_WAKE_UNLOCK="$S/wake_unlock3"
run_daemon; wait_kv; sleep 2
if _armed "$S/wakealarm3" || [ -s "$S/wake_lock3" ]; then not_ok "SCHED_WAKE=0 não arma alarme nem wakelock"; else ok "SCHED_WAKE=0 não arma alarme nem wakelock"; fi
stop_daemon
summary

#!/bin/sh
# Features das versões v1.2–v1.6.3 (antes em test-v12, test-v13, test-v14 e test-v163):
# envelope de segurança, settings em lote, histórico/sessão, doctor, export/import;
# agenda por dia, cooldown por perfil, "pronto até", resumo diário, limite nativo;
# carregador, tempo até cheio, saúde da bateria; pausa sobrevive a reinício forçado.
. "$(dirname "$0")/lib.sh"

_cg() { CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" "$@"; }

# ============================================================================
# v1.2 — envelope, settings em lote, histórico/sessão, doctor e export/import
# ============================================================================
make_data
make_sysfs
write_nodes
write_schedule '00:00|total'

# teto de potência
echo 'HARD_MAX_W=10' >> "$D/settings.conf"
write_profiles 'total|101|0|0|100|0|0'
run_daemon
if wait_kv; then ok "daemon subiu (v1.2)"; else not_ok "daemon subiu (v1.2)"; fi
sleep 5
_u=$(cat "$PS/battery/constant_charge_current_max")
if [ -n "$_u" ] && [ "$_u" -lt 12000000 ]; then ok "teto de W aplicado (nó=$_u)"; else not_ok "teto de W aplicado" "nó=$_u"; fi
assert_file_has "$D/log/chargeguard.log" "envelope" "log registra o envelope"
sleep 3
if [ -f "$D/state/history.csv" ] && [ "$(wc -l < "$D/state/history.csv")" -ge 2 ]; then ok "histórico sendo gravado"; else not_ok "histórico sendo gravado"; fi
_sm=$(kv SESSION_MWH)
if [ "${_sm:-0}" -gt 0 ]; then ok "energia da sessão acumulada (${_sm}mWh)"; else not_ok "energia da sessão acumulada" "=$_sm"; fi
stop_daemon

# teto de temperatura (HARD_MAX_TEMP)
echo 520 > "$PS/battery/temp"
write_profiles 'total|101|0|0|0|0|60'
run_daemon
wait_kv
sleep 5
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "teto de temperatura pausa"
stop_daemon
echo 300 > "$PS/battery/temp"

# settings em lote
B64=$(printf '%s\n' 'HARD_MAX_W=30' 'HISTORY_SEC=3' 'LOG_LEVEL=WARN' | base64 | tr -d '\n')
if _cg save-b64 settings "$B64" > "$D/save-set.out" 2>&1; then ok "settings salvos em lote"; else not_ok "settings salvos em lote" "$(cat "$D/save-set.out")"; fi
assert_file_has "$D/settings.conf" "HARD_MAX_W=30" "HARD_MAX_W gravado"
assert_file_has "$D/settings.conf" "HISTORY_SEC=3" "HISTORY_SEC gravado"
B64=$(printf '%s\n' 'LOG_LEVEL=FOO' | base64 | tr -d '\n')
if _cg save-b64 settings "$B64" >/dev/null 2>&1; then not_ok "settings inválidos rejeitados"; else ok "settings inválidos rejeitados"; fi

# doctor
_out=$(CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgdoctor" 2>&1)
case $_out in *"ChargeGuard doctor"*) ok "doctor executa" ;; *) not_ok "doctor executa" "$_out" ;; esac
case $_out in *"profiles.conf válido"*) ok "doctor valida perfis" ;; *) not_ok "doctor valida perfis" ;; esac

# export/import
export CG_EXPORT_DIR=$D/export
_cg export > "$D/export.out" 2>&1
_arc=$(ls "$D/export"/chargeguard-*.tar.gz 2>/dev/null | head -n 1)
if [ -n "$_arc" ] && [ -f "$_arc" ]; then ok "backup exportado"; else not_ok "backup exportado"; fi
if [ -n "$_arc" ] && tar -tzf "$_arc" 2>/dev/null | grep -q 'profiles.conf'; then ok "backup contém profiles.conf"; else not_ok "backup contém profiles.conf"; fi
echo 'noite|70|50|0|0|0|40' > "$D/profiles.conf"
[ -n "$_arc" ] && _cg import "$_arc" > "$D/import.out" 2>&1
assert_file_has "$D/profiles.conf" "total|101" "import restaurou profiles"
unset CG_EXPORT_DIR

# ============================================================================
# v1.3 — agenda por dia, cooldown por perfil, "pronto até", resumo diário e limite nativo
# ============================================================================
# agenda por dia da semana
make_data; make_sysfs; write_nodes
_nowh=$(date +%H:%M); _dow=$(date +%w)
write_profiles 'total|101|0|0|0|0|0'
write_schedule "$_nowh|total|$_dow"
_out=$(_cg schedule 2>&1)
case $_out in *"* $_nowh  total"*) ok "agenda marca o vigente do dia" ;; *) not_ok "agenda marca o vigente do dia" "$_out" ;; esac
_bad=$(( (_dow + 1) % 7 ))
write_schedule "23:59|total|$_bad"
export CG_ROOT
_out=$(CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" -c '. "$CG_ROOT/lib/cg-common.sh"; sched_resolve "$(hhmm_to_min "$(date +%H:%M)")"; echo "ND=$SCHED_NEXT_DAY"' 2>&1)
case $_out in *"ND=0"*) not_ok "agenda respeita o filtro de dia" "$_out" ;; *) ok "agenda respeita o filtro de dia" ;; esac

# cooldown por perfil (1000 mA em vez do global 2000)
make_data; make_sysfs; write_nodes
write_profiles 'total|101|0|0|0|30|45|1000'
write_schedule '00:00|total'
echo 400 > "$PS/battery/temp"
run_daemon; wait_kv; sleep 5
_l=$(cat "$PS/battery/constant_charge_current_max")
if [ -n "$_l" ] && [ "$_l" -le 1200000 ]; then ok "cooldown por perfil aplicado (nó=$_l)"; else not_ok "cooldown por perfil aplicado" "nó=$_l"; fi
stop_daemon

# pronto até
make_data; make_sysfs; write_nodes
write_profiles 'total|80|60|0|0|0|0'
write_schedule '00:00|total'
cat > "$D/ready.conf" <<'EOF'
READY_ENABLED=1
READY_BY=23:59
READY_TARGET=80
READY_PROFILE=total
READY_DAYS=*
READY_FROM=00:00
READY_MARGIN_MIN=30
READY_RATE_MA=10000
READY_BATTERY_MAH=5000
EOF
run_daemon; wait_kv; sleep 3
_rs=$(kv READY_STATE); _rt=$(kv READY_TARGET); _pa=$(kv PAUSE_AT)
case $_rs in waiting|charging|done) ok "pronto até ativo ($_rs)" ;; *) not_ok "pronto até ativo" "$_rs" ;; esac
[ "$_rt" = 80 ] && ok "pronto até alvo 80%" || not_ok "pronto até alvo 80%" "$_rt"
[ "$_pa" = 80 ] && ok "pronto até usa o alvo como pausa" || not_ok "pronto até usa o alvo como pausa" "$_pa"
stop_daemon

# resumo diário
make_data; make_sysfs; write_nodes
write_profiles 'total|101|0|0|0|0|0'
write_schedule '00:00|total'
run_daemon; wait_kv; sleep 6
if [ -f "$D/state/daily.csv" ]; then
  _mwh=$(tail -n 1 "$D/state/daily.csv" | cut -d, -f2)
  if [ -n "$_mwh" ] && [ "$_mwh" -gt 0 ]; then ok "daily.csv com energia (${_mwh}mWh)"; else not_ok "daily.csv com energia" "$_mwh"; fi
  _out=$(_cg daily 2>&1)
  case $_out in *"date,mwh"*) ok "cgctl daily lê o resumo" ;; *) not_ok "cgctl daily lê o resumo" "$_out" ;; esac
else
  not_ok "daily.csv criado"
fi
stop_daemon

# limite nativo experimental
make_data; make_sysfs; write_nodes
echo 'USE_NATIVE_THRESHOLD=1' >> "$D/settings.conf"
write_profiles 'total|64|60|0|0|0|0'
write_schedule '00:00|total'
run_daemon; wait_kv; sleep 4
_th=$(cat "$PS/battery/charge_control_end_threshold")
_sw=$(cat "$PS/battery/input_suspend")
_nc=$(kv NATIVE_CAP)
[ "$_th" = 64 ] && ok "limite nativo aplicado (64%)" || not_ok "limite nativo aplicado" "$_th"
[ "$_sw" = 0 ] && ok "limite nativo não usa a pausa" || not_ok "limite nativo não usa a pausa" "$_sw"
[ "$_nc" = 1 ] && ok "status native_cap=1" || not_ok "status native_cap=1" "$_nc"
stop_daemon
_th2=$(cat "$PS/battery/charge_control_end_threshold")
[ "$_th2" = 100 ] && ok "limite nativo restaurado no stop" || not_ok "limite nativo restaurado no stop" "$_th2"

# validação do ready
B64=$(printf '%s\n' 'READY_ENABLED=1' 'READY_BY=07:00' 'READY_TARGET=80' 'READY_PROFILE=total' 'READY_DAYS=1-5' 'READY_FROM=18:00' 'READY_MARGIN_MIN=30' 'READY_RATE_MA=2500' 'READY_BATTERY_MAH=5000' | base64 | tr -d '\n')
if _cg save-b64 ready "$B64" > "$D/save-ready.out" 2>&1; then ok "ready.conf salvo"; else not_ok "ready.conf salvo" "$(cat "$D/save-ready.out")"; fi
assert_file_has "$D/ready.conf" "READY_TARGET=80" "ready.conf gravado"
B64=$(printf '%s\n' 'READY_ENABLED=1' 'READY_BY=07:00' 'READY_TARGET=999' 'READY_PROFILE=total' 'READY_DAYS=*' 'READY_FROM=18:00' 'READY_MARGIN_MIN=30' 'READY_RATE_MA=2500' 'READY_BATTERY_MAH=5000' | base64 | tr -d '\n')
if _cg save-b64 ready "$B64" >/dev/null 2>&1; then not_ok "ready inválido rejeitado"; else ok "ready inválido rejeitado"; fi

# ============================================================================
# v1.4 — carregador, tempo até cheio, saúde da bateria, último evento e NEXT_TS
# ============================================================================
make_data
make_sysfs
write_nodes
write_profiles 'total|80|70|0|0|0|0'
write_schedule '00:00|total'

run_daemon
if ! wait_kv; then not_ok "daemon não publicou status"; summary; exit 1; fi
sleep 2

# carregador e potência negociada
assert_eq "$(kv CHG_TYPE)" "DCP" "tipo de carregador lido"
assert_eq "$(kv CHG_VNOW)" "9000" "tensão de entrada (mV)"
assert_eq "$(kv CHG_IMAX)" "3000" "corrente máxima negociada (mA)"
assert_eq "$(kv CHG_PMAX)" "27000" "potência negociada (mW)"

# tempo até cheio (estimativa quando time_to_full_now=0)
assert_eq "$(kv TTF_S)" "2400" "tempo até cheio estimado"
assert_eq "$(kv TTF_SRC)" "est" "origem da estimativa"

# saúde da bateria
assert_eq "$(kv HEALTH_PCT)" "96" "saúde da bateria (%)"
assert_eq "$(kv HEALTH_FULL_MAH)" "5000" "mAh quando cheia"
assert_eq "$(kv HEALTH_DESIGN_MAH)" "5200" "mAh de projeto"
assert_eq "$(kv HEALTH_CYCLES)" "120" "ciclos"

# contagem para a próxima troca
_nts=$(kv NEXT_TS)
if [ -n "$_nts" ] && [ "$_nts" -gt "$(date +%s)" ]; then ok "NEXT_TS no futuro"; else not_ok "NEXT_TS inválido" "$_nts"; fi

# último evento: pausa e retomada manuais
_cg pause >/dev/null 2>&1
sleep 3
assert_eq "$(kv LAST_EVENT)" "pausou" "evento de pausa"
assert_eq "$(kv LAST_EVENT_REASON)" "manual" "motivo da pausa"
_cg resume >/dev/null 2>&1
sleep 3
assert_eq "$(kv LAST_EVENT)" "retomou" "evento de retomada"

# time_to_full_now do kernel tem prioridade sobre a estimativa
echo 1800 > "$PS/battery/time_to_full_now"
sleep 3
assert_eq "$(kv TTF_S)" "1800" "tempo até cheio via sysfs"
assert_eq "$(kv TTF_SRC)" "sysfs" "origem sysfs"

stop_daemon

# ============================================================================
# v1.6.3 — pausa sobrevive a reinício forçado; 'online' conta como presença
# ============================================================================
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

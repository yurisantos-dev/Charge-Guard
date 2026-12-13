#!/bin/sh
# v1.3: agenda por dia, cooldown por perfil, "pronto até", resumo diário e limite nativo.
. "$(dirname "$0")/lib.sh"

_cg() { CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" "$@"; }

# 1) agenda por dia da semana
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

# 2) cooldown por perfil (1000 mA em vez do global 2000)
make_data; make_sysfs; write_nodes
write_profiles 'total|101|0|0|0|30|45|1000'
write_schedule '00:00|total'
echo 400 > "$PS/battery/temp"
run_daemon; wait_kv; sleep 5
_l=$(cat "$PS/battery/constant_charge_current_max")
if [ -n "$_l" ] && [ "$_l" -le 1200000 ]; then ok "cooldown por perfil aplicado (nó=$_l)"; else not_ok "cooldown por perfil aplicado" "nó=$_l"; fi
stop_daemon

# 3) pronto até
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

# 4) resumo diário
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

# 5) limite nativo experimental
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

# 6) validação do ready
B64=$(printf '%s\n' 'READY_ENABLED=1' 'READY_BY=07:00' 'READY_TARGET=80' 'READY_PROFILE=total' 'READY_DAYS=1-5' 'READY_FROM=18:00' 'READY_MARGIN_MIN=30' 'READY_RATE_MA=2500' 'READY_BATTERY_MAH=5000' | base64 | tr -d '\n')
if _cg save-b64 ready "$B64" > "$D/save-ready.out" 2>&1; then ok "ready.conf salvo"; else not_ok "ready.conf salvo" "$(cat "$D/save-ready.out")"; fi
assert_file_has "$D/ready.conf" "READY_TARGET=80" "ready.conf gravado"
B64=$(printf '%s\n' 'READY_ENABLED=1' 'READY_BY=07:00' 'READY_TARGET=999' 'READY_PROFILE=total' 'READY_DAYS=*' 'READY_FROM=18:00' 'READY_MARGIN_MIN=30' 'READY_RATE_MA=2500' 'READY_BATTERY_MAH=5000' | base64 | tr -d '\n')
if _cg save-b64 ready "$B64" >/dev/null 2>&1; then not_ok "ready inválido rejeitado"; else ok "ready inválido rejeitado"; fi

summary

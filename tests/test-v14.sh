#!/bin/sh
# v1.4.0: contagem para a próxima troca, último evento, carregador,
# tempo até cheio e saúde da bateria.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
write_nodes
write_profiles 'total|80|70|0|0|0|0'
write_schedule '00:00|total'

cg() { CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" "$@"; }

run_daemon
if ! wait_kv; then fail "daemon não publicou status"; summary; exit 1; fi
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
[ "$_nts" -gt "$(date +%s)" ] && ok "NEXT_TS no futuro" || fail "NEXT_TS inválido ($_nts)"

# último evento: pausa e retomada manuais
cg pause >/dev/null 2>&1
sleep 3
assert_eq "$(kv LAST_EVENT)" "pausou" "evento de pausa"
assert_eq "$(kv LAST_EVENT_REASON)" "manual" "motivo da pausa"
cg resume >/dev/null 2>&1
sleep 3
assert_eq "$(kv LAST_EVENT)" "retomou" "evento de retomada"

# time_to_full_now do kernel tem prioridade sobre a estimativa
echo 1800 > "$PS/battery/time_to_full_now"
sleep 3
assert_eq "$(kv TTF_S)" "1800" "tempo até cheio via sysfs"
assert_eq "$(kv TTF_SRC)" "sysfs" "origem sysfs"

stop_daemon
summary

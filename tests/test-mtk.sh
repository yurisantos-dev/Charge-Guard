#!/bin/sh
# Suporte MediaTek: pausa/corrente em mtk_charger, carregador, saúde e descoberta.
. "$(dirname "$0")/lib.sh"

make_data
make_mtk_sysfs
write_nodes_mtk
write_profiles 'total|64|60|0|0|0|0'
write_schedule '00:00|total'

cg() { CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom CG_PLATFORM=mediatek "$SH" "$CG_ROOT/bin/cgctl" "$@"; }

run_daemon
if ! wait_kv; then fail "daemon não publicou status"; summary; exit 1; fi
sleep 2

assert_eq "$(kv SW_OK)" "1" "nó de pausa MTK gravável"
assert_eq "$(kv CUR_OK)" "1" "nó de corrente MTK gravável"
assert_eq "$(kv CHG_TYPE)" "PD" "tipo via mtk_charger/chr_type"
assert_eq "$(kv CHG_VNOW)" "9000" "tensão via mtk_charger/voltage_now"
assert_eq "$(kv CHG_IMAX)" "3000" "corrente via mtk_charger/current_max"
assert_eq "$(kv CHG_PMAX)" "27000" "potência negociada MTK"
assert_eq "$(kv HEALTH_PCT)" "96" "saúde no MTK"
assert_eq "$(kv TTF_SRC)" "est" "estimativa de tempo até cheio"
assert_eq "$(cg status | grep -c 'Plataforma: mediatek')" "1" "plataforma detectada"

# último evento (pausa/retomada) no MTK
cg pause >/dev/null 2>&1; sleep 3
assert_eq "$(kv LAST_EVENT)" "pausou" "pausa MTK"
cg resume >/dev/null 2>&1; sleep 3
assert_eq "$(kv LAST_EVENT)" "retomou" "retomada MTK"

# descoberta MTK: encontra charging_enabled e input_current_limit
stop_daemon
KFLAG=$S/kernel.on
start_kernel() {
  : > "$KFLAG"
  (
    while [ -f "$KFLAG" ]; do
      _en=$(cat "$PS/mtk_charger/charging_enabled" 2>/dev/null)
      if [ "$_en" = 0 ]; then echo Discharging > "$PS/battery/status"; else echo Charging > "$PS/battery/status"; fi
      _lim=$(cat "$PS/mtk_charger/input_current_limit" 2>/dev/null)
      case $_lim in ''|*[!0-9]*) _lim=3000000;; esac
      if [ "$_lim" -lt 2000000 ]; then echo 1000000 > "$PS/battery/current_now"; else echo 3000000 > "$PS/battery/current_now"; fi
      sleep 0.2
    done
  ) &
  KPID=$!
}
stop_kernel() { rm -f "$KFLAG"; [ -n "${KPID:-}" ] && wait "$KPID" 2>/dev/null; KPID=; }
start_kernel
OUT=$D/discover-mtk.out
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom CG_PLATFORM=mediatek CG_DISCOVER_START=0 \
  "$SH" "$CG_ROOT/bin/cgctl" discover --force > "$OUT" 2>&1
assert_eq "$?" "0" "discover MTK termina"
assert_file_has "$D/nodes.conf" "mtk_charger/charging_enabled" "pausa MTK descoberta"
assert_file_has "$D/nodes.conf" "mtk_charger/input_current_limit" "corrente MTK descoberta"
assert_file_has "$OUT" "plataforma: mediatek" "plataforma no discover"
stop_kernel

summary

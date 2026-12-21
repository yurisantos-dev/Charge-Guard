#!/bin/sh
# Helpers dos testes do ChargeGuard — sysfs falso, sem aparelho.
CG_ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
SH=${SH:-sh}
PASS=0; FAIL=0

ok() { PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
not_ok() { FAIL=$((FAIL+1)); printf 'FAIL %s%s\n' "$1" "${2:+: $2}"; }
assert_eq() { if [ "$1" = "$2" ]; then ok "$3"; else not_ok "$3" "esperado [$2] obtido [$1]"; fi; }
assert_ne() { if [ "$1" != "$2" ]; then ok "$3"; else not_ok "$3" "não deveria ser [$2]"; fi; }
assert_file_eq() { _v=$(cat "$1" 2>/dev/null); if [ "$_v" = "$2" ]; then ok "$3"; else not_ok "$3" "$1 esperado [$2] obtido [$_v]"; fi; }
assert_file_has() { if grep -q -- "$2" "$1" 2>/dev/null; then ok "$3"; else not_ok "$3" "'$2' não encontrado em $1"; fi; }
summary() { printf '\n%s: %d ok, %d falha(s)\n' "${0##*/}" "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]; }

new_tmp() { mktemp -d 2>/dev/null || mktemp -d -t cgtest; }

make_data() {
  D=$(new_tmp); mkdir -p "$D/state" "$D/log"
  cat > "$D/settings.conf" <<'EOF'
ENABLED=1
INTERVAL_CHARGING=2
INTERVAL_IDLE=2
LOG_LEVEL=DBG
LOG_STATS_MIN=0
TEMP_HYST=3
COOLDOWN_MA=2000
CUR_MIN_MA=500
CUR_MAX_MA=12000
POWER_TOL_HIGH=105
POWER_TOL_LOW=85
RESTORE_ON_EXIT=1
DISABLE_PHANTOM_KILLER=0
OOM_PROTECT=0
NOTIFY=0
RELEASE_ON_UNPLUG=1
CURRENT_NOW_DIV=1000
VOLTAGE_NOW_DIV=1000
ACC_STANDBY=0
WD_INTERVAL=30
TEMP_MULT=1
PAUSE_ON_TEMP_FAIL=1
PAUSE_UNPLUG_MAX_S=1800
HARD_MAX_TEMP=52
HARD_MAX_W=60
HARD_MAX_MA=15000
HISTORY_SEC=2
HISTORY_MAX_KB=64
USE_NATIVE_THRESHOLD=0
EOF
}

make_sysfs() {
  S=$(new_tmp)
  PS=$S/power_supply
  mkdir -p "$PS/battery" "$PS/usb"
  echo 64 > "$PS/battery/capacity"
  echo 300 > "$PS/battery/temp"
  echo Charging > "$PS/battery/status"
  echo 3000000 > "$PS/battery/current_now"
  echo 4200000 > "$PS/battery/voltage_now"
  echo 0 > "$PS/battery/input_suspend"
  echo 3000000 > "$PS/battery/constant_charge_current_max"
  echo 100 > "$PS/battery/charge_control_end_threshold"
  echo auto > "$PS/battery/charge_behaviour"
  echo 1 > "$PS/usb/present"
  echo 1 > "$PS/usb/online"
  echo DCP > "$PS/usb/type"
  echo 9000000 > "$PS/usb/voltage_now"
  echo 9000000 > "$PS/usb/voltage_max"
  echo 3000000 > "$PS/usb/current_max"
  echo 2000000 > "$PS/usb/current_now"
  echo 5000000 > "$PS/battery/charge_full"
  echo 5200000 > "$PS/battery/charge_full_design"
  echo 3000000 > "$PS/battery/charge_counter"
  echo 120 > "$PS/battery/cycle_count"
  echo 0 > "$PS/battery/time_to_full_now"
}

write_nodes() {
  cat > "$D/nodes.conf" <<EOF
SW_PATH=$PS/battery/input_suspend
SW_ON=0
SW_OFF=1
CUR_PATH=$PS/battery/constant_charge_current_max
CUR_UNIT=uA
TH_PATH=$PS/battery/charge_control_end_threshold
TH_DEFAULT=100
EOF
}

make_mtk_sysfs() {
  S=$(new_tmp)
  PS=$S/power_supply
  mkdir -p "$PS/battery" "$PS/mtk_charger"
  echo 64 > "$PS/battery/capacity"
  echo 300 > "$PS/battery/temp"
  echo Charging > "$PS/battery/status"
  echo 3000000 > "$PS/battery/current_now"
  echo 4200000 > "$PS/battery/voltage_now"
  echo 1 > "$PS/battery/charging_enabled"
  echo 3000000 > "$PS/battery/input_current_limit"
  echo 5000000 > "$PS/battery/charge_full"
  echo 5200000 > "$PS/battery/charge_full_design"
  echo 3000000 > "$PS/battery/charge_counter"
  echo 120 > "$PS/battery/cycle_count"
  echo 0 > "$PS/battery/time_to_full_now"
  echo 1 > "$PS/mtk_charger/present"
  echo 1 > "$PS/mtk_charger/online"
  echo 1 > "$PS/mtk_charger/charging_enabled"
  echo 3000000 > "$PS/mtk_charger/input_current_limit"
  echo 3000000 > "$PS/mtk_charger/current_max"
  echo 9000000 > "$PS/mtk_charger/voltage_now"
  echo PD > "$PS/mtk_charger/chr_type"
}

write_nodes_mtk() {
  cat > "$D/nodes.conf" <<EOF
SW_PATH=$PS/mtk_charger/charging_enabled
SW_ON=1
SW_OFF=0
CUR_PATH=$PS/mtk_charger/input_current_limit
CUR_UNIT=uA
TH_PATH=
TH_DEFAULT=100
EOF
}

write_profiles() {
  _tmp=$D/profiles.conf.tmp
  printf '%s\n' "$@" > "$_tmp"
  mv -f "$_tmp" "$D/profiles.conf"
}

write_schedule() {
  _tmp=$D/schedule.conf.tmp
  printf '%s\n' "$@" > "$_tmp"
  mv -f "$_tmp" "$D/schedule.conf"
}

run_daemon() {
  rm -f "$D/state/stopped" "$D/state/status.kv" "$D/state/status.json"
  CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom \
    "$SH" "$CG_ROOT/bin/cgd" >"$D/cgd.out" 2>&1 &
  DPID=$!
}

wait_kv() {
  _i=0
  while [ "$_i" -lt 60 ]; do
    [ -s "$D/state/status.kv" ] && return 0
    sleep 0.25; _i=$((_i+1))
  done
  return 1
}

kv() { ( . "$D/state/status.kv" 2>/dev/null; eval "printf '%s' \"\$$1\"" ); }

wait_value() { # arquivo valor tentativas
  _f=$1; _v=$2; _n=${3:-20}; _i=0
  while [ "$_i" -lt "$_n" ]; do
    [ "$(cat "$_f" 2>/dev/null)" = "$_v" ] && return 0
    sleep 0.25; _i=$((_i+1))
  done
  return 1
}

wait_log() { # padrão [tentativas] — espera o padrão aparecer no log
  _wl_p=$1; _wl_n=${2:-60}; _wl_i=0
  while [ "$_wl_i" -lt "$_wl_n" ]; do
    grep -q -- "$_wl_p" "$D/log/chargeguard.log" 2>/dev/null && return 0
    sleep 0.25; _wl_i=$((_wl_i+1))
  done
  return 1
}

stop_daemon() {
  touch "$D/state/stopped" 2>/dev/null
  [ -f "$D/state/cgwatch.pid" ] && kill "$(cat "$D/state/cgwatch.pid")" 2>/dev/null
  [ -n "${DPID:-}" ] && kill "$DPID" 2>/dev/null
  [ -n "${DPID:-}" ] && wait "$DPID" 2>/dev/null
  DPID=
}

cg_test_cleanup() {
  [ -n "${D:-}" ] && touch "$D/state/stopped" 2>/dev/null
  [ -n "${KPID:-}" ] && kill "$KPID" 2>/dev/null
  [ -n "${DPID:-}" ] && kill "$DPID" 2>/dev/null
  if [ -n "${D:-}" ] && [ -f "$D/state/cgwatch.pid" ]; then
    kill "$(cat "$D/state/cgwatch.pid" 2>/dev/null)" 2>/dev/null
  fi
  [ -n "${S:-}" ] && rm -rf "$S"
  [ -n "${D:-}" ] && rm -rf "$D"
}
trap cg_test_cleanup EXIT

#!/bin/sh
# v1.2: envelope de segurança, settings em lote, histórico/sessão, doctor e export/import.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
write_nodes
write_schedule '00:00|total'

# 1) teto de potência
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

# 2) teto de temperatura
echo 520 > "$PS/battery/temp"
write_profiles 'total|101|0|0|0|0|60'
run_daemon
wait_kv
sleep 5
assert_eq "$(cat "$PS/battery/input_suspend")" 1 "teto de temperatura pausa"
stop_daemon
echo 300 > "$PS/battery/temp"

# 3) settings em lote
_cg() { CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" "$@"; }
B64=$(printf '%s\n' 'HARD_MAX_W=30' 'HISTORY_SEC=3' 'LOG_LEVEL=WARN' | base64 | tr -d '\n')
if _cg save-b64 settings "$B64" > "$D/save-set.out" 2>&1; then ok "settings salvos em lote"; else not_ok "settings salvos em lote" "$(cat "$D/save-set.out")"; fi
assert_file_has "$D/settings.conf" "HARD_MAX_W=30" "HARD_MAX_W gravado"
assert_file_has "$D/settings.conf" "HISTORY_SEC=3" "HISTORY_SEC gravado"
B64=$(printf '%s\n' 'LOG_LEVEL=FOO' | base64 | tr -d '\n')
if _cg save-b64 settings "$B64" >/dev/null 2>&1; then not_ok "settings inválidos rejeitados"; else ok "settings inválidos rejeitados"; fi

# 4) doctor
_out=$(CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgdoctor" 2>&1)
case $_out in *"ChargeGuard doctor"*) ok "doctor executa" ;; *) not_ok "doctor executa" "$_out" ;; esac
case $_out in *"profiles.conf válido"*) ok "doctor valida perfis" ;; *) not_ok "doctor valida perfis" ;; esac

# 5) export/import
export CG_EXPORT_DIR=$D/export
_cg export > "$D/export.out" 2>&1
_arc=$(ls "$D/export"/chargeguard-*.tar.gz 2>/dev/null | head -n 1)
if [ -n "$_arc" ] && [ -f "$_arc" ]; then ok "backup exportado"; else not_ok "backup exportado"; fi
if [ -n "$_arc" ] && tar -tzf "$_arc" 2>/dev/null | grep -q 'profiles.conf'; then ok "backup contém profiles.conf"; else not_ok "backup contém profiles.conf"; fi
echo 'noite|70|50|0|0|0|40' > "$D/profiles.conf"
[ -n "$_arc" ] && _cg import "$_arc" > "$D/import.out" 2>&1
assert_file_has "$D/profiles.conf" "total|101" "import restaurou profiles"
unset CG_EXPORT_DIR

summary

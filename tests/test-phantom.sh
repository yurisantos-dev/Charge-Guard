#!/bin/sh
# Backup/restauração do Phantom Process Killer (setting global).
. "$(dirname "$0")/lib.sh"

make_data
export CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom
. "$CG_ROOT/lib/cg-common.sh"
cg_mkdirs

# settings falso: guarda o valor em $FAKE_VAL e registra chamadas em $FAKE_LOG
mkdir -p "$D/fakebin"
cat > "$D/fakebin/settings" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE_LOG"
case $1 in
  get) cat "$FAKE_VAL" 2>/dev/null || echo null ;;
  put) echo "$4" > "$FAKE_VAL" ;;
  delete) rm -f "$FAKE_VAL" ;;
esac
EOF
chmod 0755 "$D/fakebin/settings"
printf '#!/bin/sh\necho 1\n' > "$D/fakebin/getprop"
chmod 0755 "$D/fakebin/getprop"
export PATH="$D/fakebin:$PATH" FAKE_LOG="$D/settings.log" FAKE_VAL="$D/settings.val"

# 1) valor original "1": captura, aplica false e restaura 1
echo 1 > "$FAKE_VAL"
cg_phantom_apply
assert_file_eq "$CG_STATE/phantom_orig" 1 "original capturado"
assert_file_eq "$FAKE_VAL" false "phantom killer desativado"
cg_phantom_restore_now
assert_file_eq "$FAKE_VAL" 1 "valor original restaurado"
[ -f "$CG_STATE/phantom_orig" ] && not_ok "cópia do original removida" || ok "cópia do original removida"

# 2) original ausente (null): restaura com delete
rm -f "$FAKE_VAL" "$CG_STATE/phantom_orig"
cg_phantom_apply
assert_file_eq "$CG_STATE/phantom_orig" null "original null capturado"
cg_phantom_restore_now
[ -f "$FAKE_VAL" ] && not_ok "null restaurado com delete" || ok "null restaurado com delete"

# 3) restauração adiada: script one-shot em service.d, executa e se apaga
rm -f "$FAKE_VAL" "$CG_STATE/phantom_orig"
echo 1 > "$FAKE_VAL"
cg_phantom_apply
CG_SERVICE_DIR="$D/serviced" cg_phantom_restore_deferred
_sc="$D/serviced/chargeguard-phantom-restore.sh"
[ -f "$_sc" ] && ok "restauração agendada (script one-shot)" || not_ok "restauração agendada (script one-shot)"
[ -x "$_sc" ] && ok "script one-shot executável" || not_ok "script one-shot executável"
sh "$_sc"
assert_file_eq "$FAKE_VAL" 1 "restauração adiada aplicou o original"
[ -f "$_sc" ] && not_ok "script one-shot se apagou" || ok "script one-shot se apagou"

summary

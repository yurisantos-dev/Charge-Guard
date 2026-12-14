#!/bin/sh
# Regressão do restore: usa o cache do mesmo boot e não captura o valor
# atual (que pode ser um limite nosso) como se fosse o padrão do sistema.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
write_nodes
cgctl() { CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom "$SH" "$CG_ROOT/bin/cgctl" "$@"; }

BID=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
printf '%s|%s|3000000\n' "$BID" "$PS/battery/constant_charge_current_max" > "$D/state/cur_default"
echo 1000000 > "$PS/battery/constant_charge_current_max"
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom \
  "$SH" "$CG_ROOT/bin/cgctl" restore --quiet
assert_file_eq "$PS/battery/constant_charge_current_max" 3000000 "restore usa o cache do mesmo boot"

rm -f "$D/state/cur_default"
echo 1234567 > "$PS/battery/constant_charge_current_max"
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom \
  "$SH" "$CG_ROOT/bin/cgctl" restore --quiet
assert_file_eq "$PS/battery/constant_charge_current_max" 1234567 "restore sem cache não captura o valor atual"

# agenda: não deixar salvar a remoção de um perfil que ela usa
write_profiles 'a|80|60|0|0|0|0' 'b|90|80|0|0|0|0'
write_schedule '00:00|a'
B64=$(printf '%s\n' 'b|90|80|0|0|0|0' | base64 | tr -d '\n')
if cgctl save-b64 profiles "$B64" > "$D/save.out" 2>&1; then
  not_ok "salvar perfil usado pela agenda é bloqueado"
else
  ok "salvar perfil usado pela agenda é bloqueado"
fi
assert_file_has "$D/profiles.conf" "a|80" "perfil a preservado"

# restore limpa a pausa manual (hold)
echo 0 > "$D/state/hold"
cgctl restore --quiet
if [ -f "$D/state/hold" ]; then not_ok "restore limpa hold"; else ok "restore limpa hold"; fi

# force/set com valores inválidos
if cgctl force '.*' >/dev/null 2>&1; then not_ok "force rejeita nome inválido"; else ok "force rejeita nome inválido"; fi
if cgctl set TEMP_MULT abc >/dev/null 2>&1; then not_ok "set rejeita valor não numérico"; else ok "set rejeita valor não numérico"; fi
if cgctl set LOG_LEVEL FOO >/dev/null 2>&1; then not_ok "set rejeita LOG_LEVEL inválido"; else ok "set rejeita LOG_LEVEL inválido"; fi

# log export: gera um .txt com o log completo
printf '2026-01-01 00:00:00 [WARN] linha de teste do export\n' > "$D/log/chargeguard.log"
cgctl log export "$D/exporttest" > "$D/logexp.out" 2>&1
_lf=$(ls "$D"/exporttest/chargeguard-log-*.txt 2>/dev/null | head -n 1)
if [ -n "$_lf" ] && grep -q 'linha de teste do export' "$_lf" && grep -q 'ChargeGuard v' "$_lf"; then
  ok "log export gera .txt com o log"
else
  not_ok "log export gera .txt com o log"
fi

# import seguro: backup malicioso é rejeitado sem executar comandos
_PWN2="$D/pwned-import"
mkdir -p "$D/malstage"
{
  printf 'ENABLED=1\n'
  printf 'BADKEY=$(touch %s)\n' "$_PWN2"
} > "$D/malstage/settings.conf"
printf 'SW_PATH=\n' > "$D/malstage/nodes.conf"
printf 'noite|80|60|0|0|0|0\n' > "$D/malstage/profiles.conf"
printf '00:00|noite\n' > "$D/malstage/schedule.conf"
tar -czf "$D/mal.tar.gz" -C "$D/malstage" . 2>/dev/null
if cgctl import "$D/mal.tar.gz" > "$D/imp-mal.out" 2>&1; then
  not_ok "import rejeita settings.conf malicioso"
else
  ok "import rejeita settings.conf malicioso"
fi
if [ -e "$_PWN2" ]; then not_ok "import não executa comandos"; else ok "import não executa comandos"; fi

summary

#!/bin/sh
# Regressão do cache de corrente: rejeita 0, usa só o cache do mesmo boot,
# e --cached-only nunca captura o valor atual.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
export CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom
. "$CG_ROOT/lib/cg-common.sh"
cg_mkdirs

NODE=$PS/battery/constant_charge_current_max
CUR_PATH=$NODE
CUR_DEFAULT=

echo 0 > "$NODE"
if cur_capture_default; then not_ok "captura rejeita 0"; else ok "captura rejeita 0"; fi
assert_eq "$CUR_DEFAULT" "" "0 não vira default"

echo 3000000 > "$NODE"
if cur_capture_default; then ok "captura valor válido"; else not_ok "captura valor válido"; fi
assert_eq "$CUR_DEFAULT" "3000000" "CUR_DEFAULT=3000000"
assert_file_has "$D/state/cur_default" "3000000" "cache gravado"

echo 5000000 > "$NODE"; CUR_DEFAULT=
if cur_load_default; then ok "cache do mesmo boot carregado"; else not_ok "cache do mesmo boot carregado"; fi
assert_eq "$CUR_DEFAULT" "3000000" "cache vence o valor atual"

echo 1000000 > "$NODE"; CUR_DEFAULT=
cur_restore --cached-only
assert_file_eq "$NODE" 3000000 "restore --cached-only repõe o cache"

printf 'outro-boot|1111111\n' > "$D/state/cur_default"
CUR_DEFAULT=
if cur_load_default; then not_ok "cache de outro boot ignorado"; else ok "cache de outro boot ignorado"; fi
assert_eq "$CUR_DEFAULT" "" "outro boot não carrega"

rm -f "$D/state/cur_default"; CUR_DEFAULT=
echo 2222222 > "$NODE"
if cur_restore --cached-only; then not_ok "sem cache, restore não escreve"; else ok "sem cache, restore não escreve"; fi
assert_file_eq "$NODE" 2222222 "valor atual preservado"

summary

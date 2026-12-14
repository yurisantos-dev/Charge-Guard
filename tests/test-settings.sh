#!/bin/sh
# Validação de settings, wd_limit, json_esc e profile_exists literal.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
export CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom
. "$CG_ROOT/lib/cg-common.sh"
cg_mkdirs

cat > "$D/settings.conf" <<'EOF'
ENABLED=2
POWER_TOL_HIGH=80
POWER_TOL_LOW=90
CUR_MIN_MA=1500
CUR_MAX_MA=1000
TEMP_MULT=0
PAUSE_ON_TEMP_FAIL=7
PAUSE_UNPLUG_MAX_S=-1
WD_INTERVAL=30
EOF
cg_load_conf

assert_eq "$ENABLED" 0 "ENABLED fora de 0/1 vira 0"
assert_eq "$POWER_TOL_HIGH" 105 "tolerância alta inválida volta ao padrão"
assert_eq "$POWER_TOL_LOW" 85 "tolerância baixa inválida volta ao padrão"
assert_eq "$TEMP_MULT" 1 "TEMP_MULT 0 vira 1"
assert_eq "$PAUSE_ON_TEMP_FAIL" 1 "PAUSE_ON_TEMP_FAIL inválido vira 1"
assert_eq "$PAUSE_UNPLUG_MAX_S" 1800 "PAUSE_UNPLUG_MAX_S inválido volta ao padrão"
assert_eq "$CUR_MIN_MA" 1000 "CUR_MIN_MA/CUR_MAX_MA invertidos são trocados"
assert_eq "$CUR_MAX_MA" 1500 "CUR_MAX_MA recebe o valor maior"

INTERVAL_IDLE=60; INTERVAL_CHARGING=10
assert_eq "$(wd_limit)" 180 "wd_limit usa o maior intervalo x3"
INTERVAL_CHARGING=200
assert_eq "$(wd_limit)" 600 "wd_limit acompanha INTERVAL_CHARGING"
INTERVAL_IDLE=5; INTERVAL_CHARGING=2
assert_eq "$(wd_limit)" 90 "wd_limit tem piso de 90s"

assert_eq "$(json_esc 'a"b\c')" 'a\"b\\c' "json_esc escapa aspas e barra"

printf 'noite|80|60|0|0|0|0\n' > "$D/profiles.conf"
if profile_exists noite "$D/profiles.conf"; then ok "profile_exists encontra nome"; else not_ok "profile_exists encontra nome"; fi
if profile_exists '.*' "$D/profiles.conf"; then not_ok "profile_exists é literal, não regex"; else ok "profile_exists é literal, não regex"; fi

# carregamento seguro: configs não executam shell
_PWN="$D/pwned-conf"
{
  printf 'ENABLED=1\n'
  printf 'BADKEY=$(touch %s)\n' "$_PWN"
  printf 'SW_PATH=$(touch %s)\n' "$_PWN"
} > "$D/settings.conf"
cg_load_conf
if [ -e "$_PWN" ]; then not_ok "cg_load_conf não executa config"; else ok "cg_load_conf não executa config"; fi
assert_eq "$ENABLED" 1 "config válida ainda carrega"

summary

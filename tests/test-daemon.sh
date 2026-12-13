#!/bin/sh
# Regressão do achado 1: perfil sem limite não reescreve o nó de corrente;
# a transição limite -> sem limite restaura o padrão uma vez; stop restaura.
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
write_nodes
write_profiles 'total|101|0|0|0|0|0'
write_schedule '00:00|total'

run_daemon
if wait_kv; then ok "daemon subiu e gravou status"; else not_ok "daemon subiu e gravou status"; fi
assert_eq "$(kv STATE)" "carregando" "estado inicial carregando"

# 1) perfil sem limite: o nó não pode ser reescrito (nem no boot, nem a cada 6 ciclos)
assert_file_eq "$PS/battery/constant_charge_current_max" 3000000 "nó intacto no início"
echo 5000000 > "$PS/battery/constant_charge_current_max"
sleep 15
assert_file_eq "$PS/battery/constant_charge_current_max" 5000000 "perfil sem limite não reescreve o nó"

stop_daemon

# 2) limite aplicado captura o padrão ANTES e, ao voltar para sem limite, restaura
echo 3000000 > "$PS/battery/constant_charge_current_max"
write_profiles 'total|101|0|0|15|0|0'
run_daemon
if wait_kv; then ok "daemon subiu (perfil com limite)"; else not_ok "daemon subiu (perfil com limite)"; fi
sleep 5
_u=$(cat "$PS/battery/constant_charge_current_max")
assert_ne "$_u" "3000000" "limite de 15 W aplicado"
assert_file_has "$D/state/cur_default" "3000000" "padrão capturado antes do limite"

write_profiles 'total|101|0|0|0|0|0'
sleep 6
assert_file_eq "$PS/battery/constant_charge_current_max" 3000000 "transição para sem limite restaurou"
sleep 8
assert_file_eq "$PS/battery/constant_charge_current_max" 3000000 "sem limite não volta a escrever"

# 3) stop (via cgctl) também restaura
write_profiles 'total|101|0|0|15|0|0'
sleep 5
CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom \
  "$SH" "$CG_ROOT/bin/cgctl" stop >/dev/null 2>&1
sleep 1
assert_file_eq "$PS/battery/constant_charge_current_max" 3000000 "stop restaurou a corrente"
DPID=

summary

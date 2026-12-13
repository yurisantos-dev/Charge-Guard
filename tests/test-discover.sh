#!/bin/sh
# Regressão dos achados 2 e 3: discover preserva o que não testou e nunca
# deixa um valor de teste aplicado (nó ilegível é ignorado).
. "$(dirname "$0")/lib.sh"

make_data
make_sysfs
write_nodes
write_profiles 'noite|80|60|0|0|0|0'
write_schedule '00:00|noite'

KFLAG=$S/kernel.on
start_kernel() {
  : > "$KFLAG"
  (
    while [ -f "$KFLAG" ]; do
      _sus=$(cat "$PS/battery/input_suspend" 2>/dev/null)
      if [ "$_sus" = 1 ]; then
        echo Discharging > "$PS/battery/status"; echo 0 > "$PS/usb/online"
      else
        echo Charging > "$PS/battery/status"; echo 1 > "$PS/usb/online"
      fi
      _lim=$(cat "$PS/battery/constant_charge_current_max" 2>/dev/null)
      case $_lim in ''|*[!0-9]*) _lim=3000000;; esac
      if [ "$_lim" -lt 2000000 ]; then echo 1000000 > "$PS/battery/current_now"
      else echo 3000000 > "$PS/battery/current_now"; fi
      sleep 0.2
    done
  ) &
  KPID=$!
}
stop_kernel() { rm -f "$KFLAG"; [ -n "${KPID:-}" ] && wait "$KPID" 2>/dev/null; KPID=; }

discover() { # arquivo_saida
  CG_MODDIR=$CG_ROOT CG_DATA=$D CG_PS=$PS CG_QCOM=$S/qcom CG_DISCOVER_START=0 \
    "$SH" "$CG_ROOT/bin/cgctl" discover --force > "$1" 2>&1
}

# 1) descoberta normal com kernel simulado
start_kernel
OUT=$D/discover1.out
discover "$OUT"
assert_eq "$?" "0" "discover termina com sucesso"
assert_file_has "$D/nodes.conf" "input_suspend" "pausa descoberta"
assert_file_has "$D/nodes.conf" "constant_charge_current_max" "corrente descoberta"
assert_file_has "$OUT" "Salvo em" "mensagem final"

# 2) corrente baixa: não testa e NÃO apaga o nó que já funcionava
stop_kernel
echo 1000000 > "$PS/battery/current_now"
echo 3000000 > "$PS/battery/constant_charge_current_max"
OUT2=$D/discover2.out
discover "$OUT2"
assert_file_has "$D/nodes.conf" "CUR_PATH=.*constant_charge_current_max" "CUR_PATH preservado com corrente baixa"
assert_file_has "$OUT2" "NÃO testado" "aviso de não testado"

# 3) nó ilegível: não pode ser usado no teste (não haveria como restaurar)
if [ "$(id -u 2>/dev/null)" != 0 ]; then
  echo 5000000 > "$PS/battery/constant_charge_current_max"
  chmod 0200 "$PS/battery/constant_charge_current_max"
  if [ -r "$PS/battery/constant_charge_current_max" ]; then
    echo "skip: chmod não restringe leitura neste sistema"
  else
    echo 3000000 > "$PS/battery/current_now"
    OUT3=$D/discover3.out
    discover "$OUT3"
    chmod 0600 "$PS/battery/constant_charge_current_max"
    assert_file_eq "$PS/battery/constant_charge_current_max" 5000000 "nó ilegível não foi alterado"
    assert_file_has "$OUT3" "não é legível" "nó ilegível foi ignorado"
  fi
fi

summary

#!/system/bin/sh
# ChargeGuard — instalador (KernelSU / APatch / Magisk)
SKIPUNZIP=0
API=${API:-$(getprop ro.build.version.sdk)}

ui_print "======================================"
ui_print "  ChargeGuard v1.0.2"
ui_print "  Carga agendada: perfis, W, watchdog"
ui_print "======================================"

[ "$API" -ge 29 ] 2>/dev/null || abort "! Requer Android 10+ (API 29)"

DEV=$(getprop ro.product.device)
MODEL=$(getprop ro.product.model)
ui_print "- Dispositivo: $MODEL ($DEV)"
ui_print "- Os nós de carga serão descobertos com 'cgctl discover'."

DATA=/data/adb/chargeguard
mkdir -p "$DATA/state" "$DATA/log"
for f in settings nodes profiles schedule ready; do
  if [ -f "$DATA/$f.conf" ]; then
    ui_print "- Mantendo $f.conf existente"
  else
    cp "$MODPATH/defaults/$f.conf" "$DATA/$f.conf"
    ui_print "- Criado $f.conf"
  fi
done

if [ -d /data/adb/modules/acc ] || [ -d /data/adb/vr25 ]; then
  ui_print "! ACC/DJS detectado. Dois controladores brigam pelos mesmos nós."
  ui_print "  Desative o módulo ACC antes de usar o ChargeGuard"
  ui_print "  (enquanto o accd/djsd rodar, o ChargeGuard fica em standby)."
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
for f in bin/cgd bin/cgwatch bin/cgctl bin/cgdoctor service.sh uninstall.sh action.sh; do
  set_perm "$MODPATH/$f" 0 0 0755
done

ui_print "- Instalado. REINICIE o aparelho."
ui_print "- Depois, com o carregador conectado e bateria < 98%, rode:"
ui_print "    su -c 'sh /data/adb/modules/chargeguard/bin/cgctl discover'"
ui_print "  (ou use o botão 'Descobrir nós' no WebUI do módulo)"

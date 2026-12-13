#!/system/bin/sh
# ChargeGuard — inicialização no boot
MODDIR=${0%/*}
CG_MODDIR=$MODDIR; export CG_MODDIR

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 5; done
sleep 15

. "$MODDIR/lib/cg-common.sh"
cg_mkdirs
for f in settings nodes profiles schedule; do
  [ -f "$CG_DATA/$f.conf" ] || cp "$MODDIR/defaults/$f.conf" "$CG_DATA/$f.conf"
done
cg_load_conf
log INFO "boot: iniciando ChargeGuard v$CG_VERSION"

# restaura qualquer pausa/limite herdado de um desligamento sujo
sh "$MODDIR/bin/cgctl" restore --quiet

# Phantom Process Killer (opcional, DISABLE_PHANTOM_KILLER em settings.conf)
if [ "$DISABLE_PHANTOM_KILLER" = 1 ]; then
  settings put global settings_enable_monitor_phantom_procs false 2>/dev/null
fi

# atalho "cg" no PATH do su (melhor esforço)
for d in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk; do
  if [ -d "$d" ] && ln -sf "$MODDIR/bin/cgctl" "$d/cg" 2>/dev/null; then break; fi
done

sh "$MODDIR/bin/cgctl" start

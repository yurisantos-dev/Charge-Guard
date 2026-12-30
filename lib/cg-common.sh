#!/system/bin/sh
# ChargeGuard — biblioteca comum (carregada por cgd, cgwatch e cgctl)

CG_VERSION="1.3.0"
CG_MODDIR=${CG_MODDIR:-/data/adb/modules/chargeguard}
CG_DATA=${CG_DATA:-/data/adb/chargeguard}
CG_STATE=$CG_DATA/state
CG_LOGDIR=$CG_DATA/log
CG_LOG=$CG_LOGDIR/chargeguard.log
PS=${CG_PS:-/sys/class/power_supply}
QCOM=${CG_QCOM:-/sys/class/qcom-battery}
BATT=$PS/battery
PATH=$PATH:/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/system/xbin
export PATH

CG_NUMKEYS="ENABLED INTERVAL_CHARGING INTERVAL_IDLE LOG_MAX_KB LOG_STATS_MIN TEMP_HYST COOLDOWN_MA CUR_MIN_MA CUR_MAX_MA POWER_TOL_HIGH POWER_TOL_LOW RESTORE_ON_EXIT DISABLE_PHANTOM_KILLER OOM_PROTECT RELEASE_ON_UNPLUG CURRENT_NOW_DIV VOLTAGE_NOW_DIV ACC_STANDBY WD_INTERVAL SW_ON SW_OFF TEMP_MULT PAUSE_ON_TEMP_FAIL PAUSE_UNPLUG_MAX_S HARD_MAX_TEMP HARD_MAX_W HARD_MAX_MA HISTORY_SEC HISTORY_MAX_KB USE_NATIVE_THRESHOLD NOTIFY SCHED_WAKE WAKE_LEAD_S"
CG_NODEKEYS="SW_PATH SW_ON SW_OFF CUR_PATH CUR_UNIT TH_PATH TH_DEFAULT"
CG_ALLKEYS="$CG_NUMKEYS LOG_LEVEL SW_PATH CUR_PATH CUR_UNIT TH_PATH TH_DEFAULT"
# chaves editáveis pela aba Configurações (não inclui os nós SW_ON/SW_OFF)
CG_SETKEYS="ENABLED INTERVAL_CHARGING INTERVAL_IDLE LOG_MAX_KB LOG_STATS_MIN TEMP_HYST COOLDOWN_MA CUR_MIN_MA CUR_MAX_MA POWER_TOL_HIGH POWER_TOL_LOW RESTORE_ON_EXIT DISABLE_PHANTOM_KILLER OOM_PROTECT RELEASE_ON_UNPLUG CURRENT_NOW_DIV VOLTAGE_NOW_DIV ACC_STANDBY WD_INTERVAL TEMP_MULT PAUSE_ON_TEMP_FAIL PAUSE_UNPLUG_MAX_S HARD_MAX_TEMP HARD_MAX_W HARD_MAX_MA HISTORY_SEC HISTORY_MAX_KB USE_NATIVE_THRESHOLD LOG_LEVEL NOTIFY SCHED_WAKE WAKE_LEAD_S"

# ---------- utilidades básicas ----------
cg_now() { date +%s; }
cg_uptime() { _up=$(cut -d. -f1 /proc/uptime 2>/dev/null); num "$_up"; }
cg_mkdirs() { mkdir -p "$CG_STATE" "$CG_LOGDIR" 2>/dev/null; }

rd() { # lê a 1ª linha de um arquivo (vazio se não existir)
  _rdv=
  [ -r "$1" ] && read -r _rdv < "$1" 2>/dev/null
  echo "$_rdv"
}
trim() { printf '%s' "$1" | tr -d ' \t\r'; }
num()  { case "$1" in ''|*[!0-9]*) echo 0;; *) _nv=${1##0}; echo "${_nv:-0}";; esac; }
sint() {
  case "$1" in ''|-|*[!0-9-]*|*?-*) echo 0; return;; esac
  case "$1" in
    -*) _sv=${1#-}; _sv=${_sv##0}; [ -n "$_sv" ] || _sv=0; echo "-$_sv" ;;
    *)  _sv=${1##0}; [ -n "$_sv" ] || _sv=0; echo "$_sv" ;;
  esac
}
abs()  { case $1 in -*) echo "${1#-}";; *) echo "$1";; esac; }
atomic_write() { printf '%s\n' "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"; }
json_esc() { # escapa \ e " para JSON/kv (só invoca sed se necessário)
  case "$1" in
    *'"'*|*\\*) printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' ;;
    *) printf '%s' "$1" ;;
  esac
}

# ---------- log ----------
_lvl() { case $1 in DBG) echo 0;; INFO) echo 1;; WARN) echo 2;; ERR) echo 3;; *) echo 1;; esac; }
log() { # log NIVEL mensagem...
  _l=$1; shift
  [ "$(_lvl "$_l")" -ge "$(_lvl "${LOG_LEVEL:-INFO}")" ] || return 0
  printf '%s [%s] %s\n' "$(date '+%F %T')" "$_l" "$*" >> "$CG_LOG" 2>/dev/null
}
log_rotate() {
  [ -f "$CG_LOG" ] || return 0
  _sz=$(( $(wc -c < "$CG_LOG" 2>/dev/null) + 0 ))
  [ "$_sz" -gt $(( ${LOG_MAX_KB:-256} * 1024 )) ] || return 0
  [ -f "$CG_LOG.1" ] && mv -f "$CG_LOG.1" "$CG_LOG.2"
  mv -f "$CG_LOG" "$CG_LOG.1"
  : > "$CG_LOG"
  log INFO "log rotacionado"
}

# ---------- notificações do sistema ----------
# cg_notify TAG TITULO TEXTO — melhor esforço; nunca falha o chamador.
# Usa 'cmd notification post' (Android 10+): primeiro direto (root; aceito no AOSP
# 10–15) e, se falhar, via su com uid shell 2000 (receita clássica p/ ROMs restritivas).
cg_notify() { # tag titulo texto
  [ "${NOTIFY:-1}" = 1 ] || return 0
  command -v cmd >/dev/null 2>&1 || return 0
  # apóstrofos são removidos para montar o comando do su com segurança
  _nn_tag=$(printf '%s' "$1" | tr -d "'")
  _nn_title=$(printf '%s' "$2" | tr -d "'")
  _nn_text=$(printf '%s' "$3" | tr -d "'")
  cmd notification post -S bigtext -t "$_nn_title" "$_nn_tag" "$_nn_text" >/dev/null 2>&1 && return 0
  if command -v su >/dev/null 2>&1; then
    su -lp 2000 -c "cmd notification post -S bigtext -t '$_nn_title' '$_nn_tag' '$_nn_text'" >/dev/null 2>&1 && return 0
  fi
  log DBG "notificação do sistema falhou ($_nn_tag)"
  return 0
}

# ---------- configuração ----------
cg_defaults() {
  ENABLED=1
  INTERVAL_CHARGING=10   # s entre ciclos com carregador
  INTERVAL_IDLE=60       # s entre ciclos sem carregador
  LOG_LEVEL=INFO         # DBG | INFO | WARN | ERR
  LOG_MAX_KB=256
  LOG_STATS_MIN=15       # resumo periódico no log (0 = desliga)
  TEMP_HYST=3            # °C abaixo de max_temp para retomar
  COOLDOWN_MA=2000       # corrente aplicada durante o cooldown
  CUR_MIN_MA=500
  CUR_MAX_MA=12000
  POWER_TOL_HIGH=105     # % acima da meta -> reduz corrente
  POWER_TOL_LOW=85       # % abaixo da meta -> aumenta corrente
  RESTORE_ON_EXIT=1
  DISABLE_PHANTOM_KILLER=1
  OOM_PROTECT=1
  RELEASE_ON_UNPLUG=1
  CURRENT_NOW_DIV=1000   # current_now (µA) -> mA
  VOLTAGE_NOW_DIV=1000   # voltage_now (µV) -> mV
  ACC_STANDBY=1          # fica em standby se o accd/djsd estiver rodando
  NOTIFY=1               # notificações do sistema (temperatura, falha de sensor, watchdog, alvo)
  SCHED_WAKE=1           # acorda o aparelho para aplicar a agenda no horário (RTC/wakelock; 0 = desliga)
  WAKE_LEAD_S=120        # antecedência do despertar/segurar (s); sem wakealarm RTC, aumente (ex.: 1800)
  WD_INTERVAL=30
  TEMP_MULT=1            # 1 = temp em 0,1 °C; 10 = temp em °C
  PAUSE_ON_TEMP_FAIL=1   # pausa após 3 ciclos com temperatura ilegível
  PAUSE_UNPLUG_MAX_S=1800 # libera pausa "presa" sem 'present' após N s (0 = desliga)
  HARD_MAX_TEMP=52       # teto absoluto de temperatura (perfil não passa daqui)
  HARD_MAX_W=60          # teto absoluto de potência
  HARD_MAX_MA=15000      # teto absoluto de corrente
  HISTORY_SEC=60         # amostra do histórico em segundos (0 = desliga)
  HISTORY_MAX_KB=512     # tamanho do histórico antes de rotacionar
  USE_NATIVE_THRESHOLD=0 # 1 = usa charge_control_end_threshold (experimental)
  SW_PATH=; SW_ON=0; SW_OFF=1
  CUR_PATH=; CUR_UNIT=uA
  TH_PATH=; TH_DEFAULT=100
}
# ---------- carregamento seguro de configurações (sem executar shell) ----------
_CG_CR=$(printf '\r' 2>/dev/null)
_CG_TAB=$(printf '\t' 2>/dev/null)
conf_trim() { # define _CTV com $1 sem espaços/tabs/CR nas bordas (sem subshell)
  _CTV=$1
  while :; do
    case $_CTV in
      ' '*) _CTV=${_CTV#?} ;;
      "$_CG_TAB"*) _CTV=${_CTV#?} ;;
      "$_CG_CR"*) _CTV=${_CTV#?} ;;
      *) break ;;
    esac
  done
  while :; do
    case $_CTV in
      *' ') _CTV=${_CTV%?} ;;
      *"$_CG_TAB") _CTV=${_CTV%?} ;;
      *"$_CG_CR") _CTV=${_CTV%?} ;;
      *) break ;;
    esac
  done
}
conf_value_ok() { # chave valor -> 0 se o valor é válido para a chave
  case $1 in
    LOG_LEVEL)  case $2 in DBG|INFO|WARN|ERR) return 0;; esac; return 1 ;;
    CUR_UNIT)   case $2 in mA|uA) return 0;; esac; return 1 ;;
    SW_PATH|CUR_PATH|TH_PATH)
                case $2 in *[!A-Za-z0-9._/-]*) return 1;; esac; return 0 ;;
    TH_DEFAULT) case $2 in ''|*[!0-9]*) return 1;; esac
                [ "$2" -ge 0 ] && [ "$2" -le 100 ] && return 0; return 1 ;;
    READY_ENABLED) case $2 in 0|1) return 0;; esac; return 1 ;;
    READY_BY|READY_FROM)
                printf '%s' "$2" | grep -Eq '^([01][0-9]|2[0-3]):[0-5][0-9]$' && return 0; return 1 ;;
    READY_TARGET|READY_MARGIN_MIN|READY_RATE_MA|READY_BATTERY_MAH)
                case $2 in ''|*[!0-9]*) return 1;; esac; return 0 ;;
    READY_PROFILE) case $2 in *[!A-Za-z0-9_-]*) return 1;; esac; return 0 ;;
    READY_DAYS) val_days "$2" ;;
    *)          case $2 in ''|*[!0-9]*) return 1;; esac; return 0 ;;
  esac
}
conf_load_safe() { # arquivo "chaves permitidas" — NUNCA executa o arquivo
  [ -f "$1" ] || return 0
  _cs_keys=" $2 "
  while IFS= read -r _cs_line || [ -n "$_cs_line" ]; do
    case $_cs_line in ''|'#'*) continue;; esac
    _cs_line=${_cs_line%%#*}
    case $_cs_line in *=*) ;; *) continue;; esac
    conf_trim "${_cs_line%%=*}"; _cs_key=$_CTV
    conf_trim "${_cs_line#*=}";  _cs_val=$_CTV
    [ -n "$_cs_key" ] || continue
    case "$_cs_keys" in *" $_cs_key "*) ;; *) continue;; esac
    conf_value_ok "$_cs_key" "$_cs_val" || continue
    eval "$_cs_key=\$_cs_val"   # chave da lista branca + valor já validado
  done < "$1"
  return 0
}
val_conf_file() { # arquivo "chaves permitidas" -> imprime erros; 0 se OK
  _vf_keys=" $2 "; _vf_err=0; _vf_n=0
  [ -f "$1" ] || { echo "arquivo ausente: $1"; return 1; }
  while IFS= read -r _vf_line || [ -n "$_vf_line" ]; do
    _vf_n=$((_vf_n+1))
    case $_vf_line in ''|'#'*) continue;; esac
    _vf_line=${_vf_line%%#*}
    case $_vf_line in
      *=*) ;;
      *) echo "linha $_vf_n: esperado CHAVE=valor"; _vf_err=$((_vf_err+1)); continue ;;
    esac
    conf_trim "${_vf_line%%=*}"; _vf_key=$_CTV
    conf_trim "${_vf_line#*=}";  _vf_val=$_CTV
    [ -n "$_vf_key" ] || { echo "linha $_vf_n: chave vazia"; _vf_err=$((_vf_err+1)); continue; }
    case "$_vf_keys" in *" $_vf_key "*) ;; *) echo "linha $_vf_n: chave desconhecida '$_vf_key'"; _vf_err=$((_vf_err+1)); continue;; esac
    conf_value_ok "$_vf_key" "$_vf_val" || { echo "linha $_vf_n: valor inválido para $_vf_key"; _vf_err=$((_vf_err+1)); }
  done < "$1"
  [ $_vf_err -eq 0 ]
}
cg_load_conf() {
  cg_defaults
  for _k in $CG_NUMKEYS; do eval "_def_$_k=\$$_k"; done
  conf_load_safe "$CG_DATA/settings.conf" "$CG_ALLKEYS"
  conf_load_safe "$CG_DATA/nodes.conf" "$CG_ALLKEYS"
  for _k in $CG_NUMKEYS; do
    eval "_v=\$$_k"
    case "$_v" in
      ''|*[!0-9]*) eval "$_k=\$_def_$_k" ;;
      *) _v2=$(num "$_v"); eval "$_k=\$_v2" ;;
    esac
  done
  [ "$INTERVAL_CHARGING" -ge 2 ] || INTERVAL_CHARGING=2
  [ "$INTERVAL_IDLE" -ge 5 ] || INTERVAL_IDLE=5
  [ "$CURRENT_NOW_DIV" -ge 1 ] || CURRENT_NOW_DIV=1000
  [ "$VOLTAGE_NOW_DIV" -ge 1 ] || VOLTAGE_NOW_DIV=1000
  [ "$WD_INTERVAL" -ge 5 ] || WD_INTERVAL=5
  [ "$TEMP_MULT" -ge 1 ] || TEMP_MULT=1
  [ "$PAUSE_UNPLUG_MAX_S" -ge 0 ] || PAUSE_UNPLUG_MAX_S=1800
  case $PAUSE_ON_TEMP_FAIL in 0|1) ;; *) PAUSE_ON_TEMP_FAIL=1;; esac
  case $SCHED_WAKE in 0|1) ;; *) SCHED_WAKE=1;; esac
  [ "$WAKE_LEAD_S" -ge 5 ] || WAKE_LEAD_S=5
  [ "$WAKE_LEAD_S" -le 3600 ] || WAKE_LEAD_S=3600
  [ "$CUR_MIN_MA" -ge 100 ] || CUR_MIN_MA=100
  if [ "$CUR_MIN_MA" -gt "$CUR_MAX_MA" ]; then
    _ctmp=$CUR_MIN_MA; CUR_MIN_MA=$CUR_MAX_MA; CUR_MAX_MA=$_ctmp
  fi
  [ "$HARD_MAX_TEMP" -ge 30 ] && [ "$HARD_MAX_TEMP" -le 80 ] || HARD_MAX_TEMP=52
  [ "$HARD_MAX_W" -ge 5 ] && [ "$HARD_MAX_W" -le 150 ] || HARD_MAX_W=60
  [ "$HARD_MAX_MA" -ge 500 ] && [ "$HARD_MAX_MA" -le 20000 ] || HARD_MAX_MA=15000
  [ "$CUR_MAX_MA" -gt "$HARD_MAX_MA" ] && CUR_MAX_MA=$HARD_MAX_MA
  [ "$CUR_MIN_MA" -gt "$CUR_MAX_MA" ] && CUR_MIN_MA=$CUR_MAX_MA
  [ "$HISTORY_SEC" -ge 0 ] && [ "$HISTORY_SEC" -le 3600 ] || HISTORY_SEC=60
  [ "$HISTORY_MAX_KB" -ge 64 ] && [ "$HISTORY_MAX_KB" -le 4096 ] || HISTORY_MAX_KB=512
  if [ "$POWER_TOL_LOW" -lt 1 ] || [ "$POWER_TOL_HIGH" -le "$POWER_TOL_LOW" ]; then
    POWER_TOL_LOW=85; POWER_TOL_HIGH=105
  fi
  for _b in ENABLED RESTORE_ON_EXIT DISABLE_PHANTOM_KILLER OOM_PROTECT RELEASE_ON_UNPLUG ACC_STANDBY USE_NATIVE_THRESHOLD NOTIFY; do
    eval "_bv=\$$_b"
    [ "$_bv" = 1 ] || eval "$_b=0"
  done
  case "$TH_DEFAULT" in
    ''|*[!0-9]*) TH_DEFAULT=100 ;;
    *) TH_DEFAULT=$(num "$TH_DEFAULT"); [ "$TH_DEFAULT" -ge 0 ] && [ "$TH_DEFAULT" -le 100 ] || TH_DEFAULT=100 ;;
  esac
  case $CUR_UNIT in mA|uA) ;; *) CUR_UNIT=uA;; esac
  case $LOG_LEVEL in DBG|INFO|WARN|ERR) ;; *) LOG_LEVEL=INFO;; esac
}
wd_limit() { # segundos máximos sem heartbeat (considera os dois intervalos)
  _wl=$(( INTERVAL_IDLE * 3 ))
  [ $(( INTERVAL_CHARGING * 3 )) -gt "$_wl" ] && _wl=$(( INTERVAL_CHARGING * 3 ))
  [ "$_wl" -lt 90 ] && _wl=90
  echo "$_wl"
}

# ---------- candidatos de nós (descoberta) ----------
sw_candidates() { # caminho|valor_ligado|valor_desligado
  cat <<LIST
$BATT/input_suspend|0|1
$BATT/battery_charging_enabled|1|0
$BATT/charging_enabled|1|0
$BATT/charge_enabled|1|0
$PS/mtk_charger/charging_enabled|1|0
$PS/mtk_charger/enable_charging|1|0
$PS/charger/charging_enabled|1|0
$PS/charger/enable_charging|1|0
$PS/main/input_suspend|0|1
$PS/usb/input_suspend|0|1
$QCOM/input_suspend|0|1
$QCOM/battery_charging_enabled|1|0
LIST
}
cur_candidates() {
  cat <<LIST
$BATT/constant_charge_current_max
$BATT/constant_charge_current
$BATT/input_current_limit
$BATT/charging_current
$BATT/charge_current
$PS/mtk_charger/input_current_limit
$PS/mtk_charger/ac_charger_current
$PS/mtk_charger/usb_charger_current
$PS/mtk_charger/charging_current
$PS/charger/current_max
$PS/charger/input_current_limit
$PS/main/constant_charge_current_max
$PS/main/input_current_limit
$PS/usb/input_current_limit
$PS/usb/current_max
$PS/main/current_max
$QCOM/restrict_cur
LIST
}

# ---------- operações nos nós ----------
sw_write() { # on | off
  [ -n "$SW_PATH" ] && [ -w "$SW_PATH" ] || return 1
  if [ "$1" = on ]; then _swv=$SW_ON; else _swv=$SW_OFF; fi
  { echo "$_swv" > "$SW_PATH"; } 2>/dev/null
}
cur_load_default() { # lê o padrão SOMENTE do cache do mesmo boot e do mesmo nó
  [ -n "$CUR_PATH" ] || return 1
  [ -f "$CG_STATE/cur_default" ] || return 1
  _bid=$(rd /proc/sys/kernel/random/boot_id)
  IFS='|' read -r _sb _sp _sv < "$CG_STATE/cur_default"
  [ "$_sb" = "$_bid" ] || return 1
  [ "$_sp" = "$CUR_PATH" ] || return 1
  case "$_sv" in ''|0|*[!0-9]*) return 1;; esac
  CUR_DEFAULT=$_sv
  return 0
}
cur_capture_default() {
  [ -n "$CUR_PATH" ] && [ -r "$CUR_PATH" ] || return 1
  _bid=$(rd /proc/sys/kernel/random/boot_id)
  cur_load_default && return 0
  _cv=$(rd "$CUR_PATH")
  # 0/vazio não é um default válido: gravar isso no nó pode inibir a carga
  case "$_cv" in ''|0|*[!0-9]*) return 1;; esac
  CUR_DEFAULT=$_cv
  atomic_write "$CG_STATE/cur_default" "$_bid|$CUR_PATH|$CUR_DEFAULT"
  return 0
}
cur_write_ma() {
  [ -n "$CUR_PATH" ] && [ -w "$CUR_PATH" ] || return 1
  case $CUR_UNIT in mA) _cv=$1;; *) _cv=$(( $1 * 1000 ));; esac
  { echo "$_cv" > "$CUR_PATH"; } 2>/dev/null
}
cur_restore() { # [--cached-only]
  [ -n "$CUR_PATH" ] && [ -w "$CUR_PATH" ] || return 1
  if [ -z "$CUR_DEFAULT" ]; then
    [ "$1" = --cached-only ] && return 1
    cur_capture_default || return 1
  fi
  { echo "$CUR_DEFAULT" > "$CUR_PATH"; } 2>/dev/null
}
th_write() { # valor 0..100 no limite nativo (experimental)
  [ -n "$TH_PATH" ] && [ -w "$TH_PATH" ] || return 1
  [ "$1" -ge 0 ] && [ "$1" -le 100 ] || return 1
  { echo "$1" > "$TH_PATH"; } 2>/dev/null
}
th_restore() { # volta o limite nativo ao valor de TH_DEFAULT
  _tv=$(num "$TH_DEFAULT"); [ "$_tv" -ge 0 ] && [ "$_tv" -le 100 ] || _tv=100
  th_write "$_tv"
}

# ---------- carregador / ACC / processos ----------
cg_plugged() { # retorna 0 se há carregador; define HAS_PRESENT
  HAS_PRESENT=0; _pl=1
  for _p in usb main ac wireless dc pc_port mtk_charger charger; do
    _d=$PS/$_p
    [ -d "$_d" ] || continue
    if [ -r "$_d/present" ]; then
      case $_p in usb|main|mtk_charger|charger) HAS_PRESENT=1;; esac
      [ "$(rd "$_d/present")" = 1 ] && _pl=0
    elif [ -r "$_d/online" ]; then
      case $_p in usb|main|mtk_charger|charger) HAS_PRESENT=1;; esac
      [ "$(rd "$_d/online")" = 1 ] && _pl=0
    fi
  done
  if [ $_pl -ne 0 ]; then
    case "$(rd "$BATT/status")" in Charging|Full) _pl=0;; esac
  fi
  return $_pl
}
cg_acc_running() { pidof accd >/dev/null 2>&1 || pidof djsd >/dev/null 2>&1; }
cg_platform() { # qualcomm | mediatek | generic  (CG_PLATFORM sobrepõe)
  if [ -n "$CG_PLATFORM" ]; then echo "$CG_PLATFORM"; return 0; fi
  _bp=$(getprop ro.board.platform 2>/dev/null)
  _hw=$(getprop ro.hardware 2>/dev/null)
  _sm=$(getprop ro.soc.manufacturer 2>/dev/null)
  case "$_bp $_hw $_sm" in
    *mtk*|*mediatek*|*helio*|*mt6*|*mt8*) echo mediatek ;;
    *qcom*|*msm*|*sdm*|*sm[0-9]*|*snapdragon*) echo qualcomm ;;
    *) echo generic ;;
  esac
}

# ---------- Phantom Process Killer: backup/restauração ----------
PHANTOM_KEY=settings_enable_monitor_phantom_procs
cg_phantom_sanitize() { # define _PV com valor seguro (ou null)
  _PV=$1
  case $_PV in ''|*[!A-Za-z0-9_-]*) _PV=null ;; esac
}
cg_phantom_capture() { # salva o valor original uma única vez
  [ -f "$CG_STATE/phantom_orig" ] && return 0
  _pv=$(settings get global "$PHANTOM_KEY" 2>/dev/null | tr -d '\r\n')
  [ -n "$_pv" ] || return 1
  cg_phantom_sanitize "$_pv"
  printf '%s\n' "$_PV" > "$CG_STATE/phantom_orig" || return 1
  return 0
}
cg_phantom_apply() { # desativa guardando o valor original
  cg_phantom_capture || return 1
  settings put global "$PHANTOM_KEY" false 2>/dev/null
  return 0
}
cg_phantom_restore_now() { # restaura o original agora (usa settings)
  [ -f "$CG_STATE/phantom_orig" ] || return 0
  _pv=$(cat "$CG_STATE/phantom_orig" 2>/dev/null | tr -d '\r\n')
  cg_phantom_sanitize "$_pv"
  if [ "$_PV" = null ]; then
    settings delete global "$PHANTOM_KEY" 2>/dev/null || return 1
  else
    settings put global "$PHANTOM_KEY" "$_PV" 2>/dev/null || return 1
  fi
  rm -f "$CG_STATE/phantom_orig"
  return 0
}
cg_phantom_restore_deferred() { # agenda a restauração para o service stage do boot
  [ -f "$CG_STATE/phantom_orig" ] || return 0
  _pv=$(cat "$CG_STATE/phantom_orig" 2>/dev/null | tr -d '\r\n')
  cg_phantom_sanitize "$_pv"
  _dir=${CG_SERVICE_DIR:-/data/adb/service.d}
  mkdir -p "$_dir" 2>/dev/null || return 1
  _sc=$_dir/chargeguard-phantom-restore.sh
  {
    echo '#!/system/bin/sh'
    echo '# one-shot do ChargeGuard: restaura o Phantom Process Killer e se apaga'
    echo '_i=0'
    echo 'while [ "$(getprop sys.boot_completed 2>/dev/null)" != 1 ] && [ $_i -lt 60 ]; do sleep 2; _i=$((_i+1)); done'
    echo '_i=0'
    if [ "$_PV" = null ]; then
      echo "until settings delete global $PHANTOM_KEY 2>/dev/null; do _i=\$((_i+1)); [ \$_i -ge 5 ] && break; sleep 3; done"
    else
      echo "until settings put global $PHANTOM_KEY '$_PV' 2>/dev/null; do _i=\$((_i+1)); [ \$_i -ge 5 ] && break; sleep 3; done"
    fi
    echo 'rm -f "$0"'
  } > "$_sc" 2>/dev/null || return 1
  chmod 0755 "$_sc" 2>/dev/null
  rm -f "$CG_STATE/phantom_orig"
  return 0
}
cg_phantom_restore() { # restaura agora se o sistema está pronto; senão agenda
  [ -f "$CG_STATE/phantom_orig" ] || return 0
  if [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ] && cg_phantom_restore_now; then
    return 0
  fi
  cg_phantom_restore_deferred
}

cg_pid_alive() { # arquivo_pid trecho_do_cmdline  (define _pp)
  [ -f "$1" ] || return 1
  _pp=; read -r _pp < "$1" 2>/dev/null
  [ -n "$_pp" ] || return 1
  kill -0 "$_pp" 2>/dev/null || return 1
  case "$(tr '\0' ' ' < /proc/$_pp/cmdline 2>/dev/null)" in *"$2"*) return 0;; esac
  return 1
}
cg_oom() {
  [ "${OOM_PROTECT:-1}" = 1 ] || return 0
  for _o in "$@"; do
    [ -w /proc/$_o/oom_score_adj ] && { echo -1000 > /proc/$_o/oom_score_adj; } 2>/dev/null
  done
  return 0
}
cg_spawn() {
  if command -v setsid >/dev/null 2>&1; then setsid "$@" </dev/null >/dev/null 2>&1 &
  else nohup "$@" </dev/null >/dev/null 2>&1 &
  fi
}
cg_kick() { # acorda o daemon (SIGUSR1)
  cg_pid_alive "$CG_STATE/cgd.pid" cgd && kill -USR1 "$_pp" 2>/dev/null
  return 0
}

# ---------- agenda e perfis ----------
hhmm_to_min() {
  _h=${1%%:*}; _m=${1##*:}
  _h=${_h#0}; _m=${_m#0}
  echo $(( ${_h:-0} * 60 + ${_m:-0} ))
}
sched_day_match() { # dia (0=dom) especificação (vazio/*, 0-6, listas e faixas)
  _sd=$1; _spec=$2
  case "$_spec" in ''|'*') return 0 ;; esac
  _sifs=$IFS; IFS=,
  for _part in $_spec; do
    case "$_part" in
      *-*)
        _da=${_part%-*}; _db=${_part#*-}
        case "$_da$_db" in
          ''|*[!0-9]*) ;;
          *)
            if [ "$_da" -ge 0 ] && [ "$_db" -le 6 ] && [ "$_da" -le "$_db" ] \
               && [ "$_sd" -ge "$_da" ] && [ "$_sd" -le "$_db" ]; then
              IFS=$_sifs; return 0
            fi ;;
        esac ;;
      [0-6]) [ "$_sd" = "$_part" ] && { IFS=$_sifs; return 0; } ;;
    esac
  done
  IFS=$_sifs
  return 1
}
sched_day_name() {
  case $1 in
    0) echo dom ;; 1) echo seg ;; 2) echo ter ;; 3) echo qua ;;
    4) echo qui ;; 5) echo sex ;; 6) echo sab ;; *) echo '?' ;;
  esac
}
sched_resolve() { # $1 = minuto atual -> SCHED_PROFILE, SCHED_CUR_TIME, SCHED_NEXT_TIME/PROFILE
  _nm=$1; SCHED_PROFILE=; SCHED_CUR_TIME=; SCHED_CUR_DAY=; SCHED_NEXT_TIME=; SCHED_NEXT_PROFILE=; SCHED_NEXT_DAY=; SCHED_NEXT_MIN=
  [ -f "$CG_DATA/schedule.conf" ] || return 1
  _today=$(date +%w)
  _best=-99999; _bestp=; _bestt=; _bestd=0
  _nxt=9999999; _nxtp=; _nxtt=; _nxtd=0
  _cnt=0
  while IFS='|' read -r _t _p _d _rest; do
    _t=$(trim "$_t"); _p=$(trim "$_p"); _d=$(trim "$_d")
    case "$_t" in ''|'#'*) continue;; esac
    _cnt=$((_cnt+1))
    _m=$(hhmm_to_min "$_t")
    for _off in 0 1 2 3 4 5 6 7; do
      _day=$(( (_today - _off + 70) % 7 ))
      sched_day_match "$_day" "$_d" || continue
      _abs=$(( _m - _off * 1440 ))
      if [ "$_abs" -le "$_nm" ] && [ "$_abs" -gt "$_best" ]; then
        _best=$_abs; _bestp=$_p; _bestt=$_t; _bestd=$_off
      fi
      _abs2=$(( _m + _off * 1440 ))
      if [ "$_abs2" -gt "$_nm" ] && [ "$_abs2" -lt "$_nxt" ]; then
        _nxt=$_abs2; _nxtp=$_p; _nxtt=$_t; _nxtd=$_off
      fi
    done
  done < "$CG_DATA/schedule.conf"
  [ "$_cnt" -gt 0 ] || return 1
  [ "$_best" -gt -99999 ] && { SCHED_PROFILE=$_bestp; SCHED_CUR_TIME=$_bestt; SCHED_CUR_DAY=$_bestd; }
  if [ "$_nxt" -lt 9999999 ]; then
    SCHED_NEXT_DAY=$_nxtd
    SCHED_NEXT_MIN=$_nxt
    case $_nxtd in
      0) SCHED_NEXT_TIME=$_nxtt ;;
      1) SCHED_NEXT_TIME="amanhã $_nxtt" ;;
      *) SCHED_NEXT_TIME="$(sched_day_name $(( (_today + _nxtd) % 7 ))) $_nxtt" ;;
    esac
    SCHED_NEXT_PROFILE=$_nxtp
  fi
  return 0
}
profile_load() { # $1 = nome -> P_*  (retorna 1 se não existir)
  P_NAME=$1; P_PAUSE=101; P_RESUME=0; P_MA=0; P_WATTS=0; P_COOL=0; P_MAXT=0; P_COOL_MA=0
  [ -f "$CG_DATA/profiles.conf" ] || return 1
  while IFS='|' read -r _n _a _b _c _d _e _f _g _rest; do
    _n=$(trim "$_n")
    case "$_n" in ''|'#'*) continue;; esac
    [ "$_n" = "$1" ] || continue
    P_PAUSE=$(num "$(trim "$_a")"); P_RESUME=$(num "$(trim "$_b")")
    P_MA=$(num "$(trim "$_c")");    P_WATTS=$(num "$(trim "$_d")")
    P_COOL=$(num "$(trim "$_e")");  P_MAXT=$(num "$(trim "$_f")")
    P_COOL_MA=$(num "$(trim "$_g")")
    if [ "$P_PAUSE" -le 100 ] && [ "$P_RESUME" -ge "$P_PAUSE" ]; then P_RESUME=$(( P_PAUSE - 1 )); fi
    return 0
  done < "$CG_DATA/profiles.conf"
  return 1
}
profile_exists() { # nome arquivo (comparação literal, não regex)
  [ -f "$2" ] || return 1
  while IFS='|' read -r _pn _pr; do
    _pn=$(trim "$_pn")
    case "$_pn" in ''|'#'*) continue;; esac
    [ "$_pn" = "$1" ] && return 0
  done < "$2"
  return 1
}

# ---------- validação ----------
val_profiles() { # arquivo -> imprime erros; retorna 0 se OK
  _err=0; _ln=0; _seen=" "; _cnt=0
  while IFS='|' read -r _n _a _b _c _d _e _f _g _x; do
    _ln=$((_ln+1))
    _n=$(trim "$_n")
    case "$_n" in ''|'#'*) continue;; esac
    _cnt=$((_cnt+1))
    if ! printf '%s' "$_n" | grep -Eq '^[A-Za-z0-9_-]+$'; then
      echo "linha $_ln: nome inválido '$_n' (use letras, números, _ e -)"; _err=$((_err+1)); continue
    fi
    case "$_seen" in *" $_n "*) echo "linha $_ln: perfil duplicado '$_n'"; _err=$((_err+1));; esac
    _seen="$_seen$_n "
    _g=$(trim "$_g")
    [ -z "$(trim "$_x")" ] || { echo "linha $_ln: campos extras ignorados"; }
    _bad=0
    for _v in "$(trim "$_a")" "$(trim "$_b")" "$(trim "$_c")" "$(trim "$_d")" "$(trim "$_e")" "$(trim "$_f")"; do
      case "$_v" in ''|*[!0-9]*) _bad=1;; esac
    done
    [ -z "$_g" ] || case "$_g" in *[!0-9]*) _bad=1;; esac
    if [ $_bad -eq 1 ]; then
      echo "linha $_ln ($_n): esperados nome|pausa|retoma|mA|W|cooldown|max_temp (+ cooldown_ma opcional), todos numéricos"
      _err=$((_err+1)); continue
    fi
    _a=$(trim "$_a"); _b=$(trim "$_b"); _c=$(trim "$_c"); _d=$(trim "$_d"); _e=$(trim "$_e"); _f=$(trim "$_f")
    [ "$_a" -ge 1 ] && [ "$_a" -le 101 ] || { echo "linha $_ln ($_n): pausa deve estar entre 1 e 101 (101 = sem teto)"; _err=$((_err+1)); }
    [ "$_b" -le 100 ] || { echo "linha $_ln ($_n): retoma deve ser <= 100"; _err=$((_err+1)); }
    if [ "$_a" -le 100 ] && [ "$_b" -ge "$_a" ]; then echo "linha $_ln ($_n): retoma ($_b) deve ser menor que pausa ($_a)"; _err=$((_err+1)); fi
    [ "$_c" -le 30000 ] || { echo "linha $_ln ($_n): corrente > 30000 mA"; _err=$((_err+1)); }
    [ "$_d" -le 300 ] || { echo "linha $_ln ($_n): potência > 300 W"; _err=$((_err+1)); }
    [ "$_e" -le 80 ] && [ "$_f" -le 80 ] || { echo "linha $_ln ($_n): temperaturas devem ser <= 80 °C"; _err=$((_err+1)); }
    if [ -n "$_g" ] && [ "$_g" -gt 20000 ]; then echo "linha $_ln ($_n): cooldown_ma deve ser <= 20000"; _err=$((_err+1)); fi
    if [ "$_e" -gt 0 ] && [ "$_f" -gt 0 ] && [ "$_e" -ge "$_f" ]; then echo "linha $_ln ($_n): cooldown ($_e) deveria ser menor que max_temp ($_f)"; _err=$((_err+1)); fi
  done < "$1"
  [ $_cnt -gt 0 ] || { echo "nenhum perfil definido"; _err=$((_err+1)); }
  [ $_err -eq 0 ]
}
val_days() { # especificação de dias (vazio/* = todos; 0-6, listas/faixas)
  _spec=$1
  case "$_spec" in ''|'*') return 0 ;; esac
  _sifs=$IFS; IFS=,
  for _part in $_spec; do
    case "$_part" in
      *-*)
        _da=${_part%-*}; _db=${_part#*-}
        case "$_da$_db" in ''|*[!0-9]*) IFS=$_sifs; return 1 ;; esac
        [ "$_da" -le 6 ] && [ "$_db" -le 6 ] && [ "$_da" -le "$_db" ] || { IFS=$_sifs; return 1; } ;;
      [0-6]) ;;
      *) IFS=$_sifs; return 1 ;;
    esac
  done
  IFS=$_sifs
  return 0
}
val_schedule() { # arquivo_agenda arquivo_perfis
  _err=0; _ln=0; _cnt=0; _seen=" "
  while IFS='|' read -r _t _p _d _x; do
    _ln=$((_ln+1))
    _t=$(trim "$_t"); _p=$(trim "$_p"); _d=$(trim "$_d")
    case "$_t" in ''|'#'*) continue;; esac
    _cnt=$((_cnt+1))
    if ! printf '%s' "$_t" | grep -Eq '^([01][0-9]|2[0-3]):[0-5][0-9]$'; then
      echo "linha $_ln: horário inválido '$_t' (use HH:MM, 00:00–23:59)"; _err=$((_err+1)); continue
    fi
    if ! val_days "$_d"; then
      echo "linha $_ln: dias inválidos '$_d' (0-6, 0=dom; ex.: 1-5 ou 6,0; vazio = todos)"; _err=$((_err+1))
    fi
    [ -z "$(trim "$_x")" ] || echo "linha $_ln: campos extras ignorados"
    _key="$_t|${_d:-*}"
    case "$_seen" in *" $_key "*) echo "linha $_ln: horário/período duplicado ($_t ${_d:-todos})"; _err=$((_err+1));; esac
    _seen="$_seen$_key "
    if [ -z "$_p" ] || ! profile_exists "$_p" "$2"; then
      echo "linha $_ln: perfil '$_p' não existe em profiles.conf"; _err=$((_err+1))
    fi
  done < "$1"
  [ $_cnt -gt 0 ] || { echo "agenda vazia — sem agenda o daemon não aplica nenhum perfil"; _err=$((_err+1)); }
  [ $_err -eq 0 ]
}

# ---------- carga pronta até (ready) ----------
ready_load() {
  READY_ENABLED=0; READY_BY=07:00; READY_TARGET=80; READY_PROFILE=carga_total
  READY_DAYS=1-5; READY_FROM=18:00; READY_MARGIN_MIN=30; READY_RATE_MA=2500; READY_BATTERY_MAH=5000
  [ -f "$CG_DATA/ready.conf" ] && conf_load_safe "$CG_DATA/ready.conf" \
    "READY_ENABLED READY_BY READY_TARGET READY_PROFILE READY_DAYS READY_FROM READY_MARGIN_MIN READY_RATE_MA READY_BATTERY_MAH"
  [ "$READY_ENABLED" = 1 ] || READY_ENABLED=0
  printf '%s' "$READY_BY" | grep -Eq '^([01][0-9]|2[0-3]):[0-5][0-9]$' || READY_BY=07:00
  printf '%s' "$READY_FROM" | grep -Eq '^([01][0-9]|2[0-3]):[0-5][0-9]$' || READY_FROM=18:00
  READY_TARGET=$(num "$READY_TARGET"); [ "$READY_TARGET" -ge 1 ] && [ "$READY_TARGET" -le 100 ] || READY_TARGET=80
  READY_MARGIN_MIN=$(num "$READY_MARGIN_MIN"); [ "$READY_MARGIN_MIN" -ge 0 ] && [ "$READY_MARGIN_MIN" -le 240 ] || READY_MARGIN_MIN=30
  READY_RATE_MA=$(num "$READY_RATE_MA"); [ "$READY_RATE_MA" -ge 100 ] && [ "$READY_RATE_MA" -le 20000 ] || READY_RATE_MA=2500
  READY_BATTERY_MAH=$(num "$READY_BATTERY_MAH"); [ "$READY_BATTERY_MAH" -ge 1000 ] && [ "$READY_BATTERY_MAH" -le 10000 ] || READY_BATTERY_MAH=5000
  val_days "$READY_DAYS" || READY_DAYS=1-5
  [ -n "$READY_PROFILE" ] || READY_PROFILE=carga_total
}
ready_resolve() { # minuto_atual capacidade source -> READY_STATE/ACTIVE/HOLD/START/AT/MIN/TARGET
  READY_STATE=inactive; READY_ACTIVE=0; READY_HOLD=0; READY_START=; READY_AT=$READY_BY; READY_MIN=0
  [ "$READY_ENABLED" = 1 ] || return 1
  [ "$3" = schedule ] || return 1
  _rn=$1; _rcap=$2
  [ "$_rcap" -ge 0 ] && [ "$_rcap" -le 100 ] || return 1
  _rby=$(hhmm_to_min "$READY_BY"); _rfrom=$(hhmm_to_min "$READY_FROM")
  _rtoday=$(date +%w)
  _rsame=0; _rafter=0
  if [ "$_rfrom" -lt "$_rby" ]; then
    # janela no mesmo dia: from..by
    [ "$_rn" -ge "$_rfrom" ] && [ "$_rn" -le "$_rby" ] || return 1
    _rbyday=$_rtoday; _rsame=1
  elif [ "$_rfrom" -gt "$_rby" ]; then
    # janela atravessa a meia-noite: from..24h + 0h..by
    if [ "$_rn" -ge "$_rfrom" ]; then
      _rbyday=$(( (_rtoday + 1) % 7 )); _rafter=1
    elif [ "$_rn" -le "$_rby" ]; then
      _rbyday=$_rtoday
    else
      return 1
    fi
  else
    _rbyday=$_rtoday; _rsame=1
  fi
  sched_day_match "$_rbyday" "$READY_DAYS" || return 1
  READY_TARGET=$(num "$READY_TARGET")
  if [ "$_rcap" -ge "$READY_TARGET" ]; then READY_STATE='done'; return 0; fi
  _rneed=$(( (READY_TARGET - _rcap) * READY_BATTERY_MAH / 100 ))
  _rmins=$(( _rneed * 60 / READY_RATE_MA + READY_MARGIN_MIN ))
  _rstart=$(( _rby - _rmins )); while [ "$_rstart" -lt 0 ]; do _rstart=$(( _rstart + 1440 )); done
  if [ "$_rsame" != 1 ]; then
    # início no "vazio" entre o by e o from: começa no from (pode atrasar)
    if [ "$_rstart" -lt "$_rfrom" ] && [ "$_rstart" -gt "$_rby" ]; then _rstart=$_rfrom; fi
  else
    # janela no mesmo dia: não começa antes do from
    [ "$_rstart" -lt "$_rfrom" ] && _rstart=$_rfrom
  fi
  if [ "$_rsame" = 1 ]; then
    if [ "$_rn" -lt "$_rstart" ]; then READY_STATE=waiting; READY_HOLD=1
    else READY_STATE=charging; READY_ACTIVE=1; fi
  elif [ "$_rafter" = 1 ]; then
    if [ "$_rstart" -ge "$_rfrom" ] && [ "$_rstart" -gt "$_rby" ]; then
      # início no segmento da noite
      if [ "$_rn" -ge "$_rstart" ]; then READY_STATE=charging; READY_ACTIVE=1
      else READY_STATE=waiting; READY_HOLD=1; fi
    else
      # início no segmento da manhã (próximo dia): espera; no próprio by, já está atrasado
      if [ "$_rstart" -lt "$_rby" ]; then READY_STATE=waiting; READY_HOLD=1
      else READY_STATE=charging; READY_ACTIVE=1; fi
    fi
  else
    READY_STATE=charging; READY_ACTIVE=1
  fi
  READY_START=$(printf '%02d:%02d' $(( _rstart / 60 )) $(( _rstart % 60 )))
  READY_MIN=$_rmins
  return 0
}
val_ready() { # arquivo -> 0 se válido
  _err=0; _seen=" "
  while IFS='=' read -r _k _v; do
    _k=$(trim "$_k"); _v=$(trim "$_v")
    case "$_k" in ''|'#'*) continue;; esac
    case "$_k" in
      READY_ENABLED|READY_BY|READY_TARGET|READY_PROFILE|READY_DAYS|READY_FROM|READY_MARGIN_MIN|READY_RATE_MA|READY_BATTERY_MAH) ;;
      *) echo "chave desconhecida: $_k"; _err=1; continue ;;
    esac
    case "$_seen" in *" $_k "*) echo "chave duplicada: $_k"; _err=1;; esac
    _seen="$_seen$_k "
    case $_k in
      READY_ENABLED) case $_v in 0|1) ;; *) echo "READY_ENABLED deve ser 0 ou 1"; _err=1;; esac ;;
      READY_BY|READY_FROM)
        printf '%s' "$_v" | grep -Eq '^([01][0-9]|2[0-3]):[0-5][0-9]$' || { echo "$_k inválido (HH:MM)"; _err=1; } ;;
      READY_TARGET)
        case $_v in ''|*[!0-9]*) echo "READY_TARGET deve ser numérico"; _err=1;; *) [ "$_v" -ge 1 ] && [ "$_v" -le 100 ] || { echo "READY_TARGET deve estar entre 1 e 100"; _err=1; };; esac ;;
      READY_PROFILE)
        if [ -z "$_v" ] || ! profile_exists "$_v" "${2:-$CG_DATA/profiles.conf}"; then echo "READY_PROFILE '$_v' não existe"; _err=1; fi ;;
      READY_DAYS)
        val_days "$_v" || { echo "READY_DAYS inválido (0-6, 0=dom; ex. 1-5)"; _err=1; } ;;
      READY_MARGIN_MIN)
        case $_v in ''|*[!0-9]*) echo "READY_MARGIN_MIN deve ser numérico"; _err=1;; *) [ "$_v" -le 240 ] || { echo "READY_MARGIN_MIN deve ser <= 240"; _err=1; };; esac ;;
      READY_RATE_MA)
        case $_v in ''|*[!0-9]*) echo "READY_RATE_MA deve ser numérico"; _err=1;; *) [ "$_v" -ge 100 ] && [ "$_v" -le 20000 ] || { echo "READY_RATE_MA deve estar entre 100 e 20000"; _err=1; };; esac ;;
      READY_BATTERY_MAH)
        case $_v in ''|*[!0-9]*) echo "READY_BATTERY_MAH deve ser numérico"; _err=1;; *) [ "$_v" -ge 1000 ] && [ "$_v" -le 10000 ] || { echo "READY_BATTERY_MAH deve estar entre 1000 e 10000"; _err=1; };; esac ;;
    esac
  done < "$1"
  [ $_err -eq 0 ]
}

# ---------- despertar para a agenda (RTC wakealarm + wakelock) ----------
# Os caminhos podem ser sobrescritos por env (usado nos testes; sem env usa /sys).
wake_detect() { # define WAKE_MODE=rtc|wakelock|none e WAKE_ALARM/WAKE_LOCK/WAKE_UNLOCK
  WAKE_ALARM=${CG_RTC_WAKEALARM:-}
  WAKE_LOCK=${CG_WAKE_LOCK:-}
  WAKE_UNLOCK=${CG_WAKE_UNLOCK:-}
  if [ -z "${CG_RTC_WAKEALARM+x}" ]; then
    for _wa in /sys/class/rtc/rtc0/wakealarm /sys/class/rtc/rtc1/wakealarm /sys/class/rtc/rtc2/wakealarm; do
      [ -w "$_wa" ] && { WAKE_ALARM=$_wa; break; }
    done
  fi
  if [ -z "${CG_WAKE_LOCK+x}" ] && [ -w /sys/power/wake_lock ] && [ -w /sys/power/wake_unlock ]; then
    WAKE_LOCK=/sys/power/wake_lock; WAKE_UNLOCK=/sys/power/wake_unlock
  fi
  if [ -n "$WAKE_ALARM" ] && [ -w "$WAKE_ALARM" ]; then WAKE_MODE=rtc
  elif [ -n "$WAKE_LOCK" ] && [ -w "$WAKE_LOCK" ] && [ -n "$WAKE_UNLOCK" ] && [ -w "$WAKE_UNLOCK" ]; then WAKE_MODE=wakelock
  else WAKE_MODE=none; fi
  return 0
}
wake_alarm_set() { # $1 = epoch absoluto; grava 0 e depois o alarme; confirma que o nó ficou armado
  [ -n "${WAKE_ALARM:-}" ] && [ -w "$WAKE_ALARM" ] || return 1
  case "$1" in ''|*[!0-9]*) return 1;; esac
  [ "$1" -gt 0 ] || return 1
  { echo 0 > "$WAKE_ALARM"; } 2>/dev/null || return 1
  { echo "$1" > "$WAKE_ALARM"; } 2>/dev/null || return 1
  _war=$(rd "$WAKE_ALARM")
  case "$_war" in ''|*[!0-9]*) return 1;; esac
  return 0
}
wake_alarm_clear() { # desarma o alarme (se houver)
  [ -n "${WAKE_ALARM:-}" ] && [ -w "$WAKE_ALARM" ] || return 0
  { echo 0 > "$WAKE_ALARM"; } 2>/dev/null
  return 0
}
wake_lock_on() { # segura o aparelho acordado
  [ -n "${WAKE_LOCK:-}" ] && [ -w "$WAKE_LOCK" ] || return 1
  { echo "${CG_WAKE_NAME:-chargeguard_sched}" > "$WAKE_LOCK"; } 2>/dev/null
}
wake_lock_off() { # solta o wakelock (idempotente: seguro chamar sem ter segurado)
  [ -n "${WAKE_UNLOCK:-}" ] && [ -w "$WAKE_UNLOCK" ] || return 1
  { echo "${CG_WAKE_NAME:-chargeguard_sched}" > "$WAKE_UNLOCK"; } 2>/dev/null
}
# watchdog: o sono do próprio cgwatch foi esticado? -> o aparelho suspendeu.
# O relógio de parede avança na suspensão, mas sleep() usa CLOCK_MONOTONIC (congela).
# Não serve comparar com /proc/uptime: em kernels Android ele inclui o tempo suspenso (DW≈DU).
watch_suspended() { # $1 = DW (parede desde o último ciclo) $2 = último sono pedido (WD_INTERVAL)
  [ "$1" -gt $(( $2 + 60 )) ]
}

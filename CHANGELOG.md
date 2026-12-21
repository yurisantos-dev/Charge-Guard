# ChargeGuard — changelog

## v1.2.1 (versionCode 7)
- **Pausa em 80% que não segurava (80% → 100%)**: em alguns kernels (ex.: `qcom-battery/input_suspend`
  do Xiaomi 13) a própria pausa zera `present`/`online` do USB; o daemon interpretava como
  "carregador removido", liberava a pausa e a carga voltava (ciclo pausa/libera a cada ~2,3 min).
  Agora, se a pausa é do próprio daemon (nó `SW_PATH` ainda no valor de pausa, ou ilegível),
  `present=0` **não** é tratado como remoção: a pausa sai pela histerese (cap ≤ retoma), mudança de
  perfil/agenda, `cgctl resume`, ou se o nó já tiver voltado ao normal (remoção real). Vale para
  pausas por capacidade, temperatura, sensor, ready e manual. Com o cabo fora o estado pode mostrar
  "pausado" até a histerese — é o efeito colateral esperado.
- **Watchdog não reinicia mais à toa depois de suspensão**: em kernels cujo `/proc/uptime` conta o
  tempo suspenso, ao acordar o heartbeat parecia velho e o `cgwatch` reiniciava o daemon (982
  "sem heartbeat" no log; 4 ainda na v1.2.0, enquanto desconectado). Agora, se o processo está vivo,
  o watchdog manda `USR1` para acordar o daemon e reavalia o heartbeat antes de reiniciar; daemon
  travado/ausente continua sendo reiniciado (coberto com `SIGSTOP` no teste).
- **Aviso de envelope**: mostra o valor original e o ajustado (ex.: `W 65->60`) e não repete a cada
  reinício (fica em `state/hard_logged`, por perfil + valores); é limpo quando o perfil deixa de
  estourar o envelope. Obs.: o "60W" no log já era o valor limitado — o perfil `dia` pedia >60W.
- **Resumo periódico** usa o estado/perfil/limite que valiam no início do ciclo (mesmo instante das
  leituras): não sai mais "estado=pausado ... potência=6,5W" no ciclo em que a pausa foi aplicada.
- Novos testes: `test-pause-hold.sh`, `test-watchdog.sh`, `test-envelope.sh`; `test-safety.sh`
  atualizado para o novo comportamento de pausa.

## v1.2.0 (versionCode 6)
- Notificações do sistema (`cmd notification post`): pausa por temperatura, falha de sensor
  (temperatura ilegível), watchdog reiniciado e bateria no alvo (pausa por capacidade).
- Nova opção `NOTIFY=1` em Configurações (WebUI/`settings.conf`) para ligar/desligar;
  `cgctl notify [texto]` envia uma notificação de teste.

## v1.0.4 (versionCode 5)
- Corrige o flake do teste do limite nativo (e um risco real fora dos testes): o `trap` de
  TERM/INT/HUP chamava `exit` direto; quando o sinal chegava durante o `wait` do `sleep_tick`,
  o `exit` reentrava no cleanup do EXIT e interrompia a restauração do limite nativo
  (`charge_control_end_threshold`), deixando o nó em 64% depois de parar o daemon. Agora o handler
  só marca `STOP_REQ` e acorda o `sleep`; o loop sai normalmente e o cleanup roda até o fim.
- Cleanup restaura os nós antes de logar (e registra "limite nativo restaurado") e remove o pidfile
  antes de sair.
- `cgd` não apaga mais `stopped` ao iniciar (evita daemon zumbi ressuscitado após `stop`);
  `cgwatch` também trata o sinal sem `exit` no trap e não reinicia quando a parada foi pedida.
- Novo `tests/test-stop.sh` (regressão: parar durante o sleep restaura limite e remove pidfile).
- Zip do release continua **sem `docs/`** (prints ficam só no README do GitHub).

## v1.0.3 (versionCode 4)
- Atualização pelo próprio KernelSU/Magisk: `updateJson` no `module.prop` aponta para o `update.json`
  do repositório; o gerenciador passa a mostrar atualizações automáticas.
- `update.json` e `CHANGELOG.md` no repositório para o fluxo de releases.

## v1.0.2 (versionCode 3)
- Backup e restauração do Phantom Process Killer ao desinstalar (e ao desligar `DISABLE_PHANTOM_KILLER`).
- Prints do WebUI no README (`docs/screenshots/`), incluídos no zip.
- Teste de regressão `tests/test-phantom.sh`.

## v1.0.1 (versionCode 2)
- Correção de segurança (risco alto): `cgctl import` e o carregamento de configs não executam mais
  shell — parser estrito `CHAVE=valor` para `settings.conf`/`nodes.conf`/`ready.conf`.
- `build.sh` lê a versão do `module.prop`; CI verifica o zip dinamicamente.

## v1.0 (versionCode 1)
- Primeira versão: agenda, perfis, limite de potência (W), proteção térmica, watchdog,
  WebUI Material You, descoberta automática de nós de carga, exportação de log em `.txt`.

# ⚡ ChargeGuard

**Controle inteligente de carga para qualquer Android rooteado — 100% vibecodado** 🤙

![Android](https://img.shields.io/badge/Android-10%2B%20(API%2029)-3DDC84?logo=android&logoColor=white)
![Root](https://img.shields.io/badge/Root-KernelSU%20%7C%20Magisk%20%7C%20APatch-6366F1)
![Versão](https://img.shields.io/badge/vers%C3%A3o-v1.0-181717)
![Vibe](https://img.shields.io/badge/%E2%9A%A1-100%25%20vibecodado-ec4899)

> ⚡ **Este módulo foi inteiro escrito "no vibes".** Cada linha de shell, o daemon, o
> watchdog, a WebUI e até este README saíram de conversas com IA (DeepSeek Harness).
> Nada de lista fixa de aparelhos: o ChargeGuard **descobre e testa os nós de carga sozinho**.

## O que é

ChargeGuard é um módulo de **KernelSU** (funciona também em **Magisk** e **APatch**) que
assume o controle da carga do seu aparelho: agenda perfis por horário e dia da semana, pausa
e retoma a carga por porcentagem, limita a **potência em W** (malha fechada), protege contra
calor e registra tudo em log + painel web. É o substituto "no vibes" do ACC + DJS.

## ⚡ Vibecodado (e orgulhoso disso)

- **Feito com DeepSeek Harness (DSH)**: o autor descrevia o que queria, a IA escrevia,
  rodava os testes e ajustava — num vaivém infinito de "vibe".
- **Nenhum aparelho específico**: em vez de dizer "funciona no modelo X", o módulo **mede**
  quais nós sysfs funcionam no seu kernel via `cgctl discover`.
- **Testado por máquina**: uma suíte com `sysfs` falso valida toda a lógica sem depender de
  hardware (`sh tests/run.sh`).

## Funcionalidades

- ⏰ **Agenda circular**: perfis por `HH:MM` e dia da semana (sobrevive a reboot e a horários perdidos).
- 🔋 **Pausa/retoma por capacidade** (histerese) e **limite de corrente (mA)** ou **potência (W)**.
- 🌡️ **Proteção térmica**: cooldown, temperatura máxima e envelope de segurança (`HARD_MAX_*`).
- ⏳ **"Pronto até"** (`ready.conf`): retém a carga e calcula quando começar para chegar ao alvo no horário.
- 🛡️ **Watchdog** (`cgwatch`): reinicia o daemon se o heartbeat travar; daemon e watchdog se supervisionam.
- 🩺 **`cgctl doctor`**: diagnóstico só-leitura de root/SELinux, configs, nós, sensores e saúde da bateria.
- 📊 **WebUI Material You** (sem CDN/framework): Status, Perfis, Agenda, Resumo e Mais.
- 📈 **Histórico e gráficos** (W, °C, %), **resumo diário** e **export/import** `.tar.gz`.
- 🔧 **Fail-safe**: restaura a carga normal ao parar/desinstalar/desativar.

## Como funciona

- O **daemon `cgd`** lê bateria/temperatura/corrente a cada 10 s (carregando) ou 60 s (ocioso).
- A **agenda** escolhe o perfil pelo relógio; o **perfil** define pausa/retoma, limite de
  corrente/potência, cooldown e temperatura máxima.
- No limite de **W**, o daemon estima a corrente inicial (`I = P / V`) e ajusta em **malha
  fechada** medindo `current_now × voltage_now`, até a potência ficar dentro de ±5/15 % da meta.
- Os **nós de carga** (pausa e corrente) são descobertos por teste real no `cgctl discover`
  — funciona em Snapdragon, MediaTek, Exynos e outras plataformas que exponham um nó gravável.

## Requisitos

- **Android 10+ (API 29)** com **root**: KernelSU, Magisk ou APatch.
- Recomendado desativar/remover o **ACC** e o **DJS** (eles brigam pelos mesmos nós).

## Instalação

1. Instale o `chargeguard-v1.0.zip` pelo seu gerenciador de root e **reinicie**.
2. Com o **carregador conectado** e bateria **< 98 %**, descubra os nós:
   ```sh
   su -c "sh /data/adb/modules/chargeguard/bin/cgctl discover"
   ```
   (ou *WebUI → Mais → Nós → Descobrir nós*). Demora ~1–2 min; o serviço é pausado e reiniciado sozinho.
3. Abra o **WebUI** no gerenciador de root, ou rode `cgctl status`.

> Após a descoberta, os nós ficam em `/data/adb/chargeguard/nodes.conf` e o daemon começa
> a aplicar os perfis da agenda.

## WebUI

Navegação inferior: **Status · Perfis · Agenda · Resumo · Mais**.
Em **Mais**: Configurações, Histórico, Watchdog, Log e Nós.
Tema Material You claro/escuro, gráficos inspecionáveis por toque, export/import e
checklist de primeiro uso. Na aba **Log**, o botão **Salvar .txt** grava o log completo
em `/sdcard/Download/` (ou no diretório informado).

## CLI (`cgctl`, atalho `cg`)

| comando | função |
|---|---|
| `status` / `watch` | estado atual / atualização contínua |
| `profiles` / `schedule` | lista perfis / agenda (marca o item vigente) |
| `force <perfil> [min]` / `auto` | força um perfil (validade opcional) / volta à agenda |
| `pause [min]` / `resume` | pausa manual da carga |
| `enable` / `disable` | liga/desliga o controle (disable restaura carga normal) |
| `set CHAVE valor` | altera `settings.conf`/`nodes.conf` com validação |
| `discover` / `nodes` | descobre e testa nós / lista candidatos e configuração |
| `validate` | valida perfis, agenda, settings e nós |
| `log [N\|-f]` / `log export [dir]` | últimas N linhas / acompanhar / salva o log completo em um `.txt` |
| `start` `stop` `restart` | controla daemon + watchdog |
| `restore` | restaura carga normal (sem daemon) |
| `settings` | valores efetivos das configurações (usado pela WebUI) |
| `history [N]` | últimas N amostras do histórico (CSV) |
| `ready` | configuração/previsão de "pronto até" |
| `daily [N]` | resumo diário (CSV) |
| `doctor [--json]` | diagnóstico de nós, sensores, config e serviço |
| `export [destino]` / `import <arquivo>` | backup/restauração `.tar.gz` |

## Arquivos (`/data/adb/chargeguard/`)

| arquivo | conteúdo |
|---|---|
| `profiles.conf` | `nome\|pausa\|retoma\|mA\|W\|cooldown\|max_temp\|cooldown_ma` (101 = sem teto; 0 = sem limite) |
| `schedule.conf` | `HH:MM\|perfil\|dias` (dias opcional: 0=dom, vazio/`*`=todos) |
| `ready.conf` | "pronto até": alvo, horário, perfil, dias, janela, margem e taxa |
| `settings.conf` | intervalos, log, tolerâncias, unidades dos sensores, envelope e limite nativo |
| `nodes.conf` | nós de pausa/corrente e limite nativo (gerado por `discover`) |
| `log/chargeguard.log` | log com rotação (`LOG_MAX_KB`, 2 backups) |
| `state/` | `status.json`/`status.kv`, pids, heartbeat, override, hold |
| `state/history.csv` | histórico para os gráficos |
| `state/daily.csv` | resumo diário (Wh, tempos, temperatura máxima) |

Perfis padrão: **21:00 → `noite`** (pausa 80 %, retoma 60 %, 15 W, cooldown 37 °C / 1000 mA,
max 45 °C) e **05:30 → `carga_total`** (sem teto; cooldown 40 °C / 2000 mA, max 50 °C ainda
protegem). O perfil `dia` (10:00, 90 %/80 %) vem comentado.

## Limitações conhecidas

- Os **nomes de nós variam** por kernel/ROM — por isso o `discover` **mede** se o nó funciona.
- Em carregadores de ~120 W (charge pump), o nó de corrente pode ser ignorado.
- `current_now`/`voltage_now` são assumidos em µA/µV; se o seu kernel usar outra unidade,
  ajuste `CURRENT_NOW_DIV`/`VOLTAGE_NOW_DIV` em `settings.conf`.
- O W controlado é **potência na bateria**, não na tomada (a tomada mostra ~5–10 % a mais).
- Sem nó `present`/`online`, a liberação por tempo ao desconectar fica desativada — a pausa
  sai pela histerese, pela agenda ou por `cgctl resume`.
- O **limite nativo** (`charge_control_end_threshold`) é experimental.
- **"Pronto até" é estimativa**: ajuste `READY_RATE_MA`/`READY_MARGIN_MIN` para o seu carregador.

## Testes

A suíte roda num `sysfs` falso, sem aparelho (`sh`/`dash`/`mksh`):

```sh
sh tests/run.sh
```

No Android, aponte o diretório temporário: `TMPDIR=/data/local/tmp sh tests/run.sh`.

## Build

O zip precisa ter o `module.prop` na raiz (não a pasta do projeto):

```sh
sh build.sh
```

Gera `build/chargeguard-v1.0.zip` (inclui `tests/`); requer `zip`.

## Licença

MIT — veja [LICENSE](LICENSE).

## ⚠️ Aviso — vibecodado

Este módulo mexe nos nós de carga do kernel. Foi escrito "no vibes" com IA, tem fail-safes
e uma suíte de testes, mas **use por sua conta e risco**: mexa em bateria/carga apenas se
souber o que está fazendo — e não culpe a IA (nem o autor) se algo der errado. 😅

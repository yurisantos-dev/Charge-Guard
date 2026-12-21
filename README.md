# ⚡ ChargeGuard

**Controle de carga para qualquer Android rooteado — 100% vibecodado** 🤙

![Android 10+](https://img.shields.io/badge/Android-10%2B%20(API%2029)-3DDC84?logo=android&logoColor=white)
![Root](https://img.shields.io/badge/Root-KernelSU%20%7C%20Magisk%20%7C%20APatch-6366F1)
[![CI](https://github.com/yurisantos-dev/Charge-Guard/actions/workflows/ci.yml/badge.svg)](https://github.com/yurisantos-dev/Charge-Guard/actions/workflows/ci.yml)
![Vibe](https://img.shields.io/badge/%E2%9A%A1-100%25%20vibecodado-ec4899)

Módulo **KernelSU / Magisk / APatch** que controla a carga do aparelho: agenda perfis, pausa
por porcentagem, limita a potência em **W**, protege contra calor e registra logs + WebUI.
Substitui ACC + DJS.

> ⚡ Escrito inteiro "no vibes" com IA (DeepSeek Harness). Sem lista de aparelhos: o módulo
> **descobre e testa** os nós de carga do seu kernel (`cgctl discover`).

## Prints

<table>
<tr>
<td><img src="docs/screenshots/status-dark.png" alt="Status (tema escuro)" width="220"></td>
<td><img src="docs/screenshots/status-light.png" alt="Status (tema claro)" width="220"></td>
<td><img src="docs/screenshots/profiles-dark.png" alt="Perfis" width="220"></td>
<td><img src="docs/screenshots/schedule-dark.png" alt="Agenda" width="220"></td>
</tr>
<tr>
<td><img src="docs/screenshots/history-dark.png" alt="Histórico" width="220"></td>
<td><img src="docs/screenshots/log-dark.png" alt="Log" width="220"></td>
<td><img src="docs/screenshots/settings-dark.png" alt="Configurações" width="220"></td>
<td><img src="docs/screenshots/insights-dark.png" alt="Resumo" width="220"></td>
</tr>
</table>

> Prints do WebUI em modo demonstração (`webroot/index.html?demo`).

## Funcionalidades

- ⏰ Agenda por horário e dia da semana
- 🔋 Pausa/retoma por % (histerese), limite de corrente (mA) ou potência (W) em malha fechada
- 🌡️ Proteção térmica e envelope de segurança (`HARD_MAX_*`)
- ⏳ "Pronto até": calcula quando começar para atingir o alvo no horário
- 🛡️ Watchdog com autorreinício e fail-safe que restaura a carga normal
- 🔄 Backup e restauração do Phantom Process Killer ao desinstalar
- 🔔 Atualização pelo próprio KernelSU/Magisk (via `updateJson`)
- 📣 Notificações do sistema: pausa por temperatura, falha de sensor, watchdog reiniciado e bateria no alvo
- 🩺 `cgctl doctor`, histórico/gráficos, resumo diário, export/import `.tar.gz`
- 📊 WebUI Material You (claro/escuro), sem framework nem CDN

## Requisitos

- Android **10+ (API 29)** com root (KernelSU, Magisk ou APatch)
- Desative o **ACC/DJS** antes de usar (brigam pelos mesmos nós)

## Instalação

1. Instale `chargeguard-v1.2.1.zip` e **reinicie**.
2. Com carregador conectado e bateria < 98 %, descubra os nós:
   ```sh
   su -c "sh /data/adb/modules/chargeguard/bin/cgctl discover"
   ```
   (ou **WebUI → Mais → Nós → Descobrir nós**).
3. Abra a **WebUI** ou rode `cgctl status`.

> **Atualizações:** a partir da v1.0.3 o KernelSU/Magisk consulta o `update.json` do repositório e
> oferece a nova versão sozinho. Quem está na v1.0.2 ou anterior (que não tinha `updateJson`)
> precisa instalar a versão atual (v1.2.1) uma vez; depois disso os updates aparecem no gerenciador.

## WebUI

**Status · Perfis · Agenda · Resumo · Mais** — em Mais: Configurações, Histórico, Watchdog,
Log (botão **Salvar .txt**) e Nós.

## CLI (`cgctl`)

| comando | função |
|---|---|
| `status` / `watch` | estado atual / contínuo |
| `profiles` / `schedule` | perfis / agenda |
| `force <perfil> [min]` / `auto` | força perfil / volta à agenda |
| `pause [min]` / `resume` | pausa / retoma manual |
| `enable` / `disable` | liga/desliga o controle |
| `set CHAVE valor` | altera `settings.conf`/`nodes.conf` |
| `discover` / `nodes` | descobre/testa nós / lista configuração |
| `log [N]` / `log export [dir]` | log / salva o log em `.txt` |
| `start` `stop` `restart` / `restore` | daemon+watchdog / restaura carga |
| `doctor` / `validate` | diagnóstico / valida configs |
| `notify [texto]` | envia uma notificação de teste do sistema |
| `export [destino]` / `import <arquivo>` | backup/restauração `.tar.gz` |

Outros: `settings`, `health`, `history`, `daily`, `ready` (uso da WebUI).

## Configuração

Arquivos em `/data/adb/chargeguard/`: `profiles.conf`, `schedule.conf`, `ready.conf`,
`settings.conf`, `nodes.conf` (+ `log/` e `state/`). Perfis padrão: **21:00 → `noite`**
(80 %/60 %, 15 W) e **05:30 → `carga_total`** (sem teto). Tudo editável pela WebUI ou `cgctl set`.
`NOTIFY=1` (padrão) liga as notificações do sistema; `cgctl notify` envia uma de teste.

## Limitações

- Nomes de nós variam por kernel/ROM — por isso existe o `discover`.
- Carregadores de ~120 W (charge pump) podem ignorar o nó de corrente.
- Unidades de `current_now`/`voltage_now` assumidas em µA/µV (`CURRENT_NOW_DIV`/`VOLTAGE_NOW_DIV`).
- O W medido é a **potência na bateria**, não na tomada.
- Limite nativo (`charge_control_end_threshold`) e "Pronto até" são experimentais/estimativa.
- Em alguns kernels a pausa via `input_suspend` zera `present`/`online` do USB: com a pausa ativa o
  módulo trata isso como pausa (não como remoção do cabo) — ela sai pela histerese, mudança de
  perfil/agenda ou `cgctl resume`; com o cabo fora o estado pode mostrar "pausado" até lá.
- Notificações usam `cmd notification post`; algumas ROMs restritivas podem bloquear ou silenciar
  (teste com `cgctl notify`; ajuste também as notificações do "Shell"/"Android" nas configurações).

## Testes e build

```sh
sh tests/run.sh   # sysfs falso, sem aparelho
sh build.sh       # gera build/chargeguard-v1.2.1.zip
```

## Licença e aviso

MIT — veja [LICENSE](LICENSE). Este módulo mexe nos nós de carga do kernel: foi escrito "no
vibes" com IA, tem fail-safes e testes, mas **use por sua conta e risco**. 😅

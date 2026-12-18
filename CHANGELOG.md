# ChargeGuard — changelog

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

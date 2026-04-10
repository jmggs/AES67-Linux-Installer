# Contribuir

Contribuições são bem-vindas — especialmente testes em hardware diferente.

## Como contribuir

1. Faz fork do repositório
2. Cria um branch: `git checkout -b fix/descricao-do-problema`
3. Faz as alterações e testa numa máquina real
4. Abre um Pull Request com o output completo da instalação

## Reportar problemas

Abre uma Issue incluindo:

- Versão do Debian (`cat /etc/debian_version`)
- Versão do kernel (`uname -r`)
- Hardware (CPU, NIC)
- Output completo do script de instalação
- Output de `bash aes67-status.sh`

## Testar noutras distros

O script foi testado em Debian 13 (Trixie). Pull Requests para:

- Debian 12 (Bookworm) — kernel 6.1.x
- Ubuntu 24.04 LTS — kernel 6.8.x
- Ubuntu 22.04 LTS — kernel 5.15.x

são muito bem-vindos.

## Estrutura do projeto

```
install-aes67-debian13.sh   Script principal de instalação
uninstall.sh                Remoção limpa
aes67-status.sh             Diagnóstico rápido
README.md                   Documentação
```

## Dependências externas (clonadas pelo script)

| Repo | Branch | Função |
|------|--------|--------|
| [bondagit/ravenna-alsa-lkm](https://github.com/bondagit/ravenna-alsa-lkm) | `aes67-daemon` | Kernel module |
| [bondagit/aes67-linux-daemon](https://github.com/bondagit/aes67-linux-daemon) | `master` | Daemon + WebUI |
| [yhirose/cpp-httplib](https://github.com/yhirose/cpp-httplib) | `v0.11.4` | HTTP library (header-only) |

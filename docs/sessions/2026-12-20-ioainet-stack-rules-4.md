# Сессия 2026-12-20-ioainet-stack-rules-4 — промт открытия

**Строка открытия:** «Прочитай `docs/sessions/2026-12-20-ioainet-stack-rules-4.md` и `docs/ioainet-plan-tree.md`; проверь SSH `root@212.108.82.12:22` ключом `/root/ioainet_server_key` и Hostkey API (`secrets/hostkey_api_key`), затем снапшот → инвентаризация → hardening → Docker → Portainer+NPM → `core.ioainet.io`».

## Состояние на входе (20.12.2026 ~00:33 MSK)
- Hostkey id `21258`: свежая Ubuntu 26.04.1 LTS после переустановки; `reinstall: ""`, статус `rent`, snapshots пусты.
- SSH `root@212.108.82.12:22` по ключу работает (hostname `ioainet-io`); host key сменился — `KNOWN_HOSTS=/root/ioainet_io/var/known_hosts` (в `~/.ssh/known_hosts` из sandbox писать нельзя).
- Пароль root был просрочен; `scripts/ioainet-root-key-install.sh` сменил его на новый и сохранил в `secrets/root_password` (600, не печатать).
- Hostkey API: токен `ioainet_io_agent` в `secrets/hostkey_api_key` работает (Customer server, id 21258). `scripts/ioainet-hostkey-api.sh`: status/reinstall-status/snapshots/snapshot/power-on/off.
- На сервере: `ioainet` нет, UFW нет, TZ `Europe/Amsterdam` (нужна `Europe/Moscow`), **Docker уже стоит** (docker-ce 29.10.2, compose v5.8.1, active), `/opt/stacks` нет, контейнеров нет.
- В `secrets/` остались от старой установки `portainer_admin_password`, `portainer_api_token`, `npm_admin_password` — удалить/перегенерировать перед setup-pm.
- `docs/snapshots/ioainet-inventory-2026-12-19.md` устарел; дерево плана после последней переустановки не обновлялось.

## Шаги (по порядку)
1. `bash scripts/ioainet-hostkey-api.sh snapshot clean-01` — снапшот до изменений.
2. Инвентаризация: `SSH_USER=root SSH_PORT=22 KNOWN_HOSTS=/root/ioainet_io/var/known_hosts bash scripts/ioainet-inventory.sh > docs/snapshots/ioainet-inventory-2026-12-20.md`.
3. Hardening: `KNOWN_HOSTS=/root/ioainet_io/var/known_hosts bash scripts/ioainet-hardening.sh` (ioainet+sudo+ключ, TZ MSK, SSH 2222 только ключ/ioainet, UFW 2222/80/443, fail2ban/chrony/unattended-upgrades, DOCKER-USER, sshrc; проверить вторую сессию; root@22 закроется).
4. Docker: `SSH_PORT=2222 SSH_USER=ioainet KNOWN_HOSTS=/root/ioainet_io/var/known_hosts bash scripts/ioainet-install-docker.sh` (уже стоит — проверит/применит daemon.json и DOCKER-USER).
5. Стеки: `SSH_PORT=2222 SSH_USER=ioainet KNOWN_HOSTS=/root/ioainet_io/var/known_hosts bash scripts/ioainet-deploy-first.sh` (portainer→nginx NPM→portal; фиксы portal html/healthcheck Portainer уже в скрипте).
6. Удалить старые `secrets/portainer_admin_password`, `secrets/portainer_api_token`, `secrets/npm_admin_password`; `SSH_PORT=2222 SSH_USER=ioainet KNOWN_HOSTS=/root/ioainet_io/var/known_hosts bash scripts/ioainet-setup-pm.sh` (Portainer admin+токен через setup_token из логов; NPM 2.17 setup-режим → info@ioainet.io; ACL Tunnel only; LE; proxy core→portal:80; проверки 403/200).
7. 2FA Portainer/NPM — владельцем через тоннель; обновить `docs/ioainet-plan-tree.md` (`[x]/[~]`, дата/итог), отчёт, коммит+push deploy-ключом (`/root/ioainet_deploy_key`); chronos-тома на машине нет.

## Проверки и ограничения
- Снаружи после NPM открыты только 2222/80/443; 81/9443 — только 127.0.0.1. `core.ioainet.io` снаружи 403 (ACL), через SSH-тоннель 200 + валидный LE TLS.
- Откат hardening: `/root/ioainet-hardening-rollback.sh` (таймер 10 мин при смене SSH). Правила: `docs/ioainet-operations-rules.md`.
- Без подтверждения не менять DNS/443/секреты; переустановку Hostkey не запускать; секреты не печатать.

# Сессия 2026-12-19-ioainet-stack-rules-3 — промт открытия новой сессии

**Короткая строка открытия:** «Прочитай `docs/sessions/2026-12-19-ioainet-stack-rules-3.md` и `docs/ioainet-plan-tree.md`; проверь SSH к `212.108.82.12` (ключ `/root/ioainet_server_key`, `root@22`), затем снапшот → инвентаризация → hardening → Portainer+NPM → `core.ioainet.io`».

## Цель и приоритет
- Hostkey `212.108.82.12` (`ioainet.io`): доступ SSH → Portainer + NPM → сразу `core.ioainet.io`; дальше по дереву плана.
- Статусы: `docs/ioainet-plan-tree.md`; правила: `docs/ioainet-operations-rules.md`, `docs/ioainet-hostkey.md`.

## Состояние на входе (19.12.2026 ~21:56 MSK)
- Владелец **переустановил сервер** на Ubuntu 26.04 и вставил наш ключ ed25519 при установке:
  `ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL6xxgapHa3I7jiWjeP0a8UVpAO4repyOTN9PKiolOmM` (comment `ioainet-server-access-20261219`).
- Приватный ключ: `/root/ioainet_server_key` (ed25519); RSA-альтернатива: `secrets/ioainet_server_key_rsa` (gitignored).
- Проверка 19.12.2026 ~22:12 MSK: после переустановки порты 22/2222/80/443 ещё закрыты (ssh timeout); первый вход — `root@212.108.82.12:22` по ключу (проверить `root`, `ubuntu`, `ioainet`), либо статус сервера через Hostkey API.
- `ioainet` может ещё не существовать — создать/добавить ключ по `docs/ioainet-hostkey.md` (там команды консоли), агент — не root.
- Hostkey API-ключ `ioainet_io_agent` создан, активен, IP ACL `82.23.177.216/32`; токен **сохранён** в `secrets/hostkey_api_key` (600, 33 байта, gitignored; не печатать). Проверить его через Invapi API (auth/login) и посмотреть карточку сервера.
- На сервере пока ничего не установлено (переустановка с чистого листа); старый статус «порт 22 открыт, ключ отклонён» устарел.

## Что уже готово в Git (main)
- `infra/portainer/docker-compose.yml` — Portainer CE 2.45.6 (digest), `127.0.0.1:9443`, `--http-disabled`.
- `infra/nginx/docker-compose.yml` — NPM 2.17.1 (digest), 80/443 публично, 81 loopback, сеть `ioainet_net`.
- `infra/portal/` — portal (nginx 1.27-alpine digest) + стартовые страницы `core`, `stacks`, `control`, `chronos`.
- Скрипты: `scripts/ioainet-inventory.sh` (read-only снимок), `scripts/ioainet-deploy-first.sh` (portainer→nginx→portal, бэкап/откат), `scripts/ioainet-portscan.sh`.
- Коммиты: `6b16b33`, `91a6ace`, `210eb74`, `b44d4d5`.

## Первые шаги в новой сессии
1. Проверить `ssh root@212.108.82.12` ключом; порты 22/2222/80/443; дождаться конца переустановки.
2. Прочитать `docs/ioainet-plan-tree.md`, `docs/ioainet-hostkey.md`, `docs/ioainet-operations-rules.md`; сверить `git status`/`origin/main`.
3. Read-only инвентаризация (`scripts/ioainet-inventory.sh`); зафиксировать TZ `Europe/Moscow`.
4. Снапшот `clean-01` (Hostkey панель/API) до изменений.
5. Hardening по дереву (1.2): SSH только ключ, `ioainet` + sudo, UFW/DOCKER-USER; порт 2222 по плану с проверкой второй сессии.
6. Docker (если нет) → `scripts/ioainet-deploy-first.sh` → Portainer/NPM: свой admin + 2FA, API-токен агенту, Let's Encrypt, проверить порты снаружи.
7. `core.ioainet.io`: NPM-хост → `http://portal:80`, ACL «Tunnel only» (до Authelia), TLS; проверить через тоннель и снаружи (401/403).
8. После каждого шага — обновить `ioainet-plan-tree.md` (`[x]/[~]` + дата/итог), коротко владельцу, значимое — `scripts/chronos-event.mjs`.

## Ограничения
- Без подтверждения не менять DNS/443/секреты; VPN — в долг; Guacamole — позже.
- Админ-операции — скриптами (бэкап → проверка → откат), без ИИ; секреты не в чат/Git; изменения — коммит+push в Git.
- При сомнениях — R-28/экспертный шлюз; второе мнение — только sanitized.

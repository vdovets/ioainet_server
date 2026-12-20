# Промт новой сессии ioainet (21.12.2026 ~00:10 MSK)

Продолжи ioainet. Сначала прочитай:
- `docs/sessions/2026-12-21-ioainet-46.md` (итог 20.12/21.12: Яндекс 360 доступы/токены/offlinenet/Hostkey/Диск)
- `docs/sessions/2026-12-20-ioainet-45.md` (итог 4.5 и все долги), `docs/sessions/2026-12-20-next-session-prompt.md`
- `docs/ioainet-plan-tree.md` §9–11, `docs/yandex-360-apps-map.md`
- `docs/ioainet-mcp.md` §11, `docs/ioainet-monitoring.md` §4.5

Состояние: репо `/root/ioainet_io`, main (последний коммит 4.6 — см. git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key `/root/ioainet_deploy_key`; старый хост offlinenet — `agent@172.20.0.1:2222` через `/run/secrets/ssh/id_ed25519_stratum` (только чтение). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, sanitized), ответ в `docs/sessions`.

Сделано 20.12 23:45–21.12 00:10 (не переделывать):
- Яндекс 360: +6 прав (admin: passport:business, ya360_data:read_reports → 23; security: cloud_api.data.organization_settings.{secure_domains,inactivity_timeout}.{read,write} → 17), сохранено и проверено. Получены OAuth-токены всех 11 приложений `ioainet_io_*` (включая новые права): `secrets/yandex_ioainet_app_tokens.json`, проверено `login.yandex.ru/info` 200 stratum@stratum.is. Старые MCP-токены (`secrets/yandex360_tokens.txt`) не менялись.
- Offlinenet: SMTP/WebDAV (`secrets/yandex_offlinenet_smtp.env`, `secrets/yandex_offlinenet_webdav.env`), 5 вторых MCP-токенов (`secrets/yandex_offlinenet_tokens.txt`), rclone (`secrets/yandex_offlinenet_rclone.conf`); дубликаты (/root/yandex-token, spiral-gateway, rclone access) не добавлялись.
- Файл владельца на рабочем столе обновлён: `Yandex доступы_внешних приложений.txt` (+бэкап `.bak-20261221.txt`), письмо `Hostkey_SMTP_тикет.txt` (готово к отправке владельцем). Карта `docs/yandex-360-apps-map.md` обновлена.
- Диск: 1 ТБ расширил сам владелец (не агент); проверено API: total 1 104 880 336 896 (~1.1 ТБ), занято 44.8 ГБ, свободно 1.06 ТБ — действий не требуется.
- Трекер: отдельное приложение создать нельзя — лимит приложений достигнут (в списке 11 ioainet_io_*, счётчик 18); права tracker:read/write доступны.
- autoheal→host-watchdog, 1MCP egress-allowlist (+DNS), HITL gate/CLI, VS Code шаг 1 (Portainer API отрезан), NPM Advanced проверка/дубли-защита — сделано в 4.5, см. `docs/sessions/2026-12-20-ioainet-45.md`.

Следующие шаги (по порядку):
1. Проверить плановую ротацию 1MCP после 21.12 04:10 MSK: `/var/lib/ioainet/mcp-token-status.json`, сессии, `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`, 1MCP (9 серверов+hitl), egress/hitl; при необходимости тестовый rotate.
2. Решения владельца (спросить/получить): Трекер — (а) добавить tracker:read/write в ioainet_io_admin, (б) удалить старое приложение и создать ioainet_io_tracker, (в) не нужно; пароль приложения `ioainet_smtp` (создать в браузере сейчас/позже); бот Телемоста в admin.yandex.ru/bot-platform (по «да»); ответ Hostkey по SMTP-тикету (файл на рабочем столе).
3. Продолжить глобальный план: VS Code staged (короткоживущий токен 1MCP + аудит gateway; Tier R — один из Kilo Code/Continue после аудита из `docs/registries/vscode-plugins.md`; Perplexity с лимитами; Tier W → HITL-очередь; карантинная память; red-team; auth внутри code-server; all-scope/all-tools не давать).
4. Закрыть долги: NPM мусорные строки БД (id 2, 6–10 `.err`) с бэкапом; HITL approver без sudo, WORM-аудит, requester-id, pinning схем upstream, лимит pending, red-team; egress DOCKER-USER для egress-proxy/egress-dns/relay (443/DNS; relay→172.21.0.1:8410); host-watchdog Kuma heartbeat/soak 24ч; ssh.socket warning.
5. Дождаться владельца: SMTP Hostkey (тикет отправлен?), GitHub social preview (вход в GitHub в Chrome/вручную), restic своё OAuth-приложение «backups» и решение о переносе restic-репо на Диск.
6. В конце: отчёт, обновить `docs/ioainet-plan-tree.md` §9–11 и docs/sessions, коммит+push; «Простыми словами» и «Без ИИ».

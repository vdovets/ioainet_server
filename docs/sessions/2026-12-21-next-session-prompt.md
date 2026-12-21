# Промт новой сессии ioainet (21.12.2026 ~09:20 MSK, состояние 5.4)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное), `docs/sessions/2026-12-21-ioainet-54.md`
- `docs/sessions/2026-12-21-ioainet-53.md`, `-52.md`, `-51.md`, `-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–18, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.4 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`); тоннель владельца — `ioainet-tunnel` (bat с `-L 13389` на ноутбуке `OneDrive\Desktop\ioainet_io\`). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат).

Сделано 21.12 09:07–09:20 (не переделывать):
- **1MCP-ротация 04:10 проверена, долг закрыт:** rotate Success 04:10:37, статус ok, backup `/opt/backups/mcp-token-20261221T011016Z`; следующая Thu 24.12 04:10 MSK; `ioainet-egress-allowlist-test.sh` OK — 9 серверов (context7 2, hitl 4, perplexity 4, sequential 1, admin 9, calendar 8, disk 8, mail 7, telemost 13), read-only вызовы прошли.
- **План 5.1 XRDP+XFCE — закрыт** (`scripts/ioainet-xrdp-setup.sh`, бэкап `/opt/backups/xrdp-20261221T061322Z`): xrdp 0.10.1 + xorgxrdp 0.10.2 + xfce4 4.20.1 + xfce4-terminal + dbus-x11 (+ тестовые xvfb/freerdp3-x11); `[Globals] port=tcp://127.0.0.1:3389`; слушает только 127.0.0.1:3389; ufw 3389 не открыт, внешний скан 3389 закрыт; пользователь `ioainet-desktop` UID 1001 (группы только ioainet-desktop,users; не sudo/docker; SSH не в AllowUsers; пароль залочен — владельцу `sudo passwd ioainet-desktop`); `.xsession` лимиты ulimit + `dbus-launch --exit-with-session startxfce4`; проверено: docker/sudo/секреты/`/srv/ioainet/volume` недоступны; туннель 13389→3389 получил RDP X.224-ответ (19 байт); временный `ioainet-rdptest` прошёл RDP-вход, Xorg :10 + xfce4-session + xfwm4, удалён. План 1.3.2 закрыт (bat с `-L 13389` на ноутбуке).
- **host-watchdog:** heartbeat #11 стабильно UP (09:07), soak DRY_RUN ещё идёт — авто-стоп 22.12 02:53 MSK, `result.json` пока нет (ожидаемо); долг открыт до проверки.
- **Hostkey SMTP:** на 09:20 порты 25/465/587/2525 всё ещё закрыты/timeout (ждём; не блокер).
- Ранее (5.3): host-watchdog heartbeat/алерт, HITL red-team 9/9 + multi-step, попытка MCP-токенов `ioainet_io_*` отклонена 403 (нет MCP-scopes, откат), agents-diet/links-check уже на старом хосте; (5.2) ioainet-tunnel/sshd Match; (5.1) restic OAuth refresh, HITL hardening, peer-мониторинг, egress healthcheck.

Следующие шаги:
1. Проверить soak 22.12 02:53 (`/var/lib/ioainet-host-watchdog-soak/result.json`) — закрыть/отметить долг; heartbeat #11 UP.
2. Владельцу: задать пароль `sudo passwd ioainet-desktop`, запустить bat на ноутбуке и проверить RDP `127.0.0.1:13389` (логин `ioainet-desktop`).
3. Hostkey SMTP: проверить порты; если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, привязать email к монитору #11; иначе не блокер.
4. Остаток B: Playwright/Serena; SSH-логин-уведомления (позже с ботом); VS Code staged (позже по решению владельца); Yandex 360 (лимит приложений/аватар/внешние чаты); Hostkey API IP ACL; почта/домены/DMARC; HITL residual (MCP-токены с MCP-правами, sudo агента); host-watchdog email-линк после SMTP.
5. Глобальный план: 5.2 Guacamole — позже/по потребности; 6.x school/spiral/counter/journal/ioainet.tech; 7.x VPN (T3 второе мнение Perplexity); 8.x финальный аудит.
6. В конце: отчёт `docs/sessions/2026-12-21-ioainet-55.md`, обновить `docs/ioainet-debts.md`, plan-tree §9–18, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ».

# Промт новой сессии ioainet (21.12.2026 ~09:48 MSK, состояние 5.7)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное; A + A2 вопросы без ответа), `docs/sessions/2026-12-21-ioainet-57.md`
- `docs/sessions/2026-12-21-ioainet-56.md`, `-55.md`, `-54.md`, `-53.md`, `-52.md`, `-51.md`, `-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–21, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.7 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`); тоннель владельца — `ioainet-tunnel` (bat на ноутбуке). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, arguments `{"query": "...", "intent": "quick"}`).

Сделано 21.12 09:39–09:48 (не переделывать):
- **План 6.3.1 — counter развёрнут внутренне:** `scripts/ioainet-counter-setup.sh`, бэкап `/opt/backups/counter-20261221T064648Z`; стек `counter` id=32 (Portainer) healthy: python:3.13-slim digest, `command: ["python","/app/counter.py"]`, read_only, cap_drop ALL, 0.5 CPU/512M/pids100, ioainet_net, без портов/NPM-маршрута; перенесены app/counter.py, update-geoip.sh, salt (sha совпал), консистентный backup counter.db (integrity ok, visits 787, total 62 = снимок старого), GeoIP (~867MB, вне restic); health ok/geo/city=true, stats total=62; таймер `ioainet-counter-geoip-update.timer` enabled/active (monthly, след. 01.01.2027); старый counter на old host не тронут. Остаётся DNS/NPM/ACL/SSO — позже с журналом `stratum.today` (вопрос в A2).
- **6.3.2:** portal `core.html`/`plan.html` обновлены и синхронизированы; links-check 114/0.
- Ранее: spiral-site этап 1 (стек 29, NPM host 17 HTTP, DNS ждёт владельца, TLS-скрипт готов); school.ioainet.io (стек 28, ACL 3, LE 14, host 16, снаружи 401/тоннель 200); 1MCP-ротация проверена; XRDP+XFCE (5.4) на 127.0.0.1:3389 (пароль залочен); host-watchdog soak до 22.12 02:53.

Следующие шаги:
1. Проверить soak 22.12 02:53 (`/var/lib/ioainet-host-watchdog-soak/result.json`); heartbeat #11 UP.
2. Если владелец сменил DNS `spiral.stratum.is` → `212.108.82.12`: `bash scripts/ioainet-spiral-tls-setup.sh` (LE, SSL, проверки HTTPS/HTTP→HTTPS); закрыть 6.2.1/6.2.2; старый сайт не удалять до проверки.
3. Владельцу: пароль `ioainet-desktop` + RDP-тест; ответы на A2 (restic app, HITL sudo/MCP-токены, school старый сайт/HSTS/CSP, VS Code staged, Hostkey IP ACL, school ACL, counter DNS/NPM/ACL сейчас или с журналом).
4. Hostkey SMTP: проверить порты 25/465/587/2525; если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, привязать email к монитору #11; иначе не блокер.
5. Остаток B: Playwright/Serena; SSH-логин-уведомления (позже с ботом); VS Code staged; Yandex 360 (лимит приложений/аватар/внешние чаты); Hostkey API IP ACL; почта/домены/DMARC; HITL residual; host-watchdog email-линк; school HSTS/CSP.
6. Глобальный план: 6.3.3 `ioainet.tech` — в самом конце; журнал `stratum.today` + Метрика — отдельный поздний этап (counter уже готов внутренне, старый работает); 7.x VPN (T3, имена без `vpn`, WireGuard/AmneziaWG/Xray, stop/go); 8.x финальный аудит; 5.2 Guacamole — позже/по потребности; 1.3.3 — по потребности.
7. В конце: отчёт `docs/sessions/2026-12-21-ioainet-58.md`, обновить `docs/ioainet-debts.md` (A/A2/B), plan-tree §9–21, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ»; вывести все долги и вопросы без ответа.

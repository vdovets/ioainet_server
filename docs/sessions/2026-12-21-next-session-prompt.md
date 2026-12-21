# Промт новой сессии ioainet (22.12.2026 ~02:40 MSK, состояние 5.8)

Продолжи ioainet. Сначала прочитай:
- `docs/ioainet-debts.md` (единый реестр долгов — главное; A + A2 вопросы без ответа), `docs/sessions/2026-12-22-ioainet-58.md`
- `docs/sessions/2026-12-21-ioainet-57.md`, `-56.md`, `-55.md`, `-54.md`, `-53.md`, `-52.md`, `-51.md`, `-50.md`, `-49.md`, `-48.md`, `-46.md`, `docs/sessions/2026-12-20-ioainet-45.md`
- `docs/ioainet-plan-tree.md` §9–22, `docs/ioainet-vpn-proposal.md`, `docs/ioainet-360-task-tracker-idea.md`, `docs/ioainet-hostkey-smtp-ticket.md`, `docs/ioainet-telemost-bot-scenarios.md`

Состояние: репо `/root/ioainet_io`, main (посл. коммит 5.8 — git log); VPS `212.108.82.12:2222` (`ioainet`, ключ `/root/ioainet_server_key`), push — deploy key; старый хост — `agent@172.20.0.1:2222` (ключ `/workspace/ops/ssh/id_ed25519_stratum`); ноутбук — SSH-тоннель 8411 (`var/laptop-ps.sh`, `var/laptop-pull.sh`, `var/laptop-push.sh`); тоннель владельца — `ioainet-tunnel` (bat на ноутбуке). Секреты не печатать/не коммитить; админ-операции — скриптами (бэкап→проверка→откат); T3 — второе мнение Perplexity (`mcp__gateway__mcp_call`, server `laptop`, tool `sensor_ask`, arguments `{"query":"...","intent":"quick"}`).

Сделано 22.12 02:32–02:50 (не переделывать):
- **Проверка долгов:** DNS `spiral.stratum.is` пока `82.23.177.216` (не переключён); SMTP 25/465/587/2525 закрыты; soak ещё идёт (result.json отсутствовал, stop-timer active, срок 02:53 MSK); untracked идея трекера 360 добавлена в git.
- **План 7.1 (VPN, подготовка без развёртывания):** T3 Perplexity `sensor_ask` — условный GO: чистый WireGuard из ядра на хосте, UDP high port (предложен 51821), не 443/8443, без 3x-ui/веб-админки и Docker, один peer + PresharedKey, сеть `10.77.0.0/30`, изоляция `DOCKER-USER`/nftables от Docker/private/localhost/SSH 2222, откат — stop/disable + восстановить nftables. Предложение `docs/ioainet-vpn-proposal.md`: имя `ow0`, `/etc/wireguard/ow0.conf`, без SNI/DNS; 443/NPM/Authelia и 2222 не трогать. Внешний baseline-скан `scripts/ioainet-external-scan.sh` (old host → новый VPS): открыты 2222/80/443; закрыты 81/9443/3389/8443/51821/25/465/587/2525; AAAA нет. 7.1.1/7.1.2 `[~]` ждут владельца; 7.1.3 `[x]`; 7.2 не начиналось.
- **Новые вопросы A2:** VPN (подтвердить `ow0`/UDP 51821/go, full vs split, публичный ключ устройства, OOB-консоль, мобильный UDP-тест); трекер задач (360 Календарь+бот vs Plane 33 tools; права админа/OAuth, орг 8682704 или отдельная, отдел на пилот); ранее — restic app, HITL sudo/MCP-токены, school старый сайт/HSTS/CSP, VS Code staged, Hostkey IP ACL, school ACL, counter DNS/NPM/ACL.
- Ранее: counter внутренне (стек 32, healthy, total=62, GeoIP-таймер, без портов/NPM); portal 6.3.2; spiral-site этап 1 (стек 29, host 17 HTTP, DNS ждёт); school (стек 28, ACL 3, LE 14, host 16, снаружи 401); 1MCP-ротация проверена; XRDP+XFCE (5.4).

Следующие шаги:
1. Проверить soak после 02:53 22.12 (`/var/lib/ioainet-host-watchdog-soak/result.json`); heartbeat #11 UP; при успехе — закрыть пункт host-watchdog (кроме email-линка).
2. Если владелец сменил DNS `spiral.stratum.is` → `212.108.82.12`: `bash scripts/ioainet-spiral-tls-setup.sh`; закрыть 6.2.1/6.2.2; старый сайт не удалять до проверки.
3. Если владелец дал VPN go/имя/порт/режим/ключ: развернуть 7.2 по `docs/ioainet-vpn-proposal.md` (WireGuard host, `ow0`, UDP 51821, stop/go, бэкап nftables/wg/sysctl, автостоп, внешний скан и тест из туннеля, откат); иначе — оставить подготовку и идти по B.
4. Hostkey SMTP: проверить порты 25/465/587/2525; если открыты — Kuma email-тест, SMTP AUTH `ioainet_smtp`, привязать email к монитору #11; иначе не блокер.
5. Остаток B: Playwright/Serena; SSH-логин-уведомления; VS Code staged; Yandex 360; Hostkey API IP ACL; почта/домены/DMARC; HITL residual; school HSTS/CSP; трекер задач (после ответа владельца; экспертный шлюз/T3 перед реализацией); 6.3.3 `ioainet.tech` — в самом конце; 8.x финальный аудит.
6. В конце: отчёт `docs/sessions/2026-12-22-ioainet-59.md`, обновить debts (A/A2/B), plan-tree §9–22, chronos, prompt, portal; коммит+push; «Простыми словами» и «Без ИИ»; вывести все долги и вопросы без ответа.

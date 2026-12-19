# reg.ru: сайты, DNS, почта и «обживание» ioainet

Статус на 19.12.2026: **владелец уже сделал:** открыт `info@ioainet.io`; `security@ioainet.io` —
псевдоним к `info@`; e-mail вебмастера/администратора сменён на `info@` по всей группе сайтов.
**Проверка DNS 19.12:** 14 A-записей добавлены (включая `dhs`; `agents` — резерв под идею, НЕ DSH) — **0 ошибок**; `_dmarc` и DKIM (`dkim._domainkey`) уже резолвятся; `billing-ping` оставлен. Осталось: DMARC `rua` (владелец), PAT, Hostkey, первые контейнеры. VPN-имена/порты — в долг; `vpn` не использовать. Для сравнения: выгрузки reg.ru от 19.12 (разобраны
без vision; `scripts/mhtml-text.mjs`). На сервере/в DNS агентом пока ничего не менялось.

## 1. Факты из выгрузок

### 1.1 Сайты хостинга server297 (7)

| Домен | Корень | IP (IPv4 + IPv6) | PHP | Примечание |
|---|---|---|---|---|
| `ioainet.com` | `/www/ioainet.com` | `31.31.197.48` + `2a00:f940:2:2:1:1:0:297` | 8.4.29 FastCGI (Apache) | SSL-сертификат на `ioainet.com`/`www`; редирект в выгрузке выключен; e-mail администратора был пуст; логи ежедневно |
| `ioainet.io` | `/www/ioainet.io` | те же | 8.4.29 | корневой домен/почта |
| `ioainet.ru` | `/www/ioainet.ru` | те же | 8.4.29 | заглушка/сайт |
| `ioainet.space` | `/www/ioainet.space` | те же | 8.4.29 | заглушка/сайт |
| `ioainet.store` | `/www/ioainet.store` | те же | 8.4.29 | заглушка/сайт |
| `ioainet.tech` | `/www/ioainet.tech` | те же | 8.4.29 | сайт+юр. страница — **в самом конце** |
| `ioainet.today` | `/www/ioainet.today` | те же | 8.4.29 | заглушка/сайт |

Все 7 — на shared hosting reg.ru; A/AAAA корня/сайтов **не менять**. Владелец сменил
e-mail администратора на `info@ioainet.io` по всей группе (это она и подтвердила).

### 1.2 DNS `ioainet.io` (выгрузка 19.12: 19 записей)

- NS `ns1/ns2.hosting.reg.ru`; SOA `server297.hosting.reg.ru`; MX `mx1.hosting.reg.ru` (10),
  `mx2.hosting.reg.ru` (20); TXT SPF `v=spf1 ip4:31.31.197.48 a mx include:_spf.hosting.reg.ru ~all`.
- A/AAAA: `@`, `www`, `ftp`, `mail`, `smtp`, `pop` → reg.ru (`31.31.197.48` /
  `2a00:f940:2:2:1:1:0:297`).
- `billing-ping` → `127.0.0.1` — **оставить** (решение владельца 19.12; скорее всего, служебный
  мониторинг/проверка простоя; на почту/SPF/DKIM/DMARC не влияет; в публичной зоне выглядит
  странно, но это не срочно; удалить можно позже по отдельному решению).
- В выгрузке 19.12 `_dmarc` и DKIM не было; **на момент проверки после сообщения владельца уже есть**: `_dmarc.ioainet.io` TXT `v=DMARC1; p=none; aspf=r; sp=none`; DKIM — `dkim._domainkey.ioainet.io` (TXT, `v=DKIM1; k=rsa; ...`); т.е. записи опубликованы (вероятно, владелец включил/сохранил).
- **DKIM/DMARC — это не одно и то же:** DKIM — подпись писем (TXT/CNAME с ключом, селектор
  выдаёт панель); DMARC — политика/отчётность (`_dmarc` TXT). «Сохранил в панели» ≠
  «опубликовано в DNS»: нужно, чтобы запись реально резолвилась. Пока: SPF/MX есть, DMARC
  нет; письма ходят, но политика не проверяется, а без DKIM часть писем может не проходить
  строгие проверки. Подробно — §2.2.

### 1.3 Nginx Proxy Manager (старый сервер, выгрузка 19.12)

- Только вкладка Proxy Hosts: **23 хоста**, ID `#1–#24`, **#16 отсутствует**; Redirection,
  Streams, 404, Access Lists, Certificates не выгружены.
- **#16:** по имеющимся данным неизвестно, что это был за хост — имени в выгрузке нет. ID
  автоинкрементный; вероятнее всего, хост удалён/не попал, но это **предположение**, не факт.
  Вспомнить можно по старой БД NPM (`/data/database.sqlite`), полному backup/логам/аудиту
  или API старого NPM; без этого не выдумываем.
- **Полную выгрузку сделать можно, но не всегда через UI:** в NPM нет гарантированного
  встроенного полного export во всех версиях (в вашей выгрузке только Proxy Hosts). Надёжно:
  снять `/data` volume (SQLite DB + nginx config + сертификаты) или API (`/api/nginx/proxy-hosts`,
  `/redirection-hosts`, `/streams`, `/dead-hosts`, `/access-lists`, `/certificates`); если в
  вашей версии есть Settings → Backup/Export — использовать его. **Backup содержит сертификаты/секреты — не коммитить,
  не пересылать в чат; хранить как секрет.** Если нужна только карта — достаточно имён/назначений.
- Старый admin `Stratum_admin` и его пароли/сессии **не переносим**; на новом NPM — свой
  администратор/2FA. Старые сайты/заглушки не трогаем до переключения.

## 2. Целевые записи `ioainet.io` — что добавить

CSV для копирования: [regru-dns-target.csv](regru-dns-target.csv); проверка:
`node scripts/regru-dns-check.mjs`.

### 2.1 A-записи → `212.108.82.12` (TTL 300)

**Владелец добавил 14 A-записей (19.12):** `agents`, `auth`, `beszel`, `code`, `core`, `git`,
`hooks`, `infra`, `logs`, `new-api`, `nginx`, `status`, `school`, **`dhs`**. Проверка DNS сейчас:
все 14 указывают на `212.108.82.12`, ошибок — 0.

| Имя | Назначение | Маршрут после DNS |
|---|---|---|
| `agents` | **резерв под идею владельца; НЕ DSH** | маршрут/сервис не назначать до решения |
| `auth` | Authelia | тоннель+SSO |
| `beszel` | Beszel | тоннель+SSO |
| `code` | code-server | тоннель+SSO |
| `core` | portal | тоннель+SSO |
| `git` | Forgejo | тоннель+SSO |
| `hooks` | ingress | публично по HMAC (позже) |
| `infra` | Portainer | тоннель+SSO |
| `logs` | Dozzle | тоннель+SSO |
| `new-api` | new-api | тоннель+SSO |
| `nginx` | NPM admin | тоннель+SSO (80/443 — сайты/вход) |
| `status` | Kuma | тоннель+SSO |
| `school` | school | NPM Access List (публично после деплоя) |
| `dhs` | **DSH web** | тоннель+SSO; **в зоне фактически `dhs`, проверить, не `dsh` ли** |

**Резерв/позже:** `counter` — A можно (без NPM-маршрута); `desktop` — A пока не добавлять
(XRDP только loopback/тоннель); **VPN-имена и порты — в долг**, активируем в конце работ по
стекам; **не использовать `vpn`/`vpn-*`** (РКН/блокировки) — имена придумаем позже; VPN DNS
не заводить. **Не добавлять:** `mcp`, `api`, `searxng`, `chronos`, `docs`, wildcard, AAAA
нового сервера (IPv6 пока не подтверждён).

### 2.2 Почтовые записи

- **DMARC — уже есть:** `_dmarc.ioainet.io` TXT `v=DMARC1; p=none; aspf=r; sp=none`; **не
  создавать второй**. Владелец добавит `rua`: отредактировать существующую TXT на
  `v=DMARC1; p=none; aspf=r; sp=none; rua=mailto:info@ioainet.io` (то же имя, одна запись).
  `p=none` — наблюдение, не блокировка. Проверить: `dig TXT _dmarc.ioainet.io`; через 1–2
  недели — `p=quarantine`/`reject` по отчётам.
- **DKIM — уже опубликован:** DNS находит TXT `dkim._domainkey.ioainet.io` (`v=DKIM1; k=rsa; ...`);
  селектор — `dkim`. Ничего добавлять не нужно; сверьте, что в панели reg.ru тот же ключ.
- **SPF/MX/NS/корень не менять:** SPF уже есть; IP нового сервера в SPF не добавлять, пока он
  не отправляет почту напрямую. `info@`/`security@` (псевдоним) на reg.ru — почта работает.
- **DMARC/DKIM — не одно и то же:** DKIM — подпись, DMARC — политика/отчёты. Сейчас уже есть
  SPF + DKIM + DMARC; «без подписи» почта не остаётся. `billing-ping` на подпись не влияет.

### 2.3 Что не менять

`@`, `www`, `ftp`, `mail`, `smtp`, `pop` A/AAAA → reg.ru; MX; NS; SOA; SPF; A/AAAA других
`ioainet.*` доменов; сайты/заглушки reg.ru; `ioainet.tech` — оставить до финала. `stratum.is` —
отдельная зона (icedns/Orangewebsite), `spiral.stratum.is` — переключение отдельно.

## 3. NPM: старые хосты → решение (контроль «что не забыть»)

| Старый хост | Назначение/куда | Новое решение |
|---|---|---|
| `agents.offlinenet.io` | DSH | `dhs.ioainet.io` — DSH (в зоне `dhs`); `agents` — резерв под идею |
| `ai-school.offlinenet.io` | school | `school.ioainet.io` |
| `ai.stratum.is` | stub | **остаётся на старом** |
| `api.stratum.is` | старый MCP | публичный `api` не заводим; MCP — внутренний 1MCP |
| `beszel.offlinenet.io` | Beszel | `beszel.ioainet.io` |
| `btc.offlinenet.io` | BTC | **не берём**; старый не трогаем |
| `code.offlinenet.io` | code-server | `code.ioainet.io` |
| `core.offlinenet.io` | portal | `core.ioainet.io` |
| `counter.offlinenet.io` | counter | `counter.ioainet.io` — позже/резерв |
| `docs.stratum.is` | старый публичный portal | публичный docs не переносим; портал `core` — тоннель/SSO |
| `hooks.offlinenet.io` | ingress | `hooks.ioainet.io` (публично HMAC) |
| `infra.offlinenet.io` | Portainer | `infra.ioainet.io` (тоннель+SSO) |
| `logs.offlinenet.io` | Dozzle | `logs.ioainet.io` (тоннель+SSO) |
| `mcp.offlinenet.io` | старый MCP | публичный `mcp` не заводим; внутренний 1MCP |
| `nginx.offlinenet.io` | NPM admin | `nginx.ioainet.io` (тоннель+SSO) |
| `one.stratum.is` | stub | **остаётся на старом** |
| `plane.offlinenet.io` | Plane | **не берём**; старый не трогаем |
| `searxng.offlinenet.io` | SearXNG | внутри (search-mcp); публичный не заводим |
| `spiral.stratum.is` | spiral-site | остаётся `spiral.stratum.is`; DNS в зоне `stratum.is` |
| `status.offlinenet.io` | Kuma | `status.ioainet.io` (тоннель+SSO) |
| `stratum.is`, `www` | stub | **остаётся на старом** |
| `stratumuniverse.com`, `www` | stub | **остаётся на старом** |
| `stratumworld.com`, `www` | stub | **остаётся на старом** |

Старые заглушки: `ai.stratum.is`, `one.stratum.is`, `stratum.is/www`,
`stratumuniverse.com/www`, `stratumworld.com/www`. `plane`/`btc` исключены; старые публичные
`mcp`/`api`/`docs` не переносим. **#16** — см. §1.3; полная выгрузка NPM возможна.

## 4. Что осталось сделать владельцу (коротко)

1. **DMARC `rua`:** отредактировать существующую TXT `_dmarc.ioainet.io` →
   `v=DMARC1; p=none; aspf=r; sp=none; rua=mailto:info@ioainet.io`; второй записи не создавать.
2. **VPN:** пока ничего не добавлять; имена/порты/SNI — в долг (в конец работ по стекам);
   не использовать `vpn`/`vpn-*` (РКН/блокировки).
3. **GitHub PAT:** ссылка/права — [github-ioainet.md](github-ioainet.md); положить в
   `/root/.config/ioainet/github_pat` (600) через терминал; после — запустить
   `scripts/github-repo-setup.mjs`.
4. **Hostkey:** добавить публичный ключ из [ioainet-hostkey.md](ioainet-hostkey.md) и сообщить,
   что сервер готов; после этого — первые `portainer` + `nginx` (NPM).
5. **NPM:** полная выгрузка — `/data` volume/API/UI Backup (если есть); не коммитить
   сертификаты/секреты; #16 — имени нет, проверить по старой БД/бэкапу.
6. Проверка DNS: `node scripts/regru-dns-check.mjs` (сейчас 0 ошибок; после rua/изменений —
   повторить). `billing-ping` не ошибка; `dhs` — фактическое имя, проверить `dsh`; `agents` —
   резерв под идею.

## 5. Не забыть

- Сайты/почта/MX/SPF — на reg.ru; старые заглушки — на старом сервере; `spiral.stratum.is` —
  отдельная зона; `ioainet.tech` — финал.
- CAA — не добавлять сейчас (риск сломать выпуск сертификатов); TTL новых записей на стройку
  300, позже 1800/3600; AAAA нового сервера — только после подтверждения IPv6.
- NPM #16 и другие вкладки — по возможности выгрузить/уточнить; без них не выдумываем.
- Безопасность: 2FA на reg.ru; новые секреты/учётки; `security@` — псевдоним; письма/алерты
  проверить; `info@` не использовать как личный пароль-менеджер.
- **Почта сейчас:** DMARC и DKIM уже резолвятся; `billing-ping` на подпись не влияет — почта
  не «без подписи» из-за него.

# reg.ru: сайты, DNS, почта и «обживание» ioainet

Статус на 19.12.2026: **владелец уже сделал:** открыт `info@ioainet.io`; `security@ioainet.io` —
псевдоним к `info@`; e-mail вебмастера/администратора сменён на `info@` по всей группе сайтов.
**Проверка DNS 19.12:** `_dmarc.ioainet.io` и DKIM уже резолвятся (DMARC `v=DMARC1; p=none; aspf=r; sp=none`; DKIM найден по селектору `dkim` — `dkim._domainkey.ioainet.io`), т.е. **почта уже с подписью/политикой**; **A-записи новых 13 сервисов ещё не добавлены** (13 FAIL в проверке). Осталось: A-записи, при желании `rua` в DMARC, полная выгрузка NPM. Для сравнения: выгрузки reg.ru от 19.12 (разобраны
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

**Добавить сейчас (13):** `agents`, `auth`, `beszel`, `code`, `core`, `git`, `hooks`, `infra`,
`logs`, `new-api`, `nginx`, `status`, `school`.

| Имя | Назначение | Маршрут после DNS |
|---|---|---|
| `agents` | DSH web | тоннель+SSO |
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

**Резерв/позже (без NPM-маршрута):** `counter` (счётчик/журнал), `vpn-a` (WireGuard/AmneziaWG),
`vpn-b` (Xray/3x-ui + REALITY) — A→`212.108.82.12` можно завести сейчас; VPN-порты **не
открывать**; `vpn-a`/`vpn-b` — рабочие имена, можно заменить. `desktop` — **A пока не
добавлять** (XRDP только loopback/тоннель); `desktop.ioainet.io` — резерв под Guacamole позже.
**Не добавлять:** `mcp`, `api`, `searxng` (внутренние), `chronos` (страница портала),
`docs` (публичный docs не в плане), wildcard, AAAA нового сервера (IPv6 пока не подтверждён).

### 2.2 Почтовые записи

- **DMARC — уже есть:** `_dmarc.ioainet.io` TXT `v=DMARC1; p=none; aspf=r; sp=none`; **не создавать второй**. `p=none` — наблюдение, не блокировка. По желанию можно добавить `rua=mailto:info@ioainet.io` в это же значение (чтобы получать отчёты на info@), но это не обязательно; через 1–2 недели — `p=quarantine`/`reject` по отчётам.
- **DKIM — уже опубликован:** DNS находит TXT `dkim._domainkey.ioainet.io` (`v=DKIM1; k=rsa; ...`); селектор — `dkim` (проверка скрипта). Значит «сохранено в панели» уже дошло до DNS; **ничего добавлять не нужно**. Сверьте, что в панели reg.ru включён тот же ключ; при изменении ключа в панели запись нужно обновить.
- **SPF/MX/NS/корень не менять:** SPF уже есть; IP нового сервера в SPF не добавлять, пока он
  не отправляет почту напрямую. `info@`/`security@` (псевдоним) на reg.ru — почта работает;
  переход на Яндекс 360 — отдельное решение (не сейчас).
- **Важно:** DMARC без DKIM частично бесполезен; DKIM без DMARC работает как подпись, но
  политика/отчёты не проверяются. Сейчас уже есть все три: SPF (есть) + DKIM (опубликован,
  селектор `dkim`) + DMARC (опубликован). Почта на reg.ru при этом остаётся.

### 2.3 Что не менять

`@`, `www`, `ftp`, `mail`, `smtp`, `pop` A/AAAA → reg.ru; MX; NS; SOA; SPF; A/AAAA других
`ioainet.*` доменов; сайты/заглушки reg.ru; `ioainet.tech` — оставить до финала. `stratum.is` —
отдельная зона (icedns/Orangewebsite), `spiral.stratum.is` — переключение отдельно.

## 3. NPM: старые хосты → решение (контроль «что не забыть»)

| Старый хост | Назначение/куда | Новое решение |
|---|---|---|
| `agents.offlinenet.io` | DSH | `agents.ioainet.io` — DSH |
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

1. Добавить A-записи из §2.1 (13 имён) и, если ок, резерв `counter`/`vpn-a`/`vpn-b` (TTL 300;
   без NPM-маршрута для резерва).
2. DMARC/DKIM уже есть (проверено); при желании добавить `rua=mailto:info@ioainet.io` в DMARC.
3. `billing-ping` оставить; `info@`/`security@` готовы; вебмастер сменён — подтверждено.
4. После A-записей: через 5–10 мин `node scripts/regru-dns-check.mjs` (ожидаемо: A/DMARC OK;
   DKIM найден; `billing-ping` не ошибка; резервы могут быть пустыми).
6. **Полная выгрузка NPM:** если нужна — `/data` volume или API (или UI Export/Backup, если
   есть в вашей версии); не коммитить сертификаты/секреты; прислать/положить в защищённое место.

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

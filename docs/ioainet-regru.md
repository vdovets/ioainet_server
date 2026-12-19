# reg.ru: сайты, DNS, почта и «обживание» ioainet

Источник: выгрузки reg.ru от 19.12.2026 (без vision; извлечено `scripts/mhtml-text.mjs`):
`Список сайтов хостинга server297.hosting.reg.ru_1500.mhtml`,
`список лоступных настроек сайта server297.hosting.reg.ru_1500.mhtml`,
`var_domain.record.csv`, `Nginx Proxy Manager.mhtml`. Сырые выгрузки — только у владельца;
в репозитории — эта сводка и план. **На reg.ru пока ничего не менялось** — нужны доступы/подтверждение.

## 1. Что сейчас есть на reg.ru (факты из выгрузок)

### 1.1 Сайты хостинга server297 (7)

| Домен | Корень | IP (IPv4 + IPv6) | PHP | Примечание |
|---|---|---|---|---|
| `ioainet.com` | `/www/ioainet.com` | `31.31.197.48` + `2a00:f940:2:2:1:1:0:297` | 8.4.29 FastCGI (Apache) | SSL-сертификат в выгрузке: `ioainet.com (ioainet.com www.ioainet.com)`; редирект выключен; e-mail администратора пуст; логи ежедневно |
| `ioainet.io` | `/www/ioainet.io` | те же | 8.4.29 | корневой домен проекта/почты |
| `ioainet.ru` | `/www/ioainet.ru` | те же | 8.4.29 | заглушка/сайт |
| `ioainet.space` | `/www/ioainet.space` | те же | 8.4.29 | заглушка/сайт |
| `ioainet.store` | `/www/ioainet.store` | те же | 8.4.29 | заглушка/сайт |
| `ioainet.tech` | `/www/ioainet.tech` | те же | 8.4.29 | по плану — сайт+юр. страница **в самом конце** |
| `ioainet.today` | `/www/ioainet.today` | те же | 8.4.29 | заглушка/сайт |

- Все 7 — **на reg.ru shared hosting** (server297), IP `31.31.197.48` / IPv6 `2a00:f940:2:2:1:1:0:297`.
- В настройках сайта `ioainet.com`: SSL — сертификат на `ioainet.com`/`www.ioainet.com`; HSTS/редирект HTTP→HTTPS в выгрузке не подтверждены (поля пустые/не видны); «Редирект домена» — «не включен»; e-mail администратора не заполнен; журналы — ежедневно.
- **Не меняем сейчас:** эти сайты остаются на reg.ru (заглушки/хостинг), иначе сломаем почту/старые страницы. Перенос/замена — отдельные решения (сайт `ioainet.tech` — финал; перенос журнала — после всего).
- Для остальных 6 сайтов настройки (SSL/HSTS/redirect/email) в выгрузке не раскрыты — проверить в панели при обходе; по возможности включить HTTPS/редирект и e-mail администратора `info@ioainet.io` для всех.

### 1.2 DNS `ioainet.io` (выгрузка `var_domain.record.csv`, 19 записей + шапка)

- NS: `ns1.hosting.reg.ru`, `ns2.hosting.reg.ru`; SOA `support.reg.ru` / `server297.hosting.reg.ru`.
- A (3600): `@`, `www`, `ftp`, `mail`, `smtp`, `pop` → `31.31.197.48`; `billing-ping` → `127.0.0.1` (**шум, рекомендуем удалить**).
- AAAA (3600): `@`, `www`, `ftp`, `mail`, `smtp`, `pop` → `2a00:f940:2:2:1:1:0:297` (IPv6 reg.ru hosting).
- MX: `mx1.hosting.reg.ru` (10), `mx2.hosting.reg.ru` (20) — почта reg.ru.
- TXT SPF: `v=spf1 ip4:31.31.197.48 a mx include:_spf.hosting.reg.ru ~all`.
- **DKIM и DMARC в выгрузке отсутствуют** (проверено: `_dmarc.ioainet.io` не резолвится; `_domainkey` не найден). Нужно включить DKIM в почтовом разделе reg.ru (селектор/значение взять из панели, не выдумывать) и добавить DMARC (см. ниже).
- NS/почтовые A/AAAA/MX/SPF **не трогаем** без отдельного решения; все сервисные A-записи — отдельные имена на новый IP.

### 1.3 Nginx Proxy Manager (старый сервер, выгрузка 19.12)

- Выгрузка — только вкладка **Proxy Hosts**: **23 хоста**, ID `#1–#24`, **#16 отсутствует** (удалён/не попал в выгрузку — проверить в старом NPM).
- Остальные вкладки (Redirection Hosts, Streams, 404 Hosts, Access Lists, Certificates) **не выгружены** — если нужно переносить всё, выгрузить отдельно; пока считаем, что старые сайты/заглушки остаются на старом сервере.
- Админ старого NPM — `Stratum_admin`; **не переиспользуем** учётку/сессии/сертификаты, на новом NPM свой администратор/2FA.
- Все хосты старые (`*.offlinenet.io`, `*.stratum.is`); это **не целевая карта ioainet**, а контроль «что не забыть».

| Старый хост (NPM) | Назначение/куда | Новое решение |
|---|---|---|
| `agents.offlinenet.io` | DSH web `dsh:3080` | `agents.ioainet.io` — DSH (тоннель+SSO) |
| `ai-school.offlinenet.io` | `school:80`, Access List | `school.ioainet.io` — school (NPM Access List) |
| `ai.stratum.is` | `stub:80` | **заглушка остаётся на старом сервере**; не переносим сейчас |
| `api.stratum.is` | `stratum-mcp:8090` | старый MCP; новый `ioainet-mcp` — внутри 1MCP, **публичный `api` не заводим** |
| `beszel.offlinenet.io` | Beszel | `beszel.ioainet.io` (тоннель+SSO) |
| `btc.offlinenet.io` | BTC-дашборд | **не берём** (BTC исключён); старый остаётся на старом |
| `code.offlinenet.io` | code-server | `code.ioainet.io` (тоннель+SSO) |
| `core.offlinenet.io` | portal | `core.ioainet.io` (тоннель+SSO) |
| `counter.offlinenet.io` | counter | `counter.ioainet.io` — позже (этап 2/журнал) |
| `docs.stratum.is` | старый portal (публичный) | новый портал `core.ioainet.io` — админ/тоннель; публичный docs не переносим без решения; старый не трогаем |
| `hooks.offlinenet.io` | ingress `ingress:8099` | `hooks.ioainet.io` (публично по HMAC) |
| `infra.offlinenet.io` | Portainer `https://portainer:9443` | `infra.ioainet.io` (тоннель+SSO) |
| `logs.offlinenet.io` | Dozzle | `logs.ioainet.io` (тоннель+SSO) |
| `mcp.offlinenet.io` | старый MCP `stratum-mcp:8090` | новый 1MCP — **только внутри**; публичный `mcp` не заводим |
| `nginx.offlinenet.io` | NPM admin `npm:81` | `nginx.ioainet.io` (тоннель+SSO) |
| `one.stratum.is` | `stub:80` | **заглушка остаётся на старом** |
| `plane.offlinenet.io` | Plane | **не берём** (Plane исключён); старый не трогаем |
| `searxng.offlinenet.io` | SearXNG | SearXNG — внутри (search-mcp); публичный `searxng` не заводим (UI только внутри/тоннель при необходимости) |
| `spiral.stratum.is` | spiral-site | **`spiral.stratum.is`** — сайт на новом сервере, DNS A менять в зоне `stratum.is` (не reg.ru; icedns/Orangewebsite) при переключении |
| `status.offlinenet.io` | Kuma | `status.ioainet.io` (тоннель+SSO) |
| `stratum.is`, `www.stratum.is` | `stub:80` | **заглушка остаётся на старом** |
| `stratumuniverse.com`, `www` | `stub:80` | **заглушка остаётся на старом** |
| `stratumworld.com`, `www` | `stub:80` | **заглушка остаётся на старом** |

Итог: **не забыты и остаются на старом:** `ai.stratum.is`, `one.stratum.is`, `stratum.is/www`, `stratumuniverse.com/www`, `stratumworld.com/www` (заглушки), `btc`/`plane` (исключены), `docs.stratum.is`/`api.stratum.is`/`mcp.offlinenet.io` (старые публичные MCP/доки — не переносим; решения позже). Новые сервисы — по целевому списку ioainet.

## 2. Целевые A-записи `ioainet.io` → `212.108.82.12`

TTL на стройку — **300**, после стабилизации 1800/3600. AAAA нового сервера не добавляем, пока провайдер не подтвердит IPv6. Без wildcard. Табличный CSV — [regru-dns-target.csv](regru-dns-target.csv); проверка — `node scripts/regru-dns-check.mjs`.

| Имя | Назначение | Доступ/маршрут | Когда |
|---|---|---|---|
| `agents.ioainet.io` | DSH web | тоннель+SSO | сейчас |
| `core.ioainet.io` | portal | тоннель+SSO | сейчас |
| `code.ioainet.io` | code-server (Kilo Code/Continue) | тоннель+SSO | сейчас |
| `status.ioainet.io` | Kuma | тоннель+SSO | сейчас |
| `logs.ioainet.io` | Dozzle | тоннель+SSO | сейчас |
| `nginx.ioainet.io` | NPM admin | тоннель+SSO | сейчас |
| `auth.ioainet.io` | Authelia | тоннель+SSO | сейчас |
| `infra.ioainet.io` | Portainer | тоннель+SSO | сейчас |
| `beszel.ioainet.io` | Beszel | тоннель+SSO | сейчас |
| `git.ioainet.io` | Forgejo (локальный Git) | тоннель+SSO | сейчас/этап 2 |
| `new-api.ioainet.io` | new-api (шлюз LLM) | тоннель+SSO | этап 2 |
| `hooks.ioainet.io` | ingress | публично, только HMAC-ключ | этап 2 |
| `school.ioainet.io` | school | NPM Access List (HTTPS) | этап 2 |
| `counter.ioainet.io` | счётчик/журнал | без маршрута до деплоя; позже | резерв/этап 2 |
| `desktop.ioainet.io` | будущий remote desktop/Guacamole | только тоннель; без маршрута до решения | резерв |
| `vpn.ioainet.io` | резерв под VPN | панель VPN **никогда не публиковать**; без маршрута | резерв, после решения |

**Не добавлять сейчас:** `mcp`, `api`, `searxng`, `chronos` (это внутренние/страница портала), `docs` (публичный docs не в плане), `www.core` и т.п. `counter`/`desktop`/`vpn` — по решению; `desktop`/`vpn` в старом DNS были «резерв без маршрута».

**Почта/защита:**
- `MX mx1/mx2.hosting.reg.ru` — **оставить** (почта reg.ru; `info@`/`security@` открываем здесь же).
- SPF — **оставить**; `ip4:212.108.82.12` добавлять только если сервер будет отправлять почту напрямую/через relay, иначе не трогать.
- **DMARC добавить:** `_dmarc.ioainet.io` TXT `v=DMARC1; p=none; rua=mailto:info@ioainet.io; fo=1` (TTL 300; режим наблюдения; позже `p=quarantine`/`reject` после проверки). `security@` можно указать в `ruf`/контактах, но на старте достаточно `rua=info@`.
- **DKIM:** включить в панели reg.ru (почта/домен); опубликовать селектор/значение, которое покажет панель; не выдумывать; в CSV-выгрузке DKIM нет.
- CAA — не добавлять сейчас (можно сломать выпуск сертификатов на reg.ru; проверить, какой CA используют сайты; позже при необходимости `issue "letsencrypt.org"` и/или CA reg.ru).
- `billing-ping.ioainet.io → 127.0.0.1` — **удалить** (шум; в публичной зоне не нужен).
- `@`, `www`, `ftp`, `mail`, `smtp`, `pop` A/AAAA → reg.ru — **не менять**; сайты/почта остаются на reg.ru.

**Другие домены:** `ioainet.com`, `ioainet.ru`, `ioainet.space`, `ioainet.store`, `ioainet.tech`, `ioainet.today` — сейчас A→`31.31.197.48` (reg.ru hosting), оставляем; **сайты-заглушки не переносим сейчас**. `ioainet.tech` — сайт+юр. страница в финале (хостинг reg.ru; если позже решим переносить — отдельно A→новый IP). `stratum.is` — отдельная зона (не reg.ru; см. старую DNS-карту), A для `spiral` менять там при переключении.

## 3. Пошаговая инструкция в панели reg.ru (сделать владельцу; можно частями)

> Сначала сделай экспорт/скриншот текущей зоны DNS `ioainet.io` (на случай отката). Все изменения — только в зоне `ioainet.io`, кроме п.2 (почта/вебмастер).

1. **Почта (хостинг server297 → «Почта»):**
   - создать ящик `info@ioainet.io` (сильный пароль, 2FA на reg.ru);
   - создать ящик `security@ioainet.io` (сильный пароль; отдельно от `info@`);
   - проверить вход/отправку-получение (письмо с внешнего ящика на оба; ответ);
   - **не менять MX/SPF**; включить DKIM, если есть переключатель; добавить DMARC (п.4).
2. **Вебмастер/контакты:**
   - «Сайты» → каждый ioainet.* сайт (минимум `ioainet.io`, `ioainet.tech`) → «E-Mail администратора» → `info@ioainet.io`; сохранить;
   - в настройках аккаунта/хостинга reg.ru — контактный e-mail/уведомления → `info@ioainet.io`; для безопасности/abuse (где есть) → `security@ioainet.io`;
   - в контактах доменов (WHOIS admin/tech, если доступно) — `info@ioainet.io`; security — `security@ioainet.io`; подтвердить письма;
   - проверить, что `info@`/`security@` реально принимают почту (не алиасы в никуда).
3. **DNS `ioainet.io` («Управление DNS»):**
   - добавить A-записи из таблицы §2 на `212.108.82.12`, TTL 300 (сейчас — `agents`, `auth`, `beszel`, `code`, `core`, `git`, `hooks`, `infra`, `logs`, `new-api`, `nginx`, `status`, `school`; `counter`/`desktop`/`vpn` — по решению/позже);
   - удалить `billing-ping` (A 127.0.0.1);
   - добавить `_dmarc.ioainet.io` TXT `v=DMARC1; p=none; rua=mailto:info@ioainet.io; fo=1`;
   - DKIM — по значению из почтового раздела reg.ru;
   - **не трогать**: A/AAAA `@`, `www`, `ftp`, `mail`, `smtp`, `pop`; MX; NS; SOA; SPF; A/AAAA других ioainet.* доменов.
4. **Проверка:** через 5–10 мин (TTL 300) — `node scripts/regru-dns-check.mjs`; должно быть `OK` по A/MX/SPF/DMARC, `billing-ping` — пусто; опциональные `counter`/`desktop`/`vpn` могут быть пустыми. Если DMARC/DKIM ещё не готовы — скрипт покажет FAIL по DMARC, это ожидаемо до добавления.
5. **После стабилизации:** TTL новых записей можно поднять до 1800/3600; DMARC через 1–2 недели наблюдения — `p=quarantine`/`reject` (по отчётам).
6. **NPM:** на новом сервере создать свои Proxy Hosts с этими именами и сертификатами Let's Encrypt (HTTP-01 через 80/443); админ-хосты — Access List «Tunnel only» + Authelia; `school` — NPM Access List; `hooks` — публично по HMAC; `mcp`/`api`/`searxng` — **не публиковать**; старые учётки/секреты не переносить.
7. **Не забыть:** `school` A→новый IP можно завести сразу, но сам сайт переключать после переноса; `spiral.stratum.is` — отдельная зона; старые заглушки и сайты reg.ru не трогаем; `ioainet.tech` — финал.

## 4. Что осталось уточнить/сделать

- **NPM #16** и другие вкладки (redirection/streams/404/access/certs) — если это важно для миграции, выгрузить/проверить в старом NPM; в текущей выгрузке их нет.
- **DKIM-селектор/значение** — взять из панели reg.ru после включения; пока не выдумываем.
- **IPv6 нового сервера** — если появится, добавить AAAA только на сервисные имена (не корень/почту, пока сайты/почта на reg.ru).
- **CAA** — не добавлять до проверки CA сайтов/нового сервера.
- **`info@`/`security@`** — подтвердить, что оба ящика созданы и доступны (это делает владелец в панели; агент не имеет доступа к reg.ru).
- **Существующие SSL/HSTS/redirect** на 7 сайтах — проверить в панели; включить HTTPS/редирект, где безопасно; e-mail администратора → `info@ioainet.io`.

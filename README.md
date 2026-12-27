<div align="center">

<img src="assets/stratum/branding/icon-192.png" width="96" alt="ioainet / Stratum">

# ioainet_server

**Новый инфраструктурный сервер проекта Stratum — готовимся к переезду.**

[![status](https://img.shields.io/badge/status-подготовка-2f6fed)](docs/clone-plan-ioainet.md)
[![server](https://img.shields.io/badge/server-212.108.82.12-0b7285)](docs/ioainet-regru.md)
[![stack](https://img.shields.io/badge/stack-Docker-2496ed)](docs/ioainet-stacks.md)
[![DSH](https://img.shields.io/badge/DSH-0.3.0--rc.4-6f42c1)](docs/ioainet-software-choices.md)
[![docs](https://img.shields.io/badge/docs-guides-2f6fed)](docs/second-opinion/analysis.md)

<img src="assets/stratum/branding/github-social-preview-1280x640.png" alt="ioainet_server — новый инфраструктурный сервер проекта Stratum" width="100%">

<sub>Обложка и пиктограммы — из проекта Stratum (см. <code>assets/stratum/</code>)</sub>

</div>

---

## Что это

Рабочий репозиторий для переноса и клонирования инфраструктуры `offlinenet.io` на новый
самостоятельный сервер **ioainet**. Проект — новый инфраструктурный сервер проекта
Stratum; старый контур и его данные остаются нетронутыми до переключения.

| Параметр | Новый сервер (цель) |
|---|---|
| Домен | `ioainet.io` (плюс `ioainet.tech` — сайт/юр. страница в финале); **DSH — `dsh.ioainet.io`**, `agents` — резерв под идею |
| IP | `212.108.82.12` |
| Железо | 8 vCPU / 32 GB RAM / 240 GB NVMe |
| Репозиторий | `vdovets/ioainet_server` |
| Почта | `@ioainet.io` на хостинге reg.ru; `info@ioainet.io` (вебмастер), `security@ioainet.io`; алерты — `ioainet_alert@stratum.is` |
| DSH / `agents` | **DSH — `dsh.ioainet.io`** (в зоне `dsh`); **`agents.ioainet.io` — резерв под идею владельца, НЕ DSH** |
| Админ-доступ | только SSH-reverse тоннель + Authelia 2FA; SSH пока ключ-only; владелец управляет через Portainer/UI, агент — API/UI |
| Статус | **подготовка**: на сервере ничего не развёрнуто; GitHub настроен; ждём доступ Hostkey |

## Пиктограммы и обложки Stratum

Все иконки/обложки/лого и SVG-пиктограммы портала скопированы из Stratum в
[`assets/stratum/`](assets/stratum/):

| | | | |
|---|---|---|---|
| <img src="assets/stratum/portal/infra.svg" width="64" alt="infra"> | <img src="assets/stratum/portal/one.svg" width="64" alt="one"> | <img src="assets/stratum/portal/agent.svg" width="64" alt="agent"> | <img src="assets/stratum/portal/spiral.svg" width="64" alt="spiral"> |
| `infra` | `one` | `agent` | `spiral` |
| <img src="assets/stratum/portal/coordination.svg" width="64" alt="coordination"> | <img src="assets/stratum/portal/loop.svg" width="64" alt="loop"> | <img src="assets/stratum/portal/bot-flow.svg" width="64" alt="bot-flow"> | <img src="assets/stratum/branding/icon-512.png" width="64" alt="icon"> |
| `coordination` | `loop` | `bot-flow` | `icon-512` |

В [`assets/stratum/branding/`](assets/stratum/branding/) — `logo.svg`, PWA/favicon-иконки,
`github-avatar-512.png`, `github-social-preview-1280x640.png`, `cover-owner-1280x640.png`,
`cover-agent-1280x640.png`, `og-image.png`, `social-preview.png`. Их же можно использовать
на новом портале `core.ioainet.io`.

## Что лежит здесь

### План, архитектура, безопасность

| Путь | Что это |
|---|---|
| [docs/ioainet-plan-tree.md](docs/ioainet-plan-tree.md) | **рабочее дерево плана: блок → подблок → шаги**, статусы `[x]/[ ]/[~]`, прогресс после каждого шага; `core.ioainet.io` — сразу после NPM |
| [docs/clone-plan-ioainet.md](docs/clone-plan-ioainet.md) | пошаговый план строительства сервера `ioainet.io` с нуля (детальное дерево — выше) |
| [docs/ioainet-stacks.md](docs/ioainet-stacks.md) | все стеки старого контура и **единая целевая карта ioainet (всё сразу)**, этапы, входы/выходы, правила |
| [docs/ioainet-decisions.md](docs/ioainet-decisions.md) | решения владельца 19.12.2026 (включая 2-е мнение 01/09/10, Вики, Хронос, DNS/reg.ru, desktop/VPN) |
| [docs/ioainet-security-access.md](docs/ioainet-security-access.md) | карта доступа (уровни A–F, ACL, тоннель, 2FA/Authelia, файл-комбайн) и карта безопасности сервера |
| [docs/ioainet-desktop-vpn.md](docs/ioainet-desktop-vpn.md) | desktop и VPN — **утверждено 19.12**: XRDP сейчас (тоннель), Guacamole позже; VPN-стеки (WireGuard/AmneziaWG и Xray/3x-ui) — **в долг**, имена/порты позже (не `vpn`); исследование 443/REALITY; 2-е мнение 11 |
| [docs/ioainet-operations-rules.md](docs/ioainet-operations-rules.md) | **правила ведения стеков/контейнеров/сервера**: владелец — через Portainer/UI, агент — API/UI, терминал только break-glass; комментарии, pinned digest, откат, HITL |
| [docs/ioainet-hostkey.md](docs/ioainet-hostkey.md) | Hostkey/доступ к серверу: публичный SSH-ключ, что добавить в панель, первые `portainer`+`nginx` |
| [docs/ioainet-software-choices.md](docs/ioainet-software-choices.md) | оптимальный софт: DSH `0.3.0-rc.4`, Authelia 4.39.28, упаковка Serena/Playwright/Sequential Thinking, файл-комбайн, GitHub-ключи |
| [docs/ioainet-regru.md](docs/ioainet-regru.md) | reg.ru: 7 сайтов, DNS `ioainet.io`, NPM-выгрузка (23 хоста + заглушки), почта `info@`/`security@`, вебмастер, пошаговая инструкция |
| [docs/regru-dns-target.csv](docs/regru-dns-target.csv) | целевые DNS-записи `ioainet.io` для копирования в панель reg.ru |
| [docs/github-ioainet.md](docs/github-ioainet.md) | ключи GitHub: deploy key (публичная часть), fine-grained PAT, что я настрою после ключей |
| [docs/architecture-ioainet.svg](docs/architecture-ioainet.svg) + [docs/architecture-ioainet.md](docs/architecture-ioainet.md) | целевая блок-схема ioainet (SVG + Mermaid) |
| [docs/offlinenet-map.md](docs/offlinenet-map.md) | полная карта `offlinenet.io` на 19.12.2026 |
| [docs/architecture.svg](docs/architecture.svg) + [docs/architecture.md](docs/architecture.md) | схема старого контура |
| [docs/recommendations.md](docs/recommendations.md) | что забыли/что советуем учесть при клоне |
| [docs/ioainet-idea-session.md](docs/ioainet-idea-session.md) | разбор вложенной сессии-задумки (идеи и кандидаты) |

### MCP, плагины, второе мнение, портал

| Путь | Что это |
|---|---|
| [docs/ioainet-mcp.md](docs/ioainet-mcp.md) | MCP-прокси (1MCP Agent), что своё отбрасываем, профили и безопасность MCP |
| [docs/registries/README.md](docs/registries/README.md) | 3 реестра плагинов и 12 правил аудита: [VS Code](docs/registries/vscode-plugins.md), [DSH](docs/registries/dsh-plugins.md), [наши](docs/registries/our-dsh.md) + `our-scripts-full.md` (384), `our-rules-full.md` (30) |
| [docs/second-opinion/map.md](docs/second-opinion/map.md) | карта второго мнения Perplexity: **12 запросов получены** (01–11, включая 04a/04b), запросы/ответы, `verified:false`; 02–08 утверждены 19.12 |
| [docs/second-opinion/analysis.md](docs/second-opinion/analysis.md) | моё мнение по всем блокам 01–10: согласен / берём / учитываем / спорно; 01/09/10 утверждены |
| [docs/ioainet-chronos.md](docs/ioainet-chronos.md) | «Хронос»: `chronos` + 3 приватных календаря (DSH · сессии, VS Code · работа, Сервер · жизнь) — **утверждён 19.12**, «пишем код»; видны в Яндекс Календаре/iOS (CalDAV) |
| [docs/ioainet-wiki.md](docs/ioainet-wiki.md) | Яндекс Вики как вторичный глоссарий/«где что лежит»: Git→Вики, без секретов |
| [docs/portal-rules.md](docs/portal-rules.md) | правила ведения проекта на портале `core.ioainet.io`: реестр, меню-дерево, версии/хеши, `/versions.html`, антидубли |
| [docs/portal/README.md](docs/portal/README.md) | устройство сборки портала ioainet: `registry.json`, Node-сборщик, page-hash, `/versions.html`, тесты, теги `portal-v*` |
| [ioainet_io_crm](https://github.com/vdovets/ioainet_io_crm) | **CRM/таск-трекер — отдельный репозиторий**: общий план, дорожная карта, ТЗ блоков, 11 SVG-схем; серверный репозиторий его исходники не содержит |
| [docs/portal-pages.md](docs/portal-pages.md) | все 69 страниц старого портала: что на ней и что берём в ioainet |
| [docs/sessions/2026-12-19-ioainet-second-opinion.md](docs/sessions/2026-12-19-ioainet-second-opinion.md) | карточка сессии: второе мнение, решения, Вики и Хронос |
| [docs/sessions/2026-12-19-ioainet-regru-github.md](docs/sessions/2026-12-19-ioainet-regru-github.md) | карточка сессии: выгрузки reg.ru/NPM, DNS/почта, desktop/VPN, GitHub и обживание репо |
| [docs/sessions/2026-12-19-ioainet-stack-rules.md](docs/sessions/2026-12-19-ioainet-stack-rules.md) | карточка сессии: ответы 02–08, DNS/почта, VPN/desktop, 2-е мнение 11, правила визуальных стеков |
| [docs/sessions/2026-12-19-ioainet-stack-rules-2.md](docs/sessions/2026-12-19-ioainet-stack-rules-2.md) | **промт сессии 2** (то же имя + 2): Hostkey/SSH → `portainer`+`nginx` → сразу `core.ioainet.io` → этапы; VPN — в долг; после каждого шага — обновление дерева. Краткая строка открытия — внутри |

### Скрипты

| Путь | Что делает |
|---|---|
| [scripts/links-check.mjs](scripts/links-check.mjs) | проверка относительных Markdown-ссылок/картинок (0 AI) |
| [scripts/regru-dns-check.mjs](scripts/regru-dns-check.mjs) | проверка A/MX/SPF/DMARC `ioainet.io` после правок DNS (0 AI) |
| [scripts/chronos-event.mjs](scripts/chronos-event.mjs) | Chronos MVP-1: append-only JSONL-события, sanitizer, идемпотентность (0 AI) |
| [scripts/github-repo-setup.mjs](scripts/github-repo-setup.mjs) | настройка репозитория через GitHub API (`--dry-run`; нужен PAT) |
| [scripts/mhtml-text.mjs](scripts/mhtml-text.mjs) | извлечение текста из `.mhtml` (так разобраны выгрузки reg.ru/NPM) |
| [scripts/render-architecture.mjs](scripts/render-architecture.mjs), [scripts/render-ioainet-architecture.mjs](scripts/render-ioainet-architecture.mjs) | генераторы SVG-схем |
| [scripts/collect-offlinenet-inventory.sh](scripts/collect-offlinenet-inventory.sh) | read-only снимок живого старого сервера (без секретов) |

## Что сейчас в работе

- **GitHub:** deploy key и PAT получены; push выполнен; `scripts/github-repo-setup.mjs`
  применил описание, топики, 10 labels, защиту `main`; осталось social preview вручную и PAT
  отозвать (ссылка/права — [docs/github-ioainet.md](docs/github-ioainet.md)).
- **reg.ru:** `info@ioainet.io` открыт, `security@ioainet.io` — псевдоним, вебмастер
  сменён на `info@`; осталось добавить A-записи; `_dmarc` и DKIM уже опубликованы (проверено);
  `billing-ping` решено оставить; инструкция — [docs/ioainet-regru.md](docs/ioainet-regru.md).
- **DNS:** 14 A-записей добавлены → `212.108.82.12`, TTL 300; **DSH — `dsh.ioainet.io`** (в зоне `dsh`), **`agents` — резерв под идею, НЕ DSH**; VPN-имена/порты — в долг, не `vpn`.
  корень/почта/MX/SPF/сайты reg.ru — не трогаем; старые заглушки остаются на старом
  сервере; `spiral.stratum.is` — отдельная зона.
- **Desktop/VPN (утверждено):** Amnezia Premium — основной; VPN-стеки (WireGuard/AmneziaWG и Xray/3x-ui) — **в долг, в конец работ по стекам**, имена поддоменов позже (не `vpn`/`vpn-*`), порты/SNI позже; 443/NPM/Authelia не трогать; XRDP сейчас (loopback 3389, тоннель -L 13389), Guacamole позже; [docs/ioainet-desktop-vpn.md](docs/ioainet-desktop-vpn.md).
- **VPN/имена/порты — в долг:** в конец работ по стекам; не `vpn`/`vpn-*`; 443/NPM/Authelia не трогать; 2-е мнение 11 и исследование — в [docs/ioainet-desktop-vpn.md](docs/ioainet-desktop-vpn.md).
- **Следом:** Hostkey/SSH → первые `portainer`+`nginx` (правила —
  [docs/ioainet-operations-rules.md](docs/ioainet-operations-rules.md)); PAT → настройка GitHub;
  Chronos — писать код; затем этап 1 (hardening → тоннель → …).

## Принципы

1. **Инфраструктура как код.** Руками в проде — только в аварии и с записью в `docs/`.
2. **Секреты не ходят через чат и git.** Пароли, ключи, токены — только в локальных файлах 600/менеджере паролей; в репозитории — имена/пути.
3. **Один шаг — одна проверка.** Сначала копия/стенд, потом прод; снапшот до изменений.
4. **Всё важное — в файлы.** Решение, принятое в чате и не записанное, считается потерянным.
5. **Сначала софт, ИИ — только на суждение.** Ссылки, DNS, извлечение MHTML, проверки — скриптами (0 токенов модели).
6. **Безопасность по умолчанию.** Админки — только тоннель+2FA; MCP — профили/минимум прав; секреты/ключи — офлайн и с проверенным восстановлением.

## Безопасность

См. [SECURITY.md](SECURITY.md). Ключи/токены/пароли/содержимое `secrets/` и `ops/ssh/id_*`
в репозиторий не попадают; при утечке — отозвать и перегенерировать.

---

<div align="center">
<sub>Stratum · ioainet_server · 2026 · <a href="docs/clone-plan-ioainet.md">план</a> · <a href="docs/ioainet-regru.md">reg.ru</a> · <a href="docs/github-ioainet.md">GitHub</a></sub>
</div>

# ioainet_server — инфраструктура нового сервера ioainet.io

Рабочий репозиторий для переноса/клонирования инфраструктуры `offlinenet.io`
на новый физический сервер.

| Параметр | Новый сервер (цель) |
|---|---|
| Домен | `ioainet.io` |
| IP | `212.108.82.12` |
| Железо | 8 vCPU / 32 GB RAM / 240 GB NVMe |
| Репозиторий | `vdovets/ioainet_server` |

## Что лежит здесь

| Путь | Что это |
|---|---|
| [docs/offlinenet-map.md](docs/offlinenet-map.md) | полная карта `offlinenet.io` на 19.12.2026: сервер, правила, стеки, сети, вход, связи, бэкапы, портал, скрипты |
| [docs/architecture.svg](docs/architecture.svg) | нарисованная блок-схема (подписанные блоки и связи) |
| [docs/architecture.md](docs/architecture.md) | та же схема в Mermaid + текстовое описание потоков |
| [docs/ioainet-decisions.md](docs/ioainet-decisions.md) | решения владельца 19.12.2026: что исключаем (Plane/BTC), Yandex Calendar 360 + MCP, тоннель, бэкапы, почта, свои значения |
| [docs/ioainet-stacks.md](docs/ioainet-stacks.md) | все стеки старого контура (что это/что делает) и **единая целевая карта ioainet (всё сразу)**, этапы, входы/выходы, правила |
| [docs/architecture-ioainet.svg](docs/architecture-ioainet.svg) + [docs/architecture-ioainet.md](docs/architecture-ioainet.md) | целевая блок-схема ioainet (SVG + Mermaid) |
| [docs/portal-pages.md](docs/portal-pages.md) | все 69 страниц портала core.offlinenet.io: что на ней, смысл, нужна ли в ioainet (для ioainet — только админ-серверная часть) |
| [docs/portal-rules.md](docs/portal-rules.md) | правила ведения проекта на портале core.ioainet.io: портал-первым с Portainer, реестр, меню-дерево (проводник), версии/коммит/хеши, `/versions.html`, антидубли/антираздувание, сборка/деплой, проверки |
| [docs/ioainet-mcp.md](docs/ioainet-mcp.md) | MCP-прокси (анализ кандидатов, выбор 1MCP Agent), что своё отбрасываем (spiral-gateway, yandex-mcp, сенсор-обёртка), какие MCP заводим и как добавить новый |
| [docs/ioainet-security-access.md](docs/ioainet-security-access.md) | карта доступа (уровни A–F, ACL, тоннель, 2FA/Authelia, файл-комбайн нового устройства) и карта безопасности сервера — источник для страниц `access.html`/`security.html`/`devices.html` |
| [docs/ioainet-idea-session.md](docs/ioainet-idea-session.md) | разбор вложенной сессии-задумки (Google AI Mode): идеи и новые кандидаты в стеки/MCP |
| [docs/clone-plan-ioainet.md](docs/clone-plan-ioainet.md) | пошаговый план строительства сервера `ioainet.io` с нуля |
| [docs/recommendations.md](docs/recommendations.md) | что забыли/что советуем учесть при клоне |
| [scripts/collect-offlinenet-inventory.sh](scripts/collect-offlinenet-inventory.sh) | read-only снимок живого сервера (docker/порты/таймеры), без секретов |
| [scripts/render-architecture.mjs](scripts/render-architecture.mjs) | генератор `docs/architecture.svg` |
| [scripts/render-ioainet-architecture.mjs](scripts/render-ioainet-architecture.mjs) | генератор `docs/architecture-ioainet.svg` |
| [scripts/mhtml-text.mjs](scripts/mhtml-text.mjs) | извлечение текста из `.mhtml` (0 AI, без зависимостей) |
| [docs/snapshots/](docs/snapshots/) | сырые снимки, снятые скриптом |

## Принцип

Карта является снимком на дату. Источник правды по живому контуру — сервер и его
`docker ps/inspect`, `systemctl`, NPM; документ — пояснение и план. При расхождении
правим документ, а не подгоняем реальность под него.

Секреты (ключи, токены, пароли, содержимое `secrets/`) в этот репозиторий не
попадают. В карте — только имена файлов и путей.

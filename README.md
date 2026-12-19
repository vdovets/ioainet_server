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
| [docs/clone-plan-ioainet.md](docs/clone-plan-ioainet.md) | пошаговый план строительства сервера `ioainet.io` с нуля |
| [docs/recommendations.md](docs/recommendations.md) | что забыли/что советуем учесть при клоне |
| [scripts/collect-offlinenet-inventory.sh](scripts/collect-offlinenet-inventory.sh) | read-only снимок живого сервера (docker/порты/таймеры), без секретов |
| [scripts/render-architecture.mjs](scripts/render-architecture.mjs) | генератор `docs/architecture.svg` |
| [docs/snapshots/](docs/snapshots/) | сырые снимки, снятые скриптом |

## Принцип

Карта является снимком на дату. Источник правды по живому контуру — сервер и его
`docker ps/inspect`, `systemctl`, NPM; документ — пояснение и план. При расхождении
правим документ, а не подгоняем реальность под него.

Секреты (ключи, токены, пароли, содержимое `secrets/`) в этот репозиторий не
попадают. В карте — только имена файлов и путей.

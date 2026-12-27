# 27.12.2026: автообновление портала, CRM-снимок в CRM-репо, оценка отставания

## Сделано
- CRM-снимок перенесён в репозиторий `vdovets/ioainet_io_crm`: `portal/crm/`
  (+ `portal/style.css` для локального просмотра); в серверном
  `infra/portal/html/crm/` осталась только копия для выкладки (`.gitignore`).
- `ioainet-portal-build.mjs`: `--publish-crm` пишет снимок в CRM-репозиторий;
  обычная сборка берёт снимок оттуда и требует соседний `ioainet_io_crm`
  (`CRM_REPO=...`). Ссылки CRM ведут в `vdovets/ioainet_io_crm`.
- Автообновление: `scripts/ioainet-portal-autosync.sh` + systemd
  `ioainet-portal-autosync.timer` (каждые 60с) на `ioainet.io`; чистый коммит
  сервера или CRM → пересборка снимка (автокоммит `portal/` в CRM-репо) →
  сборка/тесты/бэкап/выкладка/проверки/тег → best-effort push обоих репо.
  Лог/состояние: `var/portal-autosync.log`, `var/portal-autosync.state`.
  Установка: `scripts/ioainet-host-node-setup.sh` → `scripts/ioainet-portal-autosync-install.sh`.
- На хост `ioainet.io` установлен Node.js 22 (`/usr/bin/node`) для автосборки.
- Портал v1.3.0: добавлены страницы `status.html`, `repos.html`, `gap.html`
  (оценка отставания от offlinenet); обновлена страница `core.html` работами
  27.12 (туннель NPM-админки, Ollama, портал, GitHub, автообновление).
- CI-шаблон `docs/portal/portal-ci.example.yml` обновлён: checkout публичного
  CRM-репозитория в `ioainet_io_crm`; сам `.github/workflows/portal.yml`
  добавляет владелец (агенту правка CI запрещена).
- Оценка: инфраструктурная база отстаёт от offlinenet на ~25–35%, портал/
  документация — на ~50–60%; старт CRM этапа 1.1 не требует паритета.

## Проверки
- `portal:test` — 11 проверок, 25 страниц, v1.3.0; ссылки 153 md, 0 битых.
- Автотаймер: установлен и проверен (см. `var/portal-autosync.log`).

## Дальше
- PR `server-standards → main` (вручную, GitHub UI) и CI-workflow по шаблону.
- CRM этап 1.1: схема БД и миграции; dev-контур PostgreSQL + приложение.
- Развитие VS Code-DSH staged (узкий токен, расширения, HITL) — параллельно.

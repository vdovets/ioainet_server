# Рабочее пространство ioainet — репозитории, ключи, статус

Документ для человека и агента: куда что писать, где лежит, что уже готово.
Портал-версия: <https://core.ioainet.io/repos.html> и <https://core.ioainet.io/status.html>.

## 1. Два репозитория — две смысловые ветки

| Смысл | GitHub | Ветка | В workspace и на сервере | Что пишем |
|---|---|---|---|---|
| Сервер и стандарты ioainet.io | `vdovets/ioainet_server` | `server-standards` | `/root/ioainet_io` = `/srv/ioainet/volume/ioainet_io` | инфраструктура, контейнеры, туннели, документация сервера, каркас портала, сборка/деплой, **опубликованный снимок CRM** |
| CRM и таск-трекер | `vdovets/ioainet_io_crm` | `main` | `/root/ioainet_io/ioainet_io_crm` = `/srv/ioainet/volume/ioainet_io/ioainet_io_crm` | планы, ТЗ, схемы, код CRM, бот, БД и миграции, скрипты Яндекс 360 |

**Почему CRM лежит внутри `ioainet_io`.** Вы просили, чтобы всё проекта было в одном
рабочем пространстве и на сервере. Поэтому CRM-репозиторий лежит вложенной папкой, но
это **отдельный git-репозиторий** (свой `.git`, своя ветка `main`, свой remote). В
`.git/info/exclude` серверного репозитория добавлена локальная строка `ioainet_io_crm/`,
чтобы серверный git не захватывал вложенные файлы. В GitHub это два независимых
репозитория. В VS Code-DSH открывайте `/root/ioainet_io/ioainet_io_crm` как отдельный
workspace. Если захотите папки рядом — перенесём CRM в
`/srv/ioainet/volume/ioainet_io_crm` и поправим пути.

## 2. Что где писать

- **Сервер / портал / туннели / стеки / доступы** → `/root/ioainet_io`, ветка `server-standards`.
- **CRM: планы, ТЗ, схемы, код, бот, миграции, скрипты Яндекс 360** → `/root/ioainet_io/ioainet_io_crm`, ветка `main`.
- **Страницы CRM на портале** → источник только `ioainet_io_crm/docs/crm/*.md`;
  опубликованный снимок — `ioainet_io_crm/portal/crm/` (плюс `portal/style.css`),
  руками не правится; в серверном `infra/portal/html/crm/` только копия для
  выкладки (в `.gitignore`).
- **Секреты** → только `secrets/` (600, gitignored); в git, портал и переписку не попадают.

## 3. Ключи и доступы (проверено 27.12.2026)

| Файл | Назначение | Состояние |
|---|---|---|
| `secrets/ioainet_server_key` | SSH-ключ ed25519 к VPS `ioainet@212.108.82.12:2222` | рабочий; используется `scripts/ioainet-sync-portal-html.sh` |
| `secrets/github_pat` | GitHub PAT владельца (fine-grained) для push | рабочий: push в оба репо прошёл; права Contents R/W + Administration; **Pull requests: write нет** → PR открывается в GitHub UI |
| `secrets/github_ioainet_deploy_ed25519(.pub)` | временный deploy key | **удалены**; read-only ключ удалён из `ioainet_server`; в обоих репо deploy keys — 0 |
| `secrets/ioainet_server_key_rsa` | старый RSA-резерв SSH | не используется основным скриптом, оставлен как резерв |
| `secrets/ioainet_tunnel_win_ed25519` | ключ туннеля на Windows | не про GitHub, оставлен как есть |
| `/tmp/ioainet_server_key` | старая копия ed25519 | рабочим скриптом не используется; рабочая копия — в workspace |

Остальные файлы `secrets/` — сервисные токены (Яндекс 360, Portainer, NPM, tasks-mail
и т.п.); они не относятся к GitHub-доступу и не перечисляются здесь.

Доступ к GitHub проверен токеном: push обоих репо прошёл; deploy keys не
используются. `bash scripts/ioainet-github-push.sh` — пушит оба репо через
`secrets/github_pat` (600, gitignored).

## 4. Поток публикации портала

```bash
# серверные страницы
cd /root/ioainet_io
npm run portal:build
npm run portal:test

# если менялись страницы CRM — пересобрать снимок из CRM-репозитория
node scripts/ioainet-portal-build.mjs --publish-crm
npm run portal:test

# коммит в серверный репозиторий и выкладка (только чистое дерево, с бэкапом)
git add -A && git commit -m "portal: ..."
npm run portal:sync

# push обоих репозиториев токеном из secrets/github_pat
bash scripts/ioainet-github-push.sh
```

Порядок для CRM: правки `ioainet_io_crm/docs/crm/*.md` → коммит и push в `main` →
публикация снимка на портал (`--publish-crm`) → сборка/тесты/коммит/`portal:sync` в
серверном репозитории. Серверные изменения — отдельная ветка `server-standards` и PR.

Механика портала: реестр `docs/portal/registry.json` → HTML; `page-hash` (sha256, 8 hex,
не зависит от версии/коммита/времени); `docs/portal/VERSION`; `versions.html`; теги
`portal-v*`; `claims.json`; выкладка `scripts/ioainet-sync-portal-html.sh`.

## 5. GitHub: что уже сделано и что вручную

- Запушены: `ioainet_server` ветка `server-standards` + теги `portal-v1.1.0`,
  `portal-v1.2.0`, `portal-v1.3.0`; `ioainet_io_crm` ветка `main` (включая
  `portal/crm/` — опубликованный снимок CRM).
- PR `server-standards` → `main` агентом не создан: у токена нет `Pull requests: write`
  (API вернул 403). Открыть вручную: <https://github.com/vdovets/ioainet_server/compare/main...server-standards>.
- Автообновление портала: на сервере включён systemd-таймер
  `ioainet-portal-autosync.timer` (каждые 60с) — по чистому коммиту сервера или CRM
  пересобирает снимок CRM (автокоммит `portal/` в CRM-репо), собирает/тестирует,
  делает бэкап, выкладывает, проверяет и тегирует; best-effort push обоих репо.
  Лог: `var/portal-autosync.log`, состояние: `var/portal-autosync.state`;
  `docs/portal/claims.json` при изменении хешей CRM-снимка обновляется и
  коммитится в серверный репозиторий автоматически.
  Установка на dev-сервере: `scripts/ioainet-host-node-setup.sh` →
  `scripts/ioainet-portal-autosync-install.sh`. Хост `ioainet.io`: установлен Node 22.
- CI в GitHub: файл `.github/workflows/portal.yml` агенту добавлять нельзя (защита
  CI). Шаблон лежит в `docs/portal/portal-ci.example.yml` (уже с checkout CRM-репо);
  владелец добавляет его через GitHub UI (`docs/portal/pages/repos.html#ci`).

## 6. Переезд на DSH ioinet

План: [ioainet-dsh-transition-plan.md](ioainet-dsh-transition-plan.md); стартовый handoff: [sessions/2026-12-27-pereezd-dsh-ioinet.md](sessions/2026-12-27-pereezd-dsh-ioinet.md). Архивы: `var/dsh-sessions-ioainet-20261227.tar.gz` (14 ioinet-сессий — рабочий перенос) и `var/dsh-sessions-all-20261227.tar.gz` (локальный бэкап offlinenet, не для переноса). 1245 `/workspace` и 14 crypto остаются здесь.

## 7. Статус на 27.12.2026

**Начали:** привести сервер `ioainet.io` к стандартам `offlinenet.io`; подготовить
CRM/таск-трекер на полигоне `@stratum.is` с переносом в `@norvin.ru`; держать всё в
workspace `ioainet_io` и на сервере; репозитории разделить по смыслу.

**Готово:**
- серверные работы: туннель NPM-админки, Ollama/локальный ИИ, заметки сессий 27.12;
- два репозитория созданы и запушены; CRM-исходники вынесены из серверного репо;
- портал переделан по лекалам `core.offlinenet.io` (слева дерево, по центру контент,
  справа вкладки CRM, главная — карточки-разделы), версия v1.3.0, CRM-снимок v1.0.2
  в `ioainet_io_crm/portal/crm/`; работает автообновление (systemd-таймер);
- механика хешей/версий/тегов и выкладка с бэкапом и проверками сохранены;
- все ключи и токены для работы — в workspace; лишний deploy key удалён.

**Дальше:**
1. PR `server-standards` → `main` (вручную через GitHub UI):
   <https://github.com/vdovets/ioainet_server/compare/main...server-standards>.
2. Добавить CI workflow по шаблону (владелец, GitHub UI, пошагово — в
   `docs/portal/pages/repos.html#ci`).
3. CRM этап 1.1: схема БД и миграции; затем 1.2–1.5 (стартуем на текущем сервере,
   не дожидаясь паритета с offlinenet).
4. Перенос на `@norvin.ru` — этап 5 дорожной карты.

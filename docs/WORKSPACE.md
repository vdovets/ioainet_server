# Рабочее пространство ioainet — репозиторий, ключи, статус

Документ для человека и агента: куда что писать, где лежит, что уже готово.
Портал-версия: <https://core.ioainet.io/repos.html> и <https://core.ioainet.io/status.html>.

## 1. Репозиторий сервера

| Смысл | GitHub | Ветка | В workspace и на сервере | Что пишем |
|---|---|---|---|---|
| Сервер и стандарты ioainet.io | `vdovets/ioainet_server` | `server-standards` | `/root/ioainet_io` = `/srv/ioainet/volume/ioainet_io` | инфраструктура, контейнеры, туннели, документация сервера, портал, сборка/деплой |

Новый проект ведётся отдельно: отдельный GitHub-репозиторий и отдельное рабочее
пространство; имена, ветка и пути добавляются после загрузки новой документации.
Серверный репозиторий его содержимое не хранит.

## 2. Что где писать

- **Сервер / портал / туннели / стеки / доступы** → `/root/ioainet_io`, ветка `server-standards`.
- **Новый проект** → отдельный репозиторий и отдельное рабочее пространство (после загрузки документации).
- **Секреты** → только `secrets/` (600, gitignored); в git, портал и переписку не попадают.

## 3. Ключи и доступы (проверено 27.12.2026; обновлено 01.01.2027)

| Файл | Назначение | Состояние |
|---|---|---|
| `secrets/ioainet_server_key` | SSH-ключ ed25519 к VPS `ioainet@212.108.82.12:2222` | рабочий; используется `scripts/ioainet-sync-portal-html.sh` |
| `secrets/github_pat` | GitHub PAT владельца (fine-grained) для push | рабочий: push в `ioainet_server` прошёл; права Contents R/W + Administration; **Pull requests: write нет** → PR открывается в GitHub UI |
| `secrets/github_ioainet_deploy_ed25519(.pub)` | временный deploy key | **удалены**; read-only ключ удалён из `ioainet_server`; deploy keys — 0 |
| `secrets/ioainet_server_key_rsa` | старый RSA-резерв SSH | не используется основным скриптом, оставлен как резерв |
| `secrets/ioainet_tunnel_win_ed25519` | ключ туннеля на Windows | не про GitHub, оставлен как есть |
| `/tmp/ioainet_server_key` | старая копия ed25519 | рабочим скриптом не используется; рабочая копия — в workspace |

Остальные файлы `secrets/` — сервисные токены (Яндекс 360, Portainer, NPM, tasks-mail
и т.п.); они не относятся к GitHub-доступу и не перечисляются здесь.

Доступ к GitHub проверен токеном: push в серверный репозиторий прошёл; deploy keys не
используются. `bash scripts/ioainet-github-push.sh` — пушит `server-standards`
и тег версии через `secrets/github_pat` (600, gitignored).

## 4. Поток публикации портала

```bash
# серверные страницы
cd /root/ioainet_io
npm run portal:build
npm run portal:test

# коммит в серверный репозиторий и выкладка (только чистое дерево, с бэкапом)
git add -A && git commit -m "portal: ..."
npm run portal:sync

# push серверного репозитория токеном из secrets/github_pat
bash scripts/ioainet-github-push.sh
```

Механика портала: реестр `docs/portal/registry.json` → HTML; `page-hash` (sha256, 8 hex,
не зависит от версии/коммита/времени); `docs/portal/VERSION`; `versions.html`; теги
`portal-v*`; `claims.json`; выкладка `scripts/ioainet-sync-portal-html.sh`.

## 5. GitHub: что уже сделано и что вручную

- Запушены: `ioainet_server` ветка `server-standards` + теги `portal-v1.1.0`,
  `portal-v1.2.0`, `portal-v1.3.0`, `portal-v2.0.0`.
- PR `server-standards` → `main` агентом не создан: у токена нет `Pull requests: write`
  (API вернул 403). Открыть вручную: <https://github.com/vdovets/ioainet_server/compare/main...server-standards>.
- Автообновление портала: на сервере включён systemd-таймер
  `ioainet-portal-autosync.timer` (каждые 60с) — по чистому коммиту сервера
  собирает/тестирует, делает бэкап, выкладывает, проверяет и тегирует; best-effort
  push серверного репозитория. Лог: `var/portal-autosync.log`, состояние:
  `var/portal-autosync.state`; `docs/portal/claims.json` при изменении хешей
  обновляется и коммитится в серверный репозиторий автоматически.
  Установка на dev-сервере: `scripts/ioainet-host-node-setup.sh` →
  `scripts/ioainet-portal-autosync-install.sh`. Хост `ioainet.io`: установлен Node 22.
- CI в GitHub: файл `.github/workflows/portal.yml` агенту добавлять нельзя (защита
  CI). Шаблон лежит в `docs/portal/portal-ci.example.yml`; владелец добавляет его
  через GitHub UI (`docs/portal/pages/repos.html#ci`).

## 6. Переезд на DSH ioinet

План: [ioainet-dsh-transition-plan.md](ioainet-dsh-transition-plan.md);
стартовый handoff: [sessions/2026-12-27-pereezd-dsh-ioinet.md](sessions/2026-12-27-pereezd-dsh-ioinet.md).
Переход выполнен 27.12.2026; 01.01.2027 старый проектный контур удалён.
DSH и code-server работают на одном томе `/srv/ioainet/volume`.
В DSH ioinet — 15 рабочих сессий (11 серверных + 4 административных).
Архивы: `var/dsh-sessions-ioainet-20261227.tar.gz` и
`var/dsh-sessions-all-20261227.tar.gz` — очищены от старых проектных сессий.
1245 `/workspace` и 14 crypto остаются на offlinenet.

## 7. Статус на 01.01.2027

**Начали:** привести сервер `ioainet.io` к стандартам `offlinenet.io`; держать
серверные и административные материалы в workspace `ioainet_io` и на сервере.

**Готово:**
- серверные работы: туннель NPM-админки, Ollama/локальный ИИ, заметки сессий;
- портал: серверный раздел v2.0.0, 11 страниц в двух группах, карточки-разделы,
  page-hash/версии/теги, выкладка с бэкапом и автообновление;
- старый проектный контур удалён из локального репозитория, портала, сессий и
  архивов; серверный и административный контур сохранён;
- все ключи и токены для работы — в workspace; лишний deploy key удалён.

**Дальше:**
1. PR `server-standards` → `main` (вручную через GitHub UI):
   <https://github.com/vdovets/ioainet_server/compare/main...server-standards>.
2. Добавить CI workflow по шаблону (владелец, GitHub UI, пошагово — в
   `docs/portal/pages/repos.html#ci`).
3. Новый проект: создать отдельный GitHub-репозиторий и отдельное рабочее
   пространство, загрузить новую документацию; затем добавить проектный раздел
   портала и обновить правила.
4. Сервер: страницы monitoring/backup/security, алерты и оставшиеся пункты плана.

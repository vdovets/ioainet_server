# 27.12.2026: разбор пропавшего файла, ключей и старт GitHub

## Факты
- `docs/sessions/2026-12-27-mini-crm-zadach-na-servisah-yandeks-360.md` есть, но в
  другом workspace: `/workspace/docs/sessions/...`; в `/root/ioainet_io` его нет.
  Сбой логики: путь `docs/...` искали только в текущем workspace, не проверили
  `/workspace`. Handoff прочитан; новых технических решений в нём нет.
- `/root/ioainet_server_key` — SSH-ключ к VPS `ioainet@212.108.82.12:2222`
  (ed25519, `stratum-host-ioainet-mount`); не GitHub. В этом контейнере его копия
  лежит в `/tmp/ioainet_server_key` (600, 12:50). Запись в `/root` запрещена
  sandbox; в sync-скрипт добавлен поиск `/root` → `/tmp` → `secrets/*rsa`.
  Одна аккуратная проверка: `ssh-ok`, `sudo-ok`; host key добавлен в `var/known_hosts`.
- GitHub: `git@github.com:vdovets/ioainet_server.git` — **публичный** репозиторий;
  `/root/ioainet_deploy_key` отсутствует, но `secrets/github_pat` валиден
  (`GET /user` 200), права push/admin. Remote SSH без ключа — publickey denied.
- Грязное дерево: прошлые сессии писали файлы локально без коммитов; локальный
  `main` впереди `origin/main` на 2 коммита; плюс незакоммиченные работы 21–27.12.
  Deploy-скрипт требует чистого дерева (бэкап/откат/тег).

## Сделано локально
- `scripts/ioainet-sync-portal-html.sh`: fallback ключа, проверка `bash -n`.
- `scripts/links-check.mjs`: ссылки исходников портала проверяются в собранном HTML.
- `portal:build` + `portal:test` + `links-check` — зелёные.
- Коммиты подготовлены в ветке (см. `git log`): прошлые работы и портал/CRM.

## Решение по публикации и выкладка
- Владелец выбрал: репозиторий сделать private, затем push и PR. Попытка
  `PATCH /repos/vdovets/ioainet_server {"private":true}` с `secrets/github_pat`
  вернула **403** (у PAT нет Administration:write) — репозиторий пока публичный,
  push ветки/PR отложен до смены видимости владельцем в GitHub UI или нового PAT.
- Портал выложен с локальной ветки `crm/portal-prep` (чистое дерево):
  `scripts/ioainet-sync-portal-html.sh` — сборка+тесты, бэкап, `plan.html` и
  `crm/index.html` проверены в контейнере `portal`, снаружи 403; тег
  `portal-v1.0.0` на 4757b52; затем текст статусов исправлен (v1.0.1).
- Осталось: сделать репо private (владелец) → push ветки + PR через HTTPS+PAT
  (без записи токена в remote) → дождаться CI → merge → тег/автодеплой.

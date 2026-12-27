# 27.12.2026: разделение репозиториев сервер / CRM, всё в workspace ioainet_io

## Решение владельца
- `vdovets/ioainet_server` — только сервер ioainet.io и стандарты offlinenet.io
  (стек/контейнеры/портал/скрипты сервера).
- `vdovets/ioainet_io_crm` — отдельный публичный репозиторий CRM/таск-трекера.
- Всё, что делается в workspace `/root/ioainet_io`, должно лежать в нём и на
  сервере ioainet.io (для будущего монтажа в VS Code-DSH без `/workspace`).

## Сделано в workspace
- Файл `docs/sessions/2026-12-27-mini-crm-zadach-na-servisah-yandeks-360.md`
  скопирован из `/workspace` в CRM-репозиторий
  (`ioainet_io_crm/docs/sessions/`).
- Рабочий SSH-ключ к `ioainet@212.108.82.12:2222` скопирован из `/tmp` в
  `secrets/ioainet_server_key` (600, gitignored); sync-скрипт ищет его первым.
- CRM-репозиторий создан локально в `ioainet_io_crm/` (внутри workspace,
  добавлен в `.git/info/exclude` серверного репо), первый коммит готов:
  `docs/crm` (15 страниц + 11 схем), планы, второе мнение, сессии, скрипты
  Яндекс 360, README/задачи VS Code.
- Ветка сервера `server-standards` (от `ba61f81`, с туннельными коммитами):
  серверные файлы + портал-каркас; CRM-исходников нет. Раздел CRM на портале —
  внешний снимок `infra/portal/html/crm` (`source: "@external"` в реестре);
  сборка/тесты сервера его не перегенерируют, но показывают в меню/карте/версиях.
- `.github/workflows/portal.yml` в серверную ветку не переносился (правка CI
  агенту запрещена); шаблон — `docs/portal/portal-ci.example.yml`.

## Пуш
- `secrets/github_pat` (и `/workspace/secrets/gh-token`) не имеют Contents:write
  на новом `ioainet_io_crm` — push CRM-репо получил 403; нужен доступ токена
  к новому репозиторию (или deploy key/PAT с Contents R/W).
- `ioainet_server` ветка `server-standards` — push/PR после проверки; патч
  делается HTTPS+PAT без записи токена в remote.

## Дальше
- Дать токену доступ к `ioainet_io_crm`, запушить его `main`.
- Запушить `server-standards` в `ioainet_server` и открыть PR.
- В VS Code-DSH открыть папку `ioainet_io_crm` и начать этап 1.1 (БД/миграции).

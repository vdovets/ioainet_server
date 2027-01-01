# Переход на DSH и VS Code-DSH сервера ioinet

Статус: выполнен 27.12.2026. 01.01.2027 старый проектный контур удалён,
рабочее пространство `ioainet_io` оставлено под серверные и административные задачи.

## Текущее состояние

- DSH ioinet: `https://dsh.ioainet.io/`, DSH 0.3.0-rc.4, `cwd` `/root/ioainet_io`
  (том `/workspace/ioainet_io`); профиль `web`; локальный `AGENTS.md` в workspace и
  в `/home/node/.dsh/AGENTS.md`.
- VS Code: `https://code.ioainet.io/` — code-server 4.146.0, тот же том
  `/srv/ioainet/volume` (в редакторе `/home/coder/workspace/ioainet_io`).
- Проект в контейнере: `/workspace/ioainet_io`; серверный репозиторий
  `vdovets/ioainet_server`, ветка `server-standards`.
- Сессии: 15 рабочих (11 серверных + 4 административных). Старые проектные
  сессии удалены из DSH, кэшей и архивов; вложения не затронуты.
- Архивы: `var/dsh-sessions-ioainet-20261227.tar.gz` и
  `var/dsh-sessions-all-20261227.tar.gz` пересобраны без старых проектных сессий.
  1245 `/workspace` и 14 crypto остаются на offlinenet.
- Портал: серверный раздел v2.0.0 (11 страниц, две группы); проектный раздел
  будет добавлен после загрузки новой документации.

## Токены

- `AGENTS.md` в workspace и в `/home/node/.dsh/AGENTS.md` — правила цель/план/токен/
  скрипты/безопасность.
- Токен-плагины/compaction, контроль `fast_report`.
- Короткие сессии; новая задача — новая сессия; handoff ≤40 строк; `/compact`
  перед сменой темы; механику — скриптами; не менять модель посреди сессии.

## Дальше

- Новый проект: отдельный GitHub-репозиторий, отдельное рабочее пространство,
  загрузка новой документации.
- Сервер: CI, страницы monitoring/backup/security, алерты и оставшиеся пункты плана.
- Портал: проектный раздел добавить после загрузки документации.

## Вход в DSH ioinet

На `https://dsh.ioainet.io/` в поле «Enter a login token or link» вставить launch-ссылку:
`var/dsh-login-url.txt` (файл в workspace `var/`, не коммитится; открывается в code-server) или
выполнить на сервере `bash scripts/ioainet-dsh-login-url.sh`. Ссылка содержит процессный токен —
не публиковать; после перезапуска контейнера `dsh` взять заново. «Request to pair» не нужен.

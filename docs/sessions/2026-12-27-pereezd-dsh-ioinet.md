# Переезд на DSH ioinet — стартовая сессия (handoff)

Прочитай `docs/ioainet-dsh-transition-plan.md`, `docs/WORKSPACE.md` и `AGENTS.md` в этом workspace
и продолжай переезд. Цель: начать CRM физически на сервере ioinet, из DSH/VS Code-DSH, не разойдясь
с текущей средой.

## Что уже готово
- Портал `core.ioainet.io` v1.3.0; автообновление systemd-таймером `ioainet-portal-autosync.timer`
  (каждые 60с): чистый коммит сервера/CRM → снимок CRM + claims + сборка/тесты/бэкап/выкладка/тег
  + best-effort push. Лог: `var/portal-autosync.log`.
- CRM-снимок в `ioainet_io_crm/portal/crm/` (v1.0.2); серверный `infra/portal/html/crm/` — копия
  в `.gitignore`. GitHub: `vdovets/ioainet_server` (`server-standards`) и `vdovets/ioainet_io_crm`
  (`main`), теги `portal-v1.1.0/1.2.0/1.3.0`; push — `secrets/github_pat`.
- Границы переноса: только 14 ioinet-сессий (`--root-ioainet_io--`). 1245 `/workspace` и 14 crypto
  не переносить — они остаются на offlinenet.
- Архивы: `var/dsh-sessions-ioainet-20261227.tar.gz` (14 сессий, рабочий);
  `var/dsh-sessions-all-20261227.tar.gz` (997 МБ, локальный бэкап offlinenet, не для ioinet).
- DSH ioinet: `https://dsh.ioainet.io/`, версия 0.3.0-rc.4, контейнер `dsh` healthy,
  `WorkingDir=/workspace`, `/srv/ioainet/volume -> /workspace`, `/opt/stacks/dsh/home -> /home/node/.dsh`.
  Своих сессий/AGENTS/токен-плагинов нет. Проект в контейнере: `/workspace/ioainet_io`.
- VS Code: `https://code.ioainet.io/` (code-server 4.146.0).

## Сделай в этой сессии (Сессия 1)
1. Перенеси 14 проектных сессий по плану: добавь mount `/srv/ioainet/volume/ioainet_io:/root/ioainet_io`
   и WorkingDir `/root/ioainet_io` (с бэкапом compose; откат — вернуть и поднять). Если правка
   Portainer недоступна — не рискуй, опиши блокер и предложи альтернативу.
2. Распакуй `var/dsh-sessions-ioainet-20261227.tar.gz` в `/opt/stacks/dsh/home/sessions/`
   (owner 1000:1000, dirs 700, files 600, без `session.lock`; только 14 ioinet, `/workspace` и crypto не трогать); проверь, что сессии видны.
3. Скопируй `AGENTS.md` в `/home/node/.dsh/AGENTS.md`; проверь/включи токен-плагины `dsh-fast`
   и `@stratum/token-tweaks` (или встроенные compaction/pruner), сними `fast_report`.
4. Проверь VS Code: проект, allowlist расширений, `vscode-ro`/HITL, сценарий «DSH пишет — VS Code
   читает/предлагает». Зафиксируй чек-лист в `docs/ioainet-vscode-dsh.md` (или обнови).
5. Отчитайся коротко: что перенесено/проверено, что осталось, следующий шаг — Сессия 2
   (бот/уведомления, CI, dev PostgreSQL `crm-dev`).

## Запреты
- Секреты не печатать; `.github/workflows` и PR — владелец; в ioinet DSH — только 14 ioinet-сессий, 1245 /workspace и crypto не переносить/не загружать.
- Не смешивать: сервер — `ioainet_server`, CRM — `ioainet_io_crm`; снимок — только `portal/crm/`.

## Вход в DSH ioinet
- На `https://dsh.ioainet.io/` в поле «Enter a login token or link» вставить launch-ссылку
  из `var/dsh-login-url.txt` (открывается в code-server; файл не коммитить) или взять её командой
  `bash scripts/ioainet-dsh-login-url.sh` на сервере. «Request to pair» не нужен.
- Ссылка содержит процессный токен; не публиковать. После перезапуска dsh взять заново.

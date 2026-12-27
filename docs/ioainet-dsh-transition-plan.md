# План перехода на DSH и VS Code-DSH сервера ioinet

Цель: начать разработку CRM физически на сервере ioinet, из DSH/VS Code-DSH, не разойдясь
потом при переходе; сохранить стандарты владельца и не жечь токены.

## 0. Факты на 27.12.2026

- Этот интерфейс: `https://agents.offlinenet.io/`, DSH **0.2.2-rc.5**, cwd `/root/ioainet_io`.
  Сессии: `--root-ioainet_io--` — 14 сессий / 41 МБ; `--workspace--` — 1245 / 953 МБ;
  `--workspace-projects-crypto--` — 14 / 15 МБ. Формат `session.v4.jsonl.zstd`, в заголовке `cwd`.
- Сервер ioinet: DSH `https://dsh.ioainet.io/` — **0.3.0-rc.4**, контейнер `dsh` healthy,
  `WorkingDir=/workspace`, тома: `/srv/ioainet/volume -> /workspace`,
  `/opt/stacks/dsh/home -> /home/node/.dsh`; профиль `web` из коробки, своих сессий нет,
  глобального AGENTS.md и токен-плагинов нет. Проект в контейнере: `/workspace/ioainet_io`.
- VS Code: `https://code.ioainet.io/` — code-server 4.146.0, рабочий том тот же
  `/srv/ioainet/volume` (в редакторе `/home/coder/workspace/ioainet_io`).
- **Границы переноса:** на ioinet переезжают только 14 сессий рабочего пространства ioinet
  (`--root-ioainet_io--`, 41 МБ). 1245 сессий `/workspace` и 14 сессий crypto
  (`--workspace-projects-crypto--`) остаются на offlinenet; на ioinet не переносятся.
- Архивы: `var/dsh-sessions-ioainet-20261227.tar.gz` (14 сессий — рабочий перенос),
  `var/dsh-sessions-all-20261227.tar.gz` (997 МБ — локальный бэкап offlinenet, не для переноса).
  Zip-утилиты на хосте нет — tar.gz.

## 1. Как переносим сессии

DSH хранит сессии файлами: `<DSH_HOME>/sessions/--<нормализованный-cwd>--/<session>/session.v4.jsonl.zstd`.
DSH 0.3 читает v4 (в поставке есть миграции v0→v4); загрузка через UI не нужна.

**Рекомендуемый путь (без переписывания истории):**
1. В стеке DSH (`Portainer`, stack 6 / `/data/compose/6`) добавить mount
   `/srv/ioainet/volume/ioainet_io:/root/ioainet_io` и `working_dir: /root/ioainet_io`
   (том `/srv/ioainet/volume -> /workspace` оставить). Тогда путь в контейнере совпадает
   с текущим cwd `/root/ioainet_io`, и старые сессии открываются как есть.
2. Перед изменением: бэкап compose/контейнера; после — `docker compose up -d`, healthcheck,
   проверка `https://dsh.ioainet.io/`; откат — вернуть compose и поднять заново.
3. Скопировать только проектные сессии: распаковать
   `var/dsh-sessions-ioainet-20261227.tar.gz` в `/opt/stacks/dsh/home/sessions/`,
   владелец `1000:1000` (node:node); каталоги 700, файлы 600; `session.lock` не переносить.
4. Открыть DSH ioinet, убедиться, что видны 14 сессий, открыть 2–3 старые read-only,
   затем начать новую сессию с handoff-файлом.
5. **Точка отсечения:** на ioinet переносятся только 14 ioinet-сессий. 1245 `/workspace` и
   14 crypto остаются на offlinenet и в DSH ioinet не загружаются никогда; общий архив —
   только локальный бэкап этого контура.

**Альтернатива без правки контейнера:** переписать в копиях сессий `cwd` на
`/workspace/ioainet_io` и положить в `sessions/--workspace-ioainet_io--`; сложнее и
рискованнее для истории — использовать только если mount недоступен.

## 2. Токены: что реально жжёт и как защищаемся

Замер текущей сессии (`fast_report`): всего 398k токенов; system (AGENTS+skills) 13k (3%),
tool schema 6.4k (2%), surface 288k (72%); 1 авто-компакция (275k shadow); LLM cache hit 99%
(cache read 65.5M, output 430k). Вывод: базовый промпт нового чата — ~20k, он не страшен;
основной расход — длинный surface и отсутствие токен-плагинов/дисциплины на сервере.

Меры на ioinet DSH:
1. Положить `AGENTS.md` в workspace (`/root/ioainet_io/AGENTS.md`) и, для всех сессий,
   в `/home/node/.dsh/AGENTS.md` — правила цель/план/токен/скрипты/безопасность.
2. В первой же сессии на ioinet поставить токен-плагины: `dsh-fast` и `@stratum/token-tweaks`
   (если совместимы с 0.3.0-rc.4; если нет — включить встроенные compaction/pruner и следить
   за `fast_report`). Проверить, что базовый system+tools ≤ ~25k.
3. Работать короткими сессиями: новая задача — новая сессия; handoff ≤40 строк; `/compact`
   перед сменой темы; механику — скриптами; не вставлять большие логи/портянки; не менять
   модель посреди сессии (кэш 99% держится на стабильном префиксе).
4. Рабочее хранилище ioinet — только 14 ioinet-сессий; 1245 `/workspace` и crypto сюда не переносим (они остаются в архиве offlinenet).

## 3. Порядок работ: 3 сессии до старта CRM

**Сессия 1 (на ioinet DSH): DSH + VS Code-DSH + токен-диета.**
- mount/working_dir, перенос 14 проектных сессий, проверка открытия;
- AGENTS.md в workspace и DSH home; token-плагины/compaction, замер `fast_report`;
- открыть `https://code.ioainet.io/`, проверить проект `/home/coder/workspace/ioainet_io`,
  закрыть минимальный VS Code-DSH контур: allowlist расширений, `vscode-ro`/HITL,
  сценарий «DSH пишет — VS Code читает/предлагает», узкий токен, аудит.
- Итог: можно работать в DSH ioinet без риска разойтись с текущей средой.

**Сессия 2 (на ioinet): база сервера перед CRM.**
- бот/уведомления: runtime `ioainet_io_bot` (Телемост), Telegram, SMTP-отчёты/алерты;
- CI-workflow по шаблону (владелец, GitHub UI), мониторы/алерты;
- dev-контур: отдельная сеть и PostgreSQL-стек `crm-dev` (внутренний, без публичного порта,
  бэкап/restore) — можно начать в этой же сессии.

**Сессия 3 (на ioinet): портал и документация до 100%.**
- добавить страницы monitoring, backup, security, DSH/AI, releases, debts/incidents, sessions
  из уже существующих `docs/ioainet-*.md`; проверить ссылки/тесты; автосинк выложит.
- закрыть оставшиеся пункты плана, которые не требуют владельца.

**Сессия 4: старт CRM этапа 1.1 физически на ioinet.**
- в `ioainet_io_crm`: `app/`, `migrations/`; миграции `orgs`, `users`, `departments`, `tasks`,
  `task_assignees`, `task_watchers`, `task_events`, `inbox_queue`, `integrations`, `calendar_links`;
- tenant-изоляция тестами; коммит/пуш; автосинк фиксирует шаг на портале.

## 4. Что пользователь делает сейчас

1. Открыть `https://dsh.ioainet.io/`, войти через Authelia (2FA) — проверить, что UI открылся.
2. Открыть `https://code.ioainet.io/` — убедиться, что виден проект `ioainet_io` и вложенный
   `ioainet_io_crm`.
3. В DSH ioinet начать новую сессию с фразой:
   «прочитай файл docs/sessions/2026-12-27-pereezd-dsh-ioinet.md и продолжай».
   Она запускает Сессию 1 по этому плану (перенос сессий, AGENTS, токен-диета, VS Code-DSH).
4. На ioinet переносятся только 14 ioinet-сессий; 1245 `/workspace` и crypto остаются здесь (архив — локальный бэкап offlinenet).

## 5. Откат

- DSH стек: вернуть бэкап compose, `docker compose up -d`, проверить health и
  `https://dsh.ioainet.io/`.
- Сессии ioinet DSH: удалить только скопированный каталог `sessions/--root-ioainet_io--`
  (свои данные DSH не трогать); архивы в `var/` не удалять до подтверждения.
- Портал: каждая выкладка автосинка делает бэкап `html.bak-<TS>`; откат — скриптом `portal:sync`
  из предыдущего коммита/бэкапа.

## 6. Вход в DSH ioinet

На `https://dsh.ioainet.io/` в поле «Enter a login token or link» вставить launch-ссылку:
`var/dsh-login-url.txt` (файл в workspace `var/`, не коммитится; открывается в code-server) или
выполнить на сервере `bash scripts/ioainet-dsh-login-url.sh`. Ссылка содержит процессный токен —
не публиковать; после перезапуска контейнера `dsh` взять заново. «Request to pair» не нужен.

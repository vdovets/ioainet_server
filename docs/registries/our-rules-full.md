# Полные правила Stratum (30, из docs/rules/registry.json)

Источник: `/workspace/docs/rules/registry.json` (снимок 19.12.2026). В ioainet правила адаптируются под новый репозиторий/портал/сервер; ключевые R-26–R-30 сохраняются. Отбор — в [our-dsh.md](our-dsh.md) §3.

| ID | Правило | Документ | Проверка | Тип |
|---|---|---|---|---|
| R-01 | репозиторий public, default main | docs/github-rules.md | GH-01 | gh |
| R-02 | ветка main защищена | docs/github-rules.md | GH-02 | gh |
| R-03 | ruleset: active, без обхода, squash, linear, 8 проверок, strict up-to-date | docs/github-rules.md | GH-03 | gh |
| R-04 | мерж только squash, авто-мерж и автоудаление head включены | docs/github-rules.md | GH-04 | gh |
| R-05 | открытые PR: заголовок Conventional Commit, нет конфликтов | docs/github-rules.md | GH-05 | gh |
| R-06 | нет брошенных веток без PR старше 48 ч | docs/github-rules.md | GH-06 | gh |
| R-07 | /workspace на main, чисто, 0/0, деревьев ≤ 6 | docs/github-rules.md | GH-07 | gh |
| R-08 | последний коммит main — все проверки зелёные | docs/github-rules.md | GH-08 | gh |
| R-09 | в репозитории нет секретов | docs/github-rules.md | GH-09 | gh |
| R-10 | тег релиза есть; нет дублей версий/T-ID; нет висящих PR | docs/github-rules.md | GH-10 | gh |
| R-11 | версия проекта строго выше origin/main | docs/branch-guard.md | scripts/check-branch.mjs | script |
| R-12 | новые T-ID выше максимума в main, без дублей | docs/branch-guard.md | scripts/check-branch.mjs | script |
| R-13 | число команд бота считается из BOT_COMMANDS | docs/branch-guard.md | scripts/check-branch.mjs | script |
| R-14 | active.md генерируется из файлов сессий | docs/parallel-sessions.md | scripts/sessions-index.mjs | script |
| R-15 | снимок претензий сходится с версией коммита (HEAD), а не с origin/main | docs/github/loop.md | scripts/portal-claims.mjs | script |
| R-16 | в документах нет мёртвых ссылок | docs/github-rules.md | scripts/links-check.mjs | script |
| R-17 | портал собирается: меню/карта/версия, без JS | docs/portal/README.md | docs/portal/test_portal.py | script |
| R-18 | авто-мерж не включается для опасных путей | docs/github-rules.md | scripts/gh-policy.test.mjs | test |
| R-19 | отставшие PR догоняются через update-branch, без мержа | docs/github-rules.md | scripts/pr-update-all.mjs | script |
| R-20 | треды PR не теряются: та же ветка, тот же PR | docs/parallel-sessions.md | scripts/gh-pr.test.mjs | test |
| R-21 | behind > 1 ч и PR без движения > 24 ч видны отдельным предупреждением | docs/github-rules.md | GH-11 | gh |
| R-22 | сборочное дерево /workspace проверяется и из worktree (main, чисто), ошибка хозяина видна другим | docs/parallel-sessions.md | scripts/preflight.sh | script |
| R-23 | каждая сессия закрывается тремя стражами и строкой «стражи: …» в отчёте | docs/spiral/protocol.md | scripts/gh-guards.test.mjs | test |
| R-24 | релиз без тега <проект>-v<версия> на коммите, с которого собран прод, не считается выложенным | AGENTS.md | scripts/release-tag.test.mjs | test |
| R-25 | в AGENTS.md нет ссылок на несуществующие пути (P1); отсутствие источников — ошибка, а не «чисто» | docs/norma/contract.md | scripts/norma.mjs | script |
| R-26 | сначала софт: файлы/картинки/сайты — скрипты/API; ИИ — только для анализа/смысла | docs/no-ai-first.md | scripts/software-first-check.mjs | script |
| R-27 | каждый шаг: в плане пункт про анализ без ИИ, в чате строка «Без ИИ: …»; итог сессии — session-ai-review (R-26/софт первичен) | docs/no-ai-first.md | scripts/session-ai-review.test.mjs | test |
| R-28 | любая хотелка — через экспертный шлюз: факты скриптами, интернет (T2/T3), 2 мнение (T3/триггеры), единое решение с «почему не очень», рисками, альтернативами, откатом и стоимостью; T3-триггеры детерминированы, понижать уровень нельзя | docs/expert-gate.md | scripts/idea-gate.test.mjs | test |
| R-29 | ответы API с секретами (файл стека, Config.Env, JSON сервиса) печатаются только через маску `scripts/lib/secret-mask.mjs` или `node scripts/portainer-stack.mjs file <стек>` | docs/control-and-safety.md | scripts/secret-mask.test.mjs | test |
| R-30 | правка compose-сервиса — сверять git diff именно блока сервиса; live-лимиты переносить из экспорта Portainer (`portainer-stack.mjs export`); тест паритета сверяет исполняемые строки compose с эталоном (CI на PR) | docs/stacks-policy.md | infra/dsh/test/compose.test.mjs | test |

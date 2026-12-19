# Реестр 3 — Наше: плагины, скрипты, правила, отобранное и рекомендации по DSH

Третий реестр (решение владельца 19.12.2026): всё, что **написано и отобрано нами** в
`offlinenet`/Stratum, чтобы не потерять при переезде на новый сервер. Источники:
`/workspace/infra/*` (пакеты `@stratum/*`), `/workspace/scripts` (384 файла),
`/workspace/docs/rules/registry.json` (30 правил), `/workspace/docs/dsh-plugins.md`
(отобранные/отклонённые внешние), `/workspace/docs/portal/plugins.md` (что установлено и
как работает). Аудит-правила нового сервера — [README.md](README.md).
Полный перечень скриптов — [our-scripts-full.md](our-scripts-full.md).

**Статус на 19.12.2026:** ничего не перенесено на новый сервер; ниже — отбор и
рекомендации. Свои пакеты переносим/адаптируем после тестов и ревью (как внешние, но
исходники наши и лежат в репозитории).

## 1. Наши плагины (`@stratum/*`, 28 пакетов)

| Пакет | Версия | Что делает | Решение для ioainet |
|---|---|---|---|
| `@stratum/control` | 0.8.1 | Разбор подтверждений, плашка полного доступа, защита необратимых команд, аудит, бюджеты, граница на секреты | **Переносим** (ядро безопасности; адаптировать правила/пути) |
| `@stratum/approval-telegram` | 0.3.0 | Подтверждения DSH в вебе, бот — запасной канал | **Переносим** с `tgbridge` (этап 2–3) |
| `@stratum/question-telegram` | 0.1.0 | Вопросы агента в вебе и боте, кто ответил первым | **Переносим** с `tgbridge` (этап 2–3) |
| `@stratum/push` | 0.1.2 | Web Push на телефон, кнопка «Открыть сессию» | **Переносим** (новые VAPID-ключи; этап 1–2) |
| `@stratum/pwa-brand` | 0.4.0 | Бренд Spiral UI в сайдбаре, манифест, иконки, PWA | **Адаптируем** под бренд ioainet (или не берём; не Spiral) |
| `@stratum/tags` | 0.1.1 | Окно тегов в шапке сессии через мост | **Опционально/позже** (нужен tgbridge/теги) |
| `@stratum/reconnect` | 0.1.2 | Чип связи и переподключение веба/PWA после рестарта | **Переносим** |
| `@stratum/registry` | 0.1.0 | Окно «Реестр тем» (данные моста) | **Опционально/позже** (если будет реестр тем) |
| `@stratum/spiral-home` | 0.9.4 | Spiral UI в DSH: план, заявки, заметки, финансы, память, проверки и т.д. | **Адаптируем/позже** (много данных/бренда; для ioainet — упрощённо, после MVP) |
| `@stratum/spiral-notes` | 0.2.2 | Заметки из выделенного текста в сессии (локально) | **Переносим** (покрывает идею `/pin` частично) |
| `@stratum/spiral-bookmarks` | 0.3.1 | Закладки, хроношкала, контекст возврата | **Переносим** |
| `@stratum/session-folders` | 0.1.0 | Виртуальные папки сессий в сайдбаре | **Переносим** |
| `@stratum/session-handoff` | 0.2.3 | Напоминание о переходе, handoff ≤40 строк, рамка бюджета | **Переносим** |
| `@stratum/token-tweaks` | 0.2.5 | Экономия токенов: компакция, прунер, hot-list, локальная мини-ИИ | **Переносим** (адаптировать пути/настройки) |
| `@stratum/deferred-tools` | 0.3.0 | Отложенная загрузка инструментов, `tool_search` | **Переносим** (важно для Flash; сверить с 1MCP/DSH 0.3) |
| `@stratum/memory-local` | 0.1.0 | Инструмент `memory_search` (FTS5/BM25, локально) | **Переносим** (адаптировать `scripts/memory.mjs`/пути) |
| `@stratum/vision-guard` | 0.1.2 | Runtime-барьер vision: `read_image` скрыт/запрещён, картинки не из user — текст; allow вложения владельца | **Переносим** (адаптировать пути/конфиг, не ломать вложения владельца) |
| `@stratum/no-ai-window` | 0.2.1 | Мягкое красное окно решений (0 токенов модели) | **Переносим** |
| `@stratum/agent-diet` | 0.1.0 | Недельный страж размера/тренда AGENTS.md + отчёт | **Переносим** (адаптировать SMTP/Telegram) |
| `@stratum/one-gate` | 0.1.2 | Один вызов всех локальных проверок, один короткий итог | **Переносим** (набор проверок ioainet) |
| `@stratum/spiral-guards` | 0.1.0 | Маршрут facts для стражей (0 инструментов/0 токенов) | **Адаптируем/опционально** (если переносим стражей) |
| `@stratum/spiral-finance` | 0.1.0 | Read-only финансы/токены/сессии/бюджет | **Опционально/позже** |
| `@stratum/spiral-adapter` | 0.1.0 | Контракт Spiral↔DSH (события, approvals, credentials, hot reload) | **Не переносим** (нет Spiral; иначе отдельное решение) |
| `@stratum/approval-explain` | 0.1.0 | Первый вариант разбора подтверждений | **Не переносим** (влит в `control`; дубль слота) |
| `@stratum/dsh-stratum-mcp` | 0.1.0 | MCP-мост Stratum (read-only) | **Не переносим** (заменён 1MCP + `ioainet-mcp`) |
| `@stratum/dsh-plane-mcp` | 0.1.0 | MCP-мост Plane | **Не переносим** (Plane нет) |
| `@stratum/dsh-laptop-mcp` | 0.1.0 | MCP-мост к ноутбуку (Perplexity, 4 инструмента) | **Не переносим** (заменён 1MCP upstream через тоннель) |
| `@stratum/ingress` | 0.2.0 | Дверь внешних событий: ключ на источник, карантин, файл вместо хода | **Переносим** (стек ingress) |

## 2. Наши скрипты (ключевые; полный список 384 — [our-scripts-full.md](our-scripts-full.md))

Языки: Node ESM (`*.mjs`) и bash/sh. Все — наши, но при переносе проверяем пути
(`/workspace` → `/srv/ioainet/volume`, `/opt/stacks/...`), имена сервисов, токены, порты,
домены и тесты.

| Категория | Скрипты (примеры) | Решение |
|---|---|---|
| Аудит и установка плагинов | `plugin-audit.mjs`, `plugin-verify.mjs`, `dsh-install-plugins.sh`, `dsh-profile-presets.mjs`, `dsh-restart-guard.mjs`, `dsh-restart-dsh.sh` | **Переносим/адаптируем** — основа аудита кандидатов и безопасной установки |
| Токены и контекст | `token-report.mjs`, `preset-report.mjs`, `context-budget.mjs`, `agents-diet.mjs`, `token-tweaks-ab.mjs` (если есть), `no-ai-check.mjs`, `one-gate.mjs` | **Переносим** — замеры/бюджеты/0-токен проверки |
| Память и знания | `memory.mjs`, `memory-search.mjs`, `memory-health.mjs`, `memory-quality.mjs`, `memory-state.mjs`, `memory-questions.mjs`, `knowledge-map.mjs`, `knowledge-map`-проверки | **Переносим/адаптируем** под `/srv/ioainet/volume` |
| Портал | `portal-sync.mjs`, `portal-lint.mjs`, `portal-map-check.mjs`, `portal-claims.mjs`, `portal-meaning.mjs`, `registry-check.mjs`, `portal-table-stats.mjs`, `portal-traffic.mjs`, `portal-live-check.mjs`, `portal-pulse.mjs` | **Переносим/адаптируем** + новые `portal-dedup`, `versions` |
| Безопасность и секреты | `check-secrets.sh`, `op-guard.sh`, `compose-secrets-scan.mjs`, `compose-drift.mjs`, `links-check.mjs`, `rules-check.mjs` | **Переносим** |
| Сессии, цель, стражи | `session-close.mjs`, `check-session-card.mjs`, `goal-plan-check.mjs`, `guard-facts.mjs`, `sessions-index` (если есть) | **Адаптируем** под ioainet-сессии/портал |
| Установка/обновление/выкладка | `dsh-install-plugins.sh`, `dsh-restart-guard.mjs`, `dsh-restart-dsh.sh`, `deploy-*.sh/mjs` (portal/tgbridge/school/spiral-site и др.), `backup`/`restic` (если есть) | **Адаптируем** (свои стеки/домены; секреты новые) |
| Проверки/CI | `pr-ready.mjs`, `one-gate.mjs`, `check-docs-structure.mjs`, `inventory.mjs`, `maps-sync.mjs`, `check-branch.mjs`, `check-pr-title.mjs`, `gh-*.mjs` | **Адаптируем** (GitHub/репо/правила ioainet) |
| Второе мнение и R-28 | `idea-gate.mjs`, `inbox-note.mjs`, `second-opinion`-скрипты (если есть) | **Адаптируем** под файлы `docs/second-opinion/` и `inbox/` |
| DSH-сервис/UI | `dsh-login-link.mjs`, `dsh-cookie-check.mjs`, `dsh-upstream-canary.mjs`, `dsh-ip-e2e.sh`, `dsh-rotate-browser-session.mjs`, `dsh-spiral-*` | **Переносим/адаптируем** (кроме Spiral-специфичных) |
| Разное старое | скрипты Plane/BTC/журнала/offlinenet-доменов (`deploy-plane-hook.sh`, `deploy-stub.sh`, `dmarc-check-orangewebsite.mjs` и т.п.) | **Не переносим** (нет сущностей/доменов) |

Полный список имён (384) — [our-scripts-full.md](our-scripts-full.md); полные правила — [our-rules-full.md](our-rules-full.md). Окончательный отбор —
в PR миграции, каждой строке статус «переносим/адаптируем/не берём».

## 3. Наши правила (30 в `docs/rules/registry.json` Stratum)

| ID | Правило (кратко) | Для ioainet |
|---|---|---|
| R-01–R-06 | Репозиторий/ветка/защита/PR/гигиена веток | **Адаптируем** (свой репозиторий/CI/защита main) |
| R-07–R-12 | Чистота дерева, зелёные проверки, нет секретов, теги/версии/ID | **Переносим/адаптируем** |
| R-13–R-15 | Команды бота, `active.md`, claims из коммита | **Адаптируем** к ioainet |
| R-16–R-18 | Нет мёртвых ссылок, портал собирается (меню/карта/версия), авто-мерж опасных путей | **Переносим/адаптируем** |
| R-19–R-22 | PR-дисциплина, воркдерево, свежесть | **Адаптируем** |
| R-23–R-25 | Стражи сессии, релизный тег, ссылки AGENTS | **Переносим/адаптируем** |
| **R-26** | Сначала софт: файлы/картинки/сайты — скрипты/API; ИИ — только анализ/смысл | **Переносим** (ключевое) |
| **R-27** | Каждый шаг: пункт про анализ без ИИ, строка «Без ИИ», итог сессии | **Переносим** |
| **R-28** | Любая хотелка — через экспертный шлюз: факты скриптами, интернет, 2 мнение (T3), решение с рисками/альтернативами/откатом/стоимостью | **Переносим** (T3 сохраняем) |
| **R-29** | Секреты API печатаются только под маской | **Переносим** |
| **R-30** | Правка compose-сервиса — сверять diff блока сервиса; паритет с live | **Переносим** |

## 4. Отобранные нами внешние DSH-плагины/бандлы (из `docs/dsh-plugins.md` Stratum)

Аудит и версии — из старого контура (DSH `0.2.2-rc.5`); на новом сервере — **повторный
аудит/проверка совместимости с `0.3.0-rc.4`** и установка по одному.

| Плагин/бандл | Версия (старая) | Вердикт/совместимость | Решение для ioainet |
|---|---|---|---|
| `@deepseek-ai/dsh-experimental-plugin-market-bundle` | 0.2.2-rc.5 | Официальный (Discover, `plugin_market`) | **Официальный**; на 0.3.x взять версию под 0.3.0-rc.4 или не ставить |
| `@deepseek-ai/dsh-experimental-session-search` | 0.2.2-rc.5 | Официальный: поиск по истории (`session_search` и др.) | **Берём** (версия под 0.3.0-rc.4) |
| `@deepseek-ai/dsh-experimental-terminal-bundle` | 0.2.2-rc.5 | Официальный: терминалы в сайдбаре, `tool-terminal` | **Берём** (версия под 0.3.0-rc.4) |
| `@deepseek-ai/dsh-experimental-tool-worktree` | 0.2.2-rc.5 | Официальный: worktree на сессию | **Берём** (версия под 0.3.0-rc.4) |
| `dsh-deeplink` | 0.7.0 | ✅ LOW; совместим (без капа) | **Берём** (ссылка `?session=<id>`) — после повторного аудита |
| `dsh-command-context` | 0.4.6 | ✅ LOW; совместим | **Берём** (`/context`) — после аудита |
| `dsh-plugin-vetting` | 0.5.6 | ✅ LOW; в старом контуре **отключён** (ошибка схемы `plugin_vet` на rc.5) | **Проверить на 0.3.0-rc.4**; пока не работает — ручной аудит/`plugin-audit.mjs` |
| `dsh-fast` | 0.2.33 | ✅ LOW; **несовместим с 0.3.x** (капы `<0.3.0` на 8 пакетов) | **На паузе** до обновления автором; `fast_report` есть в текущей среде 0.2.2-rc.5 |
| `dsh-manage-session` | 2.1.4 | Несовместим с 0.3.x (кап на `dsh-client-ui-context-menu`) | **Не берём** до обновления |
| `dsh-genui` | 0.3.5 | Несовместим с 0.3.x (капы primitives/slots/system-prompt) | **Не берём** до обновления |
| `dsh-better-edit` | 1.4.0 | ⚠️ REVIEW: подменяет `read`/`edit`, sandbox-эскалация, зависимости; без капа | **Кандидат** на новый сервер после аудита/теста |
| `dsh-diff-approval` | 0.37.6 | ⚠️ REVIEW→установлен: HIGH из-за бандла (shiki/marked/dompurify/schemastery), egress к npm за версией | **Кандидат**; учитывать egress; на 0.3.x проверить |
| `dsh-trust-check` | 0.2.8 | ⚠️ REVIEW→установлен: HIGH из-за бандла; «AI-разбор» шлёт код модели | **Кандидат**; AI-разбор не нажимать; иначе не ставить |
| `dsh-find-plugin` | 0.4.0 | ✅ LOW; кандидат (не был установлен) | **Кандидат**; ставить без GitHub-токена |
| `dsh-context` | 0.91.0 | ⚠️ REVIEW (пауза): читает историю **всех** сессий; 5 сторонних хостов | **Пауза/не ставить** без отдельного решения |
| `dsh-codex-port` | 0.4.25 | ⚠️/❌: доступ к `~/.codex`, `targetDir`, авто-апдейтер | **Не берём** (решение владельца 08.12) |
| `dsh-session-manager` | 0.7.13 | ❌ не установлен: нет слота, перенос cwd хака | **Не берём** (идеи — своими средствами) |
| `dsh-workspace-archive` | 0.2.1 | ❌ анонимный репозиторий/один коммит | **Не берём** |
| `dsh-cost-governor` | — | ❌ не существует | **Не берём** (имя из устаревшего каталога) |

**Не берём совсем (старый отбор):** `dsh-pocket`, `dsh-remote`, `dsh-full-remote`,
`dsh-win32`, плагины «зрения» (`deepseekeyes`, `dsh-tool-vision`, `dsh-vision-router`),
прокси «бесплатных frontier-моделей», пет-плагины/темы/таймеры, плагины с маршрутами без
проверки доступа DSH, автообновлялки/авторестарт, `dsh-im` и иные Telegram-мосты (есть
свой), `dsh-chat-import`, `dsh-free-search`, `dsh-univer-office`, `meow-memory`, `dshmarket`
(есть Discover), `dsh-dcp` (заглушка).

## 5. Рекомендации по DSH (наработанные практики — берём в ioainet)

1. **Версия ядра — официальный свежий релиз:** `@deepseek-ai/dsh@0.3.0-rc.4` (npm
   `latest`/`next` на 19.12.2026; Node `^24.22.3 || >=26.13.1`); ставить из официального
   npm-пакета, без `stratum/dsh`. Проверка обновления: копия профиля в отдельном
   контейнере → `dsh --version`, загрузка профиля, плагины, `/health`, пробный вопрос,
   MCP-инструменты; только потом прод; откат — прежний тег/бэкап профиля.
2. **Политика плагинов:** без аудита — ничего; читать манифест и исходники;
   `plugin-audit.mjs` + ручное чтение; ставить по одному; версия точная; после установки —
   веб/бот/health/логи; строка в реестре; откат — снять пакет/вернуть бэкап.
3. **Совместимость:** следить за `engines.dsh`/peer; наши `link:`-пакеты тестировать
   живыми тестами; плагины с капом `<0.3.0` не грузятся; официальные бандлы — версии
   ядра; `dsh-fast`/`manage-session`/`genui` ждут обновления авторов.
4. **Стандарт своего плагина:** `README.md`, `DETAIL.md`, `CHANGELOG.md` (semver),
   `LICENSE` (MIT), `package.json` (`name/version/license/type/exports/files/scripts.test/
   dsh.bundle.patch`), `cordis.patch.yml`, `locale/*.json`, `icon.svg`, тесты
   `node --test`; CI для плагинов; host-половина — после перезапуска DSH, клиент — HMR.
5. **Пресеты и ограничение инструментов:** `minimum`/`admin`/`planner`/`developer`;
   явный allow-список через `tool-restrict` в контексте агента + `tool_search`; MCP-клиент
   только в `admin`/`planner` (сейчас — один клиент к `mcp-proxy` 1MCP вместо
   `spiral-gateway`); менять набор инструментов только с новой сессией (сбрасывается
   prefix-кэш); замер `token-report --schema`/`preset-report`.
6. **Экономия токенов:** `deferred-tools` (`tool_search`), короткие описания скиллов,
   `compaction`/ранний порог, прунер выводов, `git diff --unified=2`, батч-вызовы,
   запрет полной перезаписи длинных файлов, лимит reasoning/алиасы `ds-fast`/`ds-think`,
   «одна задача — один чистый чат», атомарные сессии, контекст-бюджет и `agents-diet`.
7. **Память:** `/srv/ioainet/volume/memory` (Markdown: `projectbrief.md`,
   `activeContext.md`, `TASKS.md`, `progress.md`, `lessons.md`) + `@stratum/memory-local`
   (FTS5/BM25, 0 сети/ИИ) + `memory_search`; окно «Память» — по желанию; ночной аудит
   дублей/устаревших заметок (скрипт) — кандидат.
8. **Безопасность и контроль:** `@stratum/control` (подтверждения, разбор команд, аудит,
   границы секретов/опасных путей), `vision-guard`, `no-ai-window`, `check-secrets`,
   `op-guard`, R-29 маска; никаких `eval`/`new Function`/неожиданных `child_process`/
   чтения домашних каталогов/записи вне workspace; HTTP-маршруты — только с проверкой
   доступа DSH; DSH — только тоннель + SSO 2FA; секреты — env/файлы 600/хранилище DSH.
9. **Сессии:** `session-handoff` (≤40 строк, «1 вопрос = 1–3 шага»), `session-folders`,
   `spiral-notes`/`spiral-bookmarks`, «сначала картина, потом правки»; цель и план
   (`create_goal`/`todo_write`), красное окно без ИИ, итог сессии; «правило 2-го падения»
   (Loop Breaker) и smoke-test — закрепить в правилах.
10. **Админ-операции — скриптами (0 токенов):** деплой/выкладка/установка/обновление
    плагинов/рестарт/откат/бэкап/проверки — скриптами; нет скрипта — сначала скрипт;
    защита: бэкап → проверка → откат; DSH-рестарт — `dsh-restart-guard`.
11. **Второе мнение (R-28):** T3 (прод/сеть/порты/DNS/секреты/данные/удаление/миграция/
    бэкап/архитектура/плагины) → факты → интернет → Perplexity → единое решение с
    рисками/альтернативами/откатом/стоимостью; для ioainet — см.
    [second-opinion/map.md](../second-opinion/map.md).
12. **MCP:** один шлюз (1MCP) с ленивой загрузкой, всё через него; свой шлюз не пишем;
    MCP-серверы — отдельные контейнеры/remote; секреты — в env 1MCP; см. `ioainet-mcp.md`.
13. **Локальная ИИ (Ollama):** только вне критического пути, таймаут/фолбэк, никаких
    секретов/решений/кода в неё; `portal-meaning` (bge-m3), `memory-search`, черновики;
    решения — ИИ только на суждение.
14. **Портал и дисциплина:** правило «продукт меняется — страница меняется», версии/хеши,
    `/versions.html`, антидубли/антираздувание, меню-дерево; см. `portal-rules.md`.
15. **Не плодить дубли:** один MCP-шлюз, один бот, один Git-сервер (Forgejo — зеркало),
    один агент-визуал (Kilo Code), один портал, один SSO; новые инструменты — только если
    перекрывают пробел и проходят аудит.

## 6. Что перенести/адаптировать в первую очередь

1. `plugin-audit.mjs` + `plugin-verify.mjs` (аудит кандидатов до установки).
2. `check-secrets.sh`, `op-guard.sh`, `compose-secrets-scan.mjs`, `compose-drift.mjs`.
3. `dsh-install-plugins.sh`, `dsh-profile-presets.mjs`, `dsh-restart-guard.mjs`.
4. `token-report.mjs`, `preset-report.mjs`, `context-budget.mjs`, `agents-diet.mjs`.
5. `portal-*`/`registry-check`, `links-check`, `one-gate`, `pr-ready`.
6. Наши плагины: `control`, `token-tweaks`, `deferred-tools`, `memory-local`, `vision-guard`,
   `no-ai-window`, `session-handoff`, `spiral-notes`, `spiral-bookmarks`, `session-folders`,
   `reconnect`, `agent-diet`, `one-gate`, `push`; затем (с tgbridge) — `approval-telegram`,
   `question-telegram`.
7. Свои аналоги идей сессии (backlog, после MVP): buffer/flush, `/lock`/read-only,
   GOAL.lock/drift, budget cap, anti-thrashing, spec-lock, post-mortem, idle reaper,
   `/rebirth`, REPO_MAP-генератор, pre-LLM линтер, голосовой cleaner.

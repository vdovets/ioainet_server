# Сессия 2026-12-19 — реестры и карта второго мнения ioainet

Цель: 3 реестра плагинов (VS Code, DSH из сессии, наши) + выбор оптимального софта + фундаментальный запрос второго мнения Perplexity; готово, когда файлы созданы и первый запрос отправлен.

Сделано:
- Реестры: `docs/registries/README.md` (аудит-правила), `vscode-plugins.md`, `dsh-plugins.md`, `our-dsh.md`, `our-scripts-full.md` (384), `our-rules-full.md` (30).
- Софт: `docs/ioainet-software-choices.md` — DSH `0.3.0-rc.4` (официальный npm, Node 24.22.3+), Authelia 4.39.28 (SQLite/forward-auth), Serena/Playwright — HTTP-контейнеры, Sequential Thinking — stdio в 1MCP, macOS/Linux — `.command`/`.sh` + launchd/systemd user (одноразовый SSH-ключ forced-command), GitHub — deploy key write + fine-grained PAT.
- Второе мнение: карта — `docs/second-opinion/map.md`; 9 запросов — `docs/second-opinion/requests/`; ответы — `docs/second-opinion/responses/` (шаблон + заглушки, `verified:false`).
- Решения/стеки/правила обновлены; коммит локальный (push ждёт ключ GitHub).

Статус: запрос 01 отправлен 19.12 18:03 MSK через MCP `laptop/sensor_ask` (Perplexity Pro), ответ получен и сохранён дословно в `responses/01-roadmap.md` (`verified:false`, conversation `3ac34f4d-67e4-49fb-97b8-8825ddddd9e5`); 02–08 запланированы с разными интервалами (19–22.12.2026, MSK; schedule this_session) — см. `map.md`. Ничего на новом сервере не разворачивалось.

Дальше:
- по расписанию отправлять блоки 02–08, сохранять ответы дословно в `responses/` (`verified:false`), обновлять map/session; при недоступности MCP — brief в `inbox/` владельцу;
- после всех ответов — свести в единый план/решения, учесть в `docs/clone-plan-ioainet.md` и `docs/ioainet-stacks.md`;
- после ключа GitHub — push.

Файлы: `docs/second-opinion/`, `docs/registries/`, `docs/ioainet-software-choices.md`, `docs/ioainet-decisions.md`, `docs/ioainet-stacks.md`, `docs/portal-rules.md`, `docs/clone-plan-ioainet.md`.

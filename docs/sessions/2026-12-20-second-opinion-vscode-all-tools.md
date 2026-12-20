# Второе мнение Perplexity: VS Code «все инструменты + Perplexity + DSH» (20.12.2026 ~22:10 MSK)

Вопрос (sanitized, без секретов/внутренних адресов): стоит ли дать self-hosted code-server (за SSO) все MCP-инструменты, включая read/write почту/календарь/диск/telemost/admin + Perplexity, поставить Kilo Code/Continue, связать с DSH и построить единый контур памяти/управления.
Ответ Perplexity (Sonar 2 quick, Pro 200/300; `verified:false`, внешние данные):
- Коротко: **нет**. IDE с расширениями — самая инъектируемая часть; всё, что она читает (файлы/веб/ответы Perplexity), может нести инструкции; всё, что умеет, может сделать атакующий.
- Роли: VS Code — read+propose; DSH — execute с подтверждениями.
- Tier R (docs/search/thinking + Perplexity с лимитами) — VS Code; Tier W (запись в workspace, черновики писем/событий без отправки) — только предложения; Tier X (отправка почты, запись/удаление вне workspace, admin/telemost/container API) — только DSH.
- Отдельный короткоживущий токен 1MCP; не делить с DSH; секреты не в env/workspace.
- HITL: каждое Tier W/X из VS Code — очередь предложений, подтверждение вне IDE, точные аргументы; лог/аудит в хранилище, недоступное IDE; снапшоты/git; обратимые черновики.
- Сеть: IDE ходит только в gateway; закрыть container-management API; egress allowlist; включить auth внутри code-server/сайдкар (SSO identity).
- Perplexity: лимиты/лог; вывод — недоверенные данные; не подавать сразу в mutating-вызов.
- Память: append-only с provenance/trust; VS Code пишет в карантин, DSH promotes; память — не инструкции.
- Минимальный rollout: 1) отрезать container API, отдельные токены, audit; 2) Kilo Code/Continue Tier R, auto-approve off, pinned версии; 3) Tier W через approval queue + snapshots; 4) DSH очередь + карантинная память; 5) prompt-injection red-team (poisoned file/page → send/delete), проверить алерты/rollback, расширять по одному.
- Вывод: «единый организм» — один интерфейс, но власть разделена; all-scope/all-tools IDE не давать.

Наш вывод/R-28: принимаем staged-схему; желание владельца «всё + Perplexity» фиксируем как цель, но реализация после T3 и шагов 1–5; без override — не давать all tools. Квота после вопроса: Pro 200 | Research 20 | Labs 25.

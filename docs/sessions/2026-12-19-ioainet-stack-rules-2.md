# Сессия 2026-12-19-ioainet-stack-rules-2 — промт открытия

**Короткая строка открытия:** «Прочитай `docs/sessions/2026-12-19-ioainet-stack-rules-2.md` и `docs/ioainet-plan-tree.md`; выведи план блоками/подблоками/шагами со статусами; начни с Hostkey/SSH и первых `portainer`+`nginx`, затем сразу `core.ioainet.io`».

## Цель
Продолжить ioainet_server: доступ Hostkey/SSH → первые `portainer` + `nginx` (NPM) → сразу
`core.ioainet.io` → каркас/этапы. Правила визуального управления обязательны.

## Состояние на входе (19.12.2026, обновлено)
- reg.ru: `info@` открыт, `security@` — псевдоним, вебмастер сменён; **14 A добавлены**
  (`agents, auth, beszel, code, core, git, hooks, infra, logs, new-api, nginx, status, school, dsh`);
  **DSH — `dsh.ioainet.io`** (опечатка `dhs` исправлена); **`agents` — резерв под идею, НЕ DSH**.
- `billing-ping` оставлен; DKIM/DMARC есть; **DMARC `rua=mailto:info@ioainet.io`** добавлен и подтверждён публичным DNS.
- **VPN — в долг:** в конец работ по стекам; имена не `vpn`/`vpn-*`; порты/SNI позже; 443/NPM/Authelia не трогать;
  варианты: WireGuard/AmneziaWG и Xray/REALITY/3x-ui; исследование — `docs/ioainet-desktop-vpn.md`.
- **Desktop:** XRDP+XFCE сейчас, 3389 только loopback, тоннель `-L 13389`; Guacamole позже; «страница Chrome» — старая идея.
- **GitHub:** deploy key + push; PAT получен; `scripts/github-repo-setup.mjs` применён (описание, топики,
  10 labels, защита main). Осталось: social preview вручную, PAT отозвать после настройки.
- **Hostkey:** публичный ключ — `docs/ioainet-hostkey.md`; владелец вставляет ключ на следующем шаге;
  на сервере пока ничего не развёрнуто, доступ к панели ещё не выдан.
- **Правила:** `docs/ioainet-operations-rules.md` + `docs/ioainet-stacks.md` §5 (16 правил); владелец — через
  Portainer/UI, агент — API/UI, терминал только break-glass; комментарии в compose, pinned digest,
  бэкап → проверка → откат, HITL; «завалить невозможно» — организационно-технически.
- **Дерево плана:** `docs/ioainet-plan-tree.md` — блок → подблок → шаги, с `[x]/[ ]/[~]`.
- **Хронос:** утверждён; MVP-1 `scripts/chronos-event.mjs`; 3 календаря — позже.

## Что сделать в начале этой сессии
1. Прочитать `docs/ioainet-plan-tree.md`, `docs/ioainet-operations-rules.md`, `docs/ioainet-hostkey.md`,
   `docs/ioainet-regru.md`, `docs/ioainet-decisions.md` (строки 46–55).
2. Проверить: добавлен ли SSH-ключ/доступ к `212.108.82.12:2222` (пользователь `ioainet`), есть ли сервер. DMARC `rua` уже подтверждён.
3. **Сначала вывести план** блоками/подблоками/шагами со статусами (как в `ioainet-plan-tree.md`):
   доступ/периметр → portainer+nginx → **core.ioainet.io** → portal/auth/socket-proxy → backup+restore →
   DSH (`dsh.ioainet.io`)/1MCP/code → XRDP → витрины/школа/журнал → VPN (в долг) → финал/аудит.
4. После **каждого шага**: обновить `ioainet-plan-tree.md` (`[x]`/`[~]` + дата/итог), коротко сообщить
   «сделано → проверено → следующий шаг»; значимое — событие в `chronos`.
5. Если доступа ещё нет — не выдумывать; сказать, что ждём, и что можно подготовить без сервера
   (compose/проверки/скрипты) по правилам.
6. Не менять DNS/порты/443/секреты без отдельного подтверждения; не использовать терминал как
   ежедневный путь владельца; изменения — пушить в Git.

**Не входит:** VPN-активация (долг), Guacamole (позже), продуктовые правки портала (только по отдельному согласованию).

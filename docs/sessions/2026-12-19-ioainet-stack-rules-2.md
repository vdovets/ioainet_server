# Сессия 2026-12-19-ioainet-stack-rules-2 — промт открытия

**Короткая строка открытия:** «Прочитай docs/sessions/2026-12-19-ioainet-stack-rules-2.md и выведи крупный план шагов; начни с проверки доступа Hostkey/SSH и первых portainer+nginx».

## Цель
Продолжить ioainet_server: доступ Hostkey/SSH → первые `portainer` + `nginx` (NPM) → каркас и
этапы; правила визуального управления обязательны.

## Состояние на входе (19.12.2026)
- reg.ru: `info@` открыт, `security@` — псевдоним, вебмастер сменён; **14 A добавлены**
  (`agents, auth, beszel, code, core, git, hooks, infra, logs, new-api, nginx, status, school, dhs`).
- **DSH — `dhs.ioainet.io`** (в зоне `dhs`; проверить, не `dsh` ли опечатка); **`agents.ioainet.io` — резерв под идею, НЕ DSH**;
  `billing-ping` оставлен; DMARC/DKIM есть; владелец добавляет DMARC `rua=mailto:info@ioainet.io`.
- **VPN — в долг:** в конец работ по стекам; имена не `vpn`/`vpn-*`; порты/SNI позже; 443/NPM/Authelia не трогать;
  оба варианта: WireGuard/AmneziaWG и Xray/REALITY/3x-ui; исследование — `docs/ioainet-desktop-vpn.md`.
- **Desktop:** XRDP+XFCE сейчас, 3389 только loopback, тоннель `-L 13389`; Guacamole позже; «страница Chrome» — старая идея.
- **GitHub:** deploy key добавлен, push выполнен (HEAD `c44d1b1` или новее); PAT готов у владельца —
  положить в `/root/.config/ioainet/github_pat` (600), затем `node scripts/github-repo-setup.mjs`.
- **Hostkey:** публичный ключ — `docs/ioainet-hostkey.md`; владелец вставляет ключ на следующем шаге;
  на сервере пока ничего не развёрнуто, доступ к Hostkey-панели агенту ещё не выдан.
- **Правила:** `docs/ioainet-operations-rules.md` + `docs/ioainet-stacks.md` §5 (16 правил); владелец — через
  Portainer/UI, агент — API/UI, терминал только break-glass; комментарии в compose, pinned digest,
  бэкап → проверка → откат, HITL; «завалить невозможно» — организационно-технически.
- **Хронос:** утверждён; MVP-1 `scripts/chronos-event.mjs` (JSONL/sanitizer/idempotency); синк 3 календарей — позже.
- **Второе мнение:** 01–10 утверждены; 11 (VPN/desktop) — ответ `verified:false`, разбор в `analysis.md`.

## Что сделать в начале этой сессии
1. Прочитать `docs/ioainet-operations-rules.md`, `docs/ioainet-hostkey.md`, `docs/clone-plan-ioainet.md`,
   `docs/ioainet-stacks.md`, `docs/ioainet-regru.md`, `docs/ioainet-decisions.md` (свежие строки 46–55).
2. Проверить: добавлен ли SSH-ключ/доступ к `212.108.82.12:2222` (пользователь `ioainet`), есть ли сервер;
   PAT-файл (только наличие/права, не печатать токен).
3. **Сначала вывести крупный план** (без мелких деталей): доступ/периметр → hardening+тоннель →
   `portainer`+`nginx` → portal/auth/socket-proxy → backup+restore → DSH/1MCP/code → XRDP → витрины/школа/журнал →
   VPN (в долг) → финальные сайты/аудит; отметить блокеры и что от владельца.
4. Если доступа ещё нет — не выдумывать; сказать, что ждём, и что можно подготовить без сервера
   (compose-файлы/проверки/скрипты) по правилам.
5. Не менять DNS/порты/443/секреты без отдельного подтверждения; не использовать терминал как
   ежедневный путь владельца; фиксировать изменения в `chronos`/журнале и пушить в Git.

**Не входит:** VPN-активация (долг), Guacamole (позже), продуктовые правки портала (только по отдельному согласованию).

# Портал core.ioainet.io — устройство и правила сборки

Портал — статическая «книга проекта» на `core.ioainet.io` (nginx, доступ только
через тоннель + Authelia). Механики и оформление взяты с `core.offlinenet.io`:
единый реестр страниц, меню-дерево слева, контент по центру, вкладки CRM справа,
светлая «книжная» типографика (Georgia + моноширинные подписи), карточки-разделы
на главной, page-hash, версии/коммит/хеш, теги `portal-v*`, сборка скриптом,
тесты, секреты не в HTML.

Это репозиторий **ioainet_server** — сервер, стеки, контейнеры и стандарты.
CRM-проект живёт отдельно: `vdovets/ioainet_io_crm` (`docs/crm/*.md` — там
канон). На этом портале раздел CRM — **опубликованный снимок**: HTML и SVG
лежат в CRM-репозитории `ioainet_io_crm/portal/crm/` (плюс `portal/style.css` для
локального просмотра), в реестре у CRM-страниц `source: "@external"`. В серверном
`infra/portal/html/crm/` только копия для выкладки (в `.gitignore`).
Обычная сборка сервера пересобирает серверные страницы и берёт снимок из
CRM-репозитория, проверяя хеши/ссылки. Обновить снимок из CRM-исходников:
`node scripts/ioainet-portal-build.mjs --publish-crm` (нужен соседний
`ioainet_io_crm`, путь можно задать `CRM_REPO=...`).

## Состав

- `docs/portal/registry.json` — единственный список страниц: `slug`, `title`,
  `group`, `folder`, `tab` (вкладка правого меню CRM), `order`, `source`,
  `checked`. Источник: путь markdown/html, `@sitemap` или `@external`.
  Меню, карта и проверки строятся из него.
- `docs/portal/VERSION` — версия портала (`1.3.0`). minor — новая страница/блок
  каркаса или редизайн, patch — правка текста; major — смена каркаса.
- `docs/portal/pages/` — тела страниц (HTML/markdown); главная — `index.html`,
  карточки-разделы как на `core.offlinenet.io`.
- `docs/portal/claims.json` — снимок версии и page-hash страниц (сверяется
  тестом портала; обновляется сборкой с `--write-claims`).
- `infra/portal/html/` — собранная статика (кладётся в контейнер `portal`).
  **Руками не правится.** `infra/portal/html/crm/` — копия снимка CRM для
  выкладки (в `.gitignore`); сам снимок живёт в `ioainet_io_crm/portal/crm/` и
  обновляется только сборкой с `--publish-crm` после коммита исходников в
  CRM-репозитории (версия снимка — `ioainet_io_crm/docs/crm/VERSION`).
- `scripts/ioainet-portal-build.mjs` — сборка: markdown → HTML, меню, правое
  меню CRM, page-hash, `/versions.html`, внешний CRM-снимок.
- `scripts/ioainet-portal-test.mjs` — проверки (см. ниже).
- `scripts/ioainet-sync-portal-html.sh` — сборка+тесты → бэкап (3 копии) →
  раскладка → проверка через тоннель → тег `portal-v<версия>` (при чистом дереве).
- `docs/portal/portal-ci.example.yml` — шаблон CI для `.github/workflows/portal.yml`.

## Меню

- **Слева:** дерево групп (`Панель`, `Сервер`, `CRM`) → папки (`folder`) →
  страницы. `<details>/<summary>`, без JS; предки активной страницы раскрыты.
- **Справа:** для страниц группы `CRM` — колонка с вкладками (`tab`) и
  подстраницами; активная подсвечена. Работает без JS.
- `/sitemap.html` строится из того же реестра в том же порядке.

## page-hash

SHA-256 (8 hex) от HTML, в котором заменены на токены: содержимое
`<meta name="page-hash">` и `<span id="page-hash">`, версия, коммит и время
сборки. Хеш не зависит от версии/коммита/времени, меняется от текста. В подвале:
`v<версия> · <коммит> · хеш <8 hex> · собрано <дата> · версии`.

## Сборка и тесты

```bash
node scripts/ioainet-portal-build.mjs    # серверные страницы + копия CRM-снимка из ioainet_io_crm/portal/crm
node scripts/ioainet-portal-test.mjs     # реестр/ссылки/хеши/меню/секреты/claims
node scripts/ioainet-portal-build.mjs --write-claims   # обновить claims.json
node scripts/ioainet-portal-build.mjs --publish-crm --write-claims  # + снимок CRM из ioainet_io_crm
```

Через npm: `npm run portal:build`, `npm run portal:test`, `npm run portal:check`.
Сборка требует соседний CRM-репозиторий (по умолчанию `ioainet_io_crm`; путь — `CRM_REPO=...`).
`PORTAL_COMMIT` можно передать явно (иначе берётся короткий git HEAD).

Тест портала проверяет:

- реестр валиден, все `slug`/`source` существуют (для `@external` — файл в
  `infra/portal/html`), число групп ≤ бюджета, страницы = файлы в
  `infra/portal/html` (+ `versions.html`);
- каждая страница содержит `meta page-hash` и подвал с версией/коммитом/хешем;
  хеш пересчитывается и совпадает; внешние CRM-страницы могут иметь свою версию;
- ссылки `href/src` на внутренние файлы существуют (включая схемы/стиль);
- меню слева = реестр; карта перечисляет все страницы; правое меню CRM содержит
  все вкладки/подстраницы;
- `versions.html` перечисляет все страницы с актуальными хешами и версиями;
- в HTML нет секретов и нет JS-скриптов;
- `claims.json` совпадает, если он есть.

## Изменение страниц сервера

1. Правим `docs/portal/pages/<страница>` или `docs/portal/registry.json`.
2. Поднимаем `docs/portal/VERSION`.
3. Сборка + тесты; при изменении внешнего CRM-снимка — публикация из
   `ioainet_io_crm` (исходники `docs/crm/` там).
4. Коммит/PR; деплой — `scripts/ioainet-sync-portal-html.sh` с чистого дерева.
5. Push обоих репозиториев — `bash scripts/ioainet-github-push.sh` (токен из
   `secrets/github_pat`, 600, gitignored). PR для серверной ветки открывается
   вручную в GitHub UI: у токена нет `Pull requests: write`. Deploy keys не
   используются (удалены из репозиториев).

## Автообновление (сервер и dev-сервер)

- `scripts/ioainet-portal-autosync.sh` + `infra/systemd/ioainet-portal-autosync.service.in`
  и `ioainet-portal-autosync.timer` — systemd-таймер каждые 60с.
- Условия: серверное дерево чистое; HEAD сервера или CRM изменился; для CRM —
  чистый CRM-репозиторий (иначе таймер ждёт, не публикует недоделанное).
- Действия: публикация снимка в `ioainet_io_crm/portal/crm/` (с временным OUT,
  чтобы не пачкать серверные файлы) и автокоммит `portal/` в CRM-репозитории →
  `scripts/ioainet-sync-portal-html.sh` (сборка+тесты в temp, бэкап, выкладка,
  проверки plan+crm/403, тег) → best-effort push обоих репозиториев
  (`scripts/ioainet-github-push.sh`).
- Лог и состояние: `var/portal-autosync.log`, `var/portal-autosync.state`, блокировка
  `var/portal-autosync.lock`. `docs/portal/claims.json` при изменении хешей снимка
  обновляется и коммитится в серверный репозиторий автоматически.
- Установка на сервере или dev-сервере: `bash scripts/ioainet-host-node-setup.sh`
  (Node на хосте), затем `bash scripts/ioainet-portal-autosync-install.sh`
  (нужны node и sudo; сервис работает от владельца рабочего пространства).
- Проверка: `systemctl list-timers ioainet-portal-autosync.timer`,
  `tail -f var/portal-autosync.log`. Остановка/отключение — владельцем через systemd
  (disable --now таймера), затем при необходимости удалить юниты.
- Вручную остаются `npm run portal:build`, `npm run portal:test`, `npm run portal:sync`.

## Выкладка

- Скрипт `scripts/ioainet-sync-portal-html.sh` собирает и тестирует портал в
  temp, бэкапит `/opt/stacks/portal/html` (3 копии), кладёт статику, проверяет
  `plan.html` и `crm/index.html` через тоннель/portal и `403` снаружи.
- SSH-параметры: `SSH_KEY`, `SSH_HOST`, `SSH_PORT`, `SSH_USER`, `KNOWN_HOSTS`.
  Если `SSH_KEY` не задан, скрипт ищет ключ по порядку:
  `secrets/ioainet_server_key` → `/root/ioainet_server_key` →
  `/tmp/ioainet_server_key` → `secrets/ioainet_server_key_rsa`.
  Рабочий ключ к `212.108.82.12:2222` (ed25519, `stratum-host-ioainet-mount`)
  лежит в `secrets/ioainet_server_key` (600, gitignored) этого workspace;
  проверен 27.12.2026: SSH + sudo OK. `var/known_hosts` — известный host key.
- Тег `portal-v<версия>` создаётся после успешной выкладки, если дерево чистое и
  тег ещё не существует. Теги не переписываем.
- CI: `.github/workflows/portal.yml` в этом репозитории не добавлен (правка
  CI-путей агенту запрещена). Шаблон — `docs/portal/portal-ci.example.yml`;
  владелец может положить его в `.github/workflows/portal.yml` через GitHub;
шаблон уже делает checkout `ioainet_io_crm` рядом, чтобы сборка нашла снимок CRM.

## Стандарты

- Факт — на одной канонической странице; остальные ссылаются.
- Секреты — только имена переменных/пути; значения в `secrets/` (600)/env.
- Админ-операции — скриптами, без ИИ; бэкап → проверка → откат.
- Страница без строки реестра и строка без страницы — ошибка сборки.
- Серверное и CRM не смешивать: CRM-проект — `vdovets/ioainet_io_crm`.

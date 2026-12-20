# Сессия 20.12.2026 ~21:20 MSK: Chrome/тоннель, карта Яндекс 360, SMTP, Perplexity всем?, бот Телемоста, VS Code в долги

## Chrome и тоннель
- Причина «Chrome не открывается»: наш headless Chrome (pid 24016, `--headless=new --user-data-dir=C:\ioainet\chrome-core`) держал профиль `chrome-core`; ярлык `core.lnk` с тем же профилем отправлял запрос в уже запущенный headless-процесс, и видимое окно не появлялось. Headless остановлен; профиль свободен. Ярлык `core.lnk` (OneDrive Desktop) запускает Chrome с `--proxy-server=socks5://127.0.0.1:1080 --user-data-dir=C:\ioainet\chrome-core`; SOCKS 1080 даёт SSH-туннель пользователя `ioainet-tunnel.bat` (pid 7740 жив).
- Два bat перенесены в репозиторий `infra/laptop-tunnels/` и скопированы на рабочий стол; стабильные копии для задач — `C:\Users\vdove\ioainet\tunnel-*.bat`; задачи `dsh-laptop-bridge` (Enabled) и `ioainet-pplx-bridge` (Running) запускают их при входе.

## Яндекс 360 (открытые вкладки Yandex Browser)
- Прочитаны вкладки `id.yandex.ru/security/app-passwords` и `oauth.yandex.ru/` через копию профиля Yandex Browser в headless-режиме (CDP), без вывода секретов в чат; оригинальный браузер временно закрыт и восстановлен.
- Секреты: `secrets/yandex_oauth_apps.json` (11 OAuth-приложений: ClientID/Client secret/scopes/redirect) и `secrets/yandex_app_passwords.json` (метаданные 4 паролей приложений; значения Яндекс повторно не показывает — only at creation).
- Подробная карта: `docs/yandex-360-apps-map.md` (11 приложений, 128 scopes, назначение/выводы/пробелы). Ключевое: `ioainet_io_mail` (26 scopes, включая mail:messages.send/mail:smtp), `ioainet_io_bot` (botplatform:read/write), `ioainet_io_telemost` (yamb:all + telemost-api), `ioainet_io_admin/mail_admin/security`, disk+docs, calendar, forms, wiki, metrika+webmaster. Нет Трекера; новый SMTP-пароль и токены доступа ещё нужно получить.
- **Пароли приложений:** существующие 4 (Stratum_ios_caldav, Plane SMTP, Stratum_webdav_disk, ioainet_io_webdav) видны только по именам; plaintext не хранится на странице. Для нового проекта создать `ioainet_smtp` и сохранить при создании.

## SMTP: старый проект vs новый VPS
- Оба VPS — Hostkey B.V. (AS57043): старый 82.23.177.216 (Франкфурт), новый 212.108.82.12 (Амстердам). Старый шлёт напрямую `smtp.yandex.ru:465` паролем приложения; релея нет.
- Hostkey по умолчанию блокирует исходящие SMTP-порты (24/25/387/465/587/2525) на всех VPS; открываются только запросом в поддержку с указанием домена. Новый VPS: SMTP недоступен (timeout/unreachable). Уведомление Kuma сохранено, тест висит; со старого хоста тест на Alert_ioainet_io@stratum.is прошёл.
- Тикет и проверка: `docs/ioainet-hostkey-smtp-ticket.md`. Нужно отправить в Hostkey (домен stratum.is, порты 465/587); альтернатива — T3-релей через старый хост/ноутбук.

## Perplexity и VS Code
- Perplexity в 1MCP теги `ro,perplexity,dsh`: доступен DSH (весь dsh-пресет) и любому MCP-клиенту с этими тегами/токеном; узкий vscode-ro (`tag:docs,tag:thinking`) видит только context7 + sequential-thinking; остальные сервисы проекта (portal/Kuma/etc.) в MCP не ходят. Это политика, а не «всем сервисам автоматически».
- VS Code долг расписан подробно в `docs/ioainet-plan-tree.md` и на портале: Kilo Code/Continue только после аудита; MCP URL `http://mcp-gateway:3050/mcp?preset=vscode-ro` + Bearer из `/opt/stacks/mcp-proxy/secrets/vscode-ro-token`; Yandex/Perplexity не видны; all-scope токен не давать; не устанавливать расширения без проверки.

## Бот Телемоста
- Изучено: Bot API создаётся в `admin.yandex.ru/bot-platform` (токен один раз), base `https://botapi.messenger.yandex.net/bot/v1/`, есть sendText/sendFile/реакции/кнопки/webhook, at-least-once, таймаут webhook 1 с, внешние чаты — по настройке `external_chats_enabled`. План/риски — `docs/ioainet-telemost-bot-plan.md`: отдельный relay-контейнер + NPM-хост без SSO с секретом, быстрый ACK+очередь, внутренний DSH API с узким профилем, HITL-кнопки, алерты Kuma через бота. Следующий шаг — создать бота (нужно «да» и доступ администратора).

## Прочее
- Обновлены docs/портал/chronos; коммит и пуш — в конце сессии. Долги: SMTP Hostkey ticket, Telegram, мониторы code/mcp-gateway, бот Телемоста, VS Code и остальные долги плана.

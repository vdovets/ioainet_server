# Hostkey / доступ к серверу 212.108.82.12

Статус: ждём добавления SSH-ключа и доступа. Приватный ключ — только вне git; в чат/README
не вставлять. Владелец сказал «завести ключ в панель hostkey, Тебе доступ на сайт» — нужно
сделать это в панели/консоли провайдера; у агента пока нет доступа к Hostkey.

## Публичный ключ для панели Hostkey (SSH)

```
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL6xxgapHa3I7jiWjeP0a8UVpAO4repyOTN9PKiolOmM ioainet-server-access-20261219
```
- В панели: «Пользовательское имя» = `ioainet-server-access-20261219`, а в поле ключа — одна строка без бэктиков/переводов строк. Вариант без комментария (если панель ругается на формат):
```
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL6xxgapHa3I7jiWjeP0a8UVpAO4repyOTN9PKiolOmM
```
- Альтернатива для панелей, требующих RSA (`ssh-rsa`): RSA 4096, приватная часть — `secrets/ioainet_server_key_rsa` (gitignored, 600), публичная:
```
ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC9wAnappZXxOgznwNufk+sRxynojba1JXFmMyNvk9/dEBXa9uoTbmCculjijIQ+BtefO0CmtME96l9B58S4vBDI7CS9z+SEBaOUwIP+UIjH/gSKP8eafsROfTE+YlMkUaMn9SP5VhuHxV/WXxCNv7HGeZs9Y2O/T4Zm2Rw7fdoQlVY4/x+tXuzhwe1TbuCNwsUCjhV/RnASxELS1Wqt8BbyTKDN+p/92jm82T/NQykgFP9VAXPuPcXhJqc8IGRlxmLeNPfDZMkZ7HrU0TvHToT9d4CbKMvYENhPyUjfMn4KRgZ4z9s+C2X590hFajsXCl/mjoiRDYsc2qv9jpeEGqTSYKjoz5oCpaA0C4Eq9G6pDr4KFg1ok5cOlDu3hP0ki4TrgQQFfU/0+KucJHv2pN1oppLMRDKhmdmwNVAwAOHqVbRbAA9Jv1G0psJKK0iSbJoPXg1IpU4ZrlpfssGSEIazh6bBY08qXxXYSa8IvKHgoIJ8+1gUs3srqaaHzO8fG5lZGtYsPPuobPY6BoC1r9Hi/BJ04vdHbuGoSrEli3uzvJc0pEtIbeVWjDSJKAMgeNqCDpLmLvSdqvuK1NQ2KbZarC6VfrywkVX+C95RSM/pM8yerc447imO4tfsLR3xtNb07i5Q727N4TSf0c0eP5eJa6Xuz/0o7Ssb+0EzkP2Nw== ioainet-server-access-rsa-20261219
```
- **IP ACL** — это отдельное поле (белый список IP для панели/API-ключа), не поле SSH-ключа. Синтаксис: только IPv4 или CIDR `/0`–`/32`, несколько — через пробел/запятую/точку с запятой; пусто = без ограничений. Исходящий IP агента (проверен 19.12.2026): `82.23.177.216` → в ACL для агента `82.23.177.216/32` (+ свой IP владельца, иначе можно потерять доступ к панели).
- Приватная часть: `/root/ioainet_server_key` (600; вне репозитория; не коммитить).
- Назначение: первичный доступ к новому серверу `212.108.82.12` для hardening и первого
  bootstrap (`portainer`/`nginx`), до перехода на ежедневное управление через Portainer.
- Если ключ утерян/скомпрометирован — удалить его в панели Hostkey/`authorized_keys` и
  сгенерировать новый; не переиспользовать.

## Что сделать владельцу

1. В панели Hostkey (или в консоли сервера) добавить публичный ключ выше для
   пользователя `ioainet` (если пользователь ещё не создан — создать с sudo; не root).
2. Убедиться, что SSH слушает порт **2222** (или сообщить фактический порт), вход по ключу;
   парольный вход отключить после проверки ключа; root-вход запретить.
3. Дать агенту доступ к панели Hostkey **только если нужно** (лучше — владелец сам добавляет
   ключ/открывает доступ, агенту достаточно SSH); если доступ к сайту обязателен — выдать
   через безопасный канал/менеджер паролей, не в чат; включить 2FA.
4. Сообщить: порт SSH, имя пользователя (по умолчанию `ioainet`), и что сервер
   `212.108.82.12` готов; после этого агент проверит `ssh` и сделает первый шаг.

## Что проверит агент после доступа (read-only сначала)

- `hostname`, ОС/ядро, `nproc`, RAM/диск, время/часовой пояс (цель Europe/Moscow).
- `sshd -T`: вход по ключу, `PasswordAuthentication no`, `PermitRootLogin no`, порт 2222;
  UFW/iptables; внешний скан портов IPv4/IPv6 (снаружи только 2222/80/443, пока так решено).
- Docker/Compose версии; свободные порты 80/443/2222/8443/3389/53/2053; нет лишних стеков.
- Наличие/состояние Hostkey snapshot/консоли для отката; затем — hardening по плану.

## Первые стеки (после проверки)

1. `portainer` — только `127.0.0.1`/тоннель, 2FA; управление стеками/контейнерами.
2. `nginx` (Nginx Proxy Manager) — 80/443, админка 81 только loopback/тоннель; сертификаты
   Let's Encrypt; хосты `core`/`dsh`/... — по мере сервисов (`agents` — резерв под идею, не DSH).
3. Дальше — `portal`, `auth`, `tunnel`, `socket-proxy`, `dsh`, `mcp-proxy`, `code` по
   этапам. Правила — [ioainet-operations-rules.md](ioainet-operations-rules.md).

## Безопасность

- Пароли/ключи — не в git/README/чате; ключ 600; 2FA на Hostkey; recovery-коды офлайн.
- Не давать агенту root-пароль/полный доступ без необходимости; SSH-ключ — достаточно.
- Перед изменениями — снапшот у провайдера; после первого доступа — запись в `chronos`.
- Никаких портов VPN/desktop без отдельного решения; 443 не трогать без плана отката.

## Статус 19.12.2026 (вечер, после старта сервера)

- Сервер `212.108.82.12` отвечает на порту **22** (SSH включён, `publickey,password`); порт `2222` закрыт.
- Ключи `/root/ioainet_server_key` (ed25519) и RSA 4096 отклонены сервером для `ioainet` и `root`
  (`Permission denied (publickey,password)`) — ключ в `authorized_keys` сервера не попал.
- Форма **«API ключи и панель управления»** в карточке сервера НЕ содержит выбора SSH-ключа:
  только «Название ключа», «IP ACL», способ уведомления, галочка «Активный» (официальная документация
  https://hostkey.ru/documentation/controlpanel/server_card/apikey/). После сохранения токен показывается один раз.
- **SSH-ключи** — отдельный раздел аккаунта (User Name → SSH Keys), там галочка «Make it the default ssh key».
  Ключ из хранилища применяется при переустановке/создании сервера; на уже установленный сервер — только через консоль.
- Рабочий путь без панели: карточка сервера → «Консоль» → вход `root` (пароль задан при заказе/сбрасывается в карточке) →
  построчно выполнить команды из чата (useradd ioainet, authorized_keys с нашим ключом, sudoers).
- Ожидаемое место токена API для агента: `secrets/hostkey_api_key` (600, gitignored); на 19.12.2026 вечер — файла нет.

## 19.12.2026 ~21:56 MSK — переустановка

- Владелец начал переустановку сервера: выбрана Ubuntu 26.04, при установке вставлен наш ed25519 ключ
  `ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL6xxgapHa3I7jiWjeP0a8UVpAO4repyOTN9PKiolOmM`.
- Пока идёт установка, порты 22/2222/80/443 закрыты. После завершения первым проверить вход
  `root@212.108.82.12:22` по ключу `/root/ioainet_server_key`, затем создать `ioainet` + sudo.
- Промт новой сессии: [sessions/2026-12-19-ioainet-stack-rules-3.md](sessions/2026-12-19-ioainet-stack-rules-3.md).

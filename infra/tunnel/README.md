# Тоннель владельца (Windows → ioainet.io)

## Что нужно
1. Папка, например `C:\ioainet\`.
2. Положить туда два файла:
   - `ioainet-tunnel.bat` (этот каталог репозитория);
   - приватный ключ `ioainet_tunnel_win_ed25519` (на рабочей машине лежит в `secrets/ioainet_tunnel_win_ed25519`; не переименовывать; если скачался как `.txt` — bat сам подхватит).
3. Открытый ключ уже в `authorized_keys` отдельного shell-less пользователя `ioainet-tunnel` на сервере (без sudo/docker; только local forwarding: 9443/81/443/3389 и `*.ioainet.io` 80/443); других шагов на сервере не нужно.

## Запуск (по шагам)
1. Двойной клик по `ioainet-tunnel.bat`.
2. Windows может спросить разрешение для `ssh.exe` — «Разрешить»; окно оставить открытым (оно и есть тоннель, закрытие/`Ctrl+C` = выключить).
3. При первом запуске bat сам ограничит права на файл ключа (`icacls`) и создаст `%USERPROFILE%\.ssh\known_hosts_ioainet`.
4. В окне должно быть: `Portainer: https://127.0.0.1:9443` и т.д., без ошибок.

## Что открывается
- `https://127.0.0.1:9443` — Portainer (самоподписанный TLS: «Дополнительно → Перейти»).
- `http://127.0.0.1:8081` — админка NPM (для Advanced-вставок).
- SOCKS5 `127.0.0.1:1080` — для браузера: `https://core.ioainet.io`, `https://auth.ioainet.io`, `https://infra.ioainet.io` (разрешены только имена `*.ioainet.io` и IP сервера 80/443).
- `127.0.0.1:13389` — RDP, когда будет поднят XRDP (порт 3389 на сервере не публикуется).

## Браузер через SOCKS5
- Firefox: Настройки → Сеть → Ручной прокси → SOCKS-хост `127.0.0.1`, порт `1080`, SOCKS v5, галочка «DNS через SOCKS v5». Для обычного серфинга отключить обратно.
- Chrome/Edge: ярлык с `--proxy-server="socks5://127.0.0.1:1080"` (или расширение-переключатель).
- Проверка из терминала: `curl --socks5-hostname 127.0.0.1:1080 -I https://core.ioainet.io`.
- **Это не VPN и не «интернет-прокси»:** SOCKS5 разрешён только к явному списку хостов ioainet.io (`PermitOpen`/`permitopen`, по 80/443). Обычные сайты через него не откроются («no internet» в браузере с прокси) — это норма; для обычного серфинга прокси отключать. Новый поддомен — добавить в список `scripts/ioainet-ssh-tunnel-setup.sh` и применить (бэкап → reload).

## Вход
1. `https://core.ioainet.io` → редирект на `https://auth.ioainet.io`.
2. Логин/пароль → при первом входе регистрация TOTP (QR-код в аутентификаторе).
3. После 2FA — портал; `https://infra.ioainet.io` — Portainer (после вставки Advanced-конфига infra владельцем в NPM UI).

## Ярлык «core» на рабочем столе (Chrome + SOCKS)
- Скопируйте `core-shortcut.cmd` в папку с bat и ключом (например `C:\ioainet\`).
- Двойной клик по `core-shortcut.cmd` — создаст на рабочем столе ярлык **core** (Chrome с `--proxy-server=socks5://127.0.0.1:1080` и отдельным профилем `C:\ioainet\chrome-core`).
- Запускать ярлык при открытом окне тоннеля; открывайте `https://core.ioainet.io` и `https://infra.ioainet.io`.

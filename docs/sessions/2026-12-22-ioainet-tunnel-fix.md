# Сессия 2026-12-22 03:10–03:25 MSK (ioainet): инцидент «не открывается мост»

## Симптом владельца
- «Не могу открыть мост, соответственно нету подключения к ioainet.io».
- На сервере с 03:10:35 видна принятая publickey-сессия `ioainet-tunnel` с IP владельца: SSH-вход работал, но браузер через SOCKS5 `127.0.0.1:1080` не открывал сайты.

## Причина (воспроизведено)
- sshd `PermitOpen` и authorized_keys `permitopen` содержали шаблон `*.ioainet.io:443` / `*.ioainet.io:80`.
- OpenSSH 10.2p1 (Ubuntu) **не раскрывает шаблоны** в этих списках (в authorized_keys — только литеральные host:port).
- Итог: `-D 1080` (SOCKS) на `core.ioainet.io`, `auth.ioainet.io`, `infra.ioainet.io` получал
  `channel open failed: administratively prohibited`; при этом `-L` на `127.0.0.1:9443` и IP `212.108.82.12:443` работали.
- Внешний ACL NPM `Tunnel only` не при чём: через рабочий SOCKS `core.ioainet.io` сразу даёт `302 → auth.ioainet.io`.

## Исправление
- Скрипт `scripts/ioainet-ssh-tunnel-permitopen-fix.sh`: бэкап → заменить `*.ioainet.io` на явный список активных NPM-хостов (auth, beszel, code, core, dsh, infra, logs, school, status; :80/:443) в `/etc/ssh/sshd_config.d/99-ioainet.conf` и `/var/lib/ioainet-tunnel/.ssh/authorized_keys` → `sshd -t` → reload → тесты → авто-откат.
- Бэкап: `/opt/backups/ssh-tunnel-permitopen-20261222T001509Z` (99-ioainet.conf.before, authorized_keys.before).
- Тесты с ключом устройства: local 9443 HTTP 200; SOCKS core → 302 (на auth), auth → 200, infra → 302; example.com → запрещён (000).
- Обновлён `scripts/ioainet-ssh-tunnel-setup.sh`: вместо шаблонов — тот же явный список (чтобы повторный запуск не сломал снова).

## Что нужно владельцу
1. Закрыть старое окно `ioainet-tunnel.bat` (сессия открыта до фикса, её правила старые) и запустить заново.
2. Открыть `core.ioainet.io` в браузере через SOCKS5 `127.0.0.1:1080` (ярлык core / настройки Firefox).

Простыми словами: мост на сервере открывался, но сервер запрещал браузеру ходить через него на имена `*.ioainet.io` из-за шаблона в SSH-ограничениях, который OpenSSH не понимает. Заменил шаблон на явный список доменов, проверил — сайты через тоннель открываются; перезапусти окно моста на ноутбуке.

Без ИИ: проверки SSH/журналов/портов, правка конфига, перезагрузка sshd, тесты curl — детерминированные команды/скрипт (0 токенов); ИИ — диагностика причины и этот отчёт.

ИИ/математика: рутина — скриптом; ИИ — формулировка причины/итога.

## 03:38 MSK — «no internet» после фикса
- Сервер: исходящий интернет OK (ya.ru 302, github.com 200); новые сессии `ioainet-tunnel` после 03:15 с IP владельца не приходили (мост не перезапускали).
- Через SOCKS владельца проверены все 9 хостов: core/auth/infra/dsh/code/status/logs/beszel → 302/200, school → 401 (норма); ya.ru и google через SOCKS → 000 (запрещены `PermitOpen`).
- Причина «no internet»: SOCKS моста — не VPN, разрешены только хосты ioainet.io; для обычного серфинга прокси надо выключать. Добавлено пояснение в `infra/tunnel/README.md`.

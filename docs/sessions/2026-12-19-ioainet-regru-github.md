# Сессия 2026-12-19 — reg.ru, DNS, desktop/VPN, GitHub и обживание репо

Цель: разобрать выгрузки reg.ru/NPM (без vision), подготовить DNS/почту/вебмастера,
вернуть desktop/VPN в план, подготовить ключи/инструкцию GitHub и красиво обжить репозиторий.

Сделано:
- Извлечены `sites.mhtml` (7 сайтов server297: 31.31.197.48 / IPv6 2a00…:297, PHP 8.4.29),
  `settings.mhtml`, `var_domain.record.csv` (19 записей зоны ioainet.io), `NPM.mhtml`
  (23 Proxy Hosts, #16 отсутствует; другие вкладки не выгружены).
- `docs/ioainet-regru.md`: полный разбор, карта старых NPM-хостов → новых/заглушек,
  пошаговая инструкция reg.ru (почта info@/security@, вебмастер, A-записи, DMARC/DKIM).
- `docs/regru-dns-target.csv` + `scripts/regru-dns-check.mjs`: целевые записи и проверка
  (сейчас ожидаемо 15 FAIL до правок в панели; корень/MX/SPF OK; DMARC отсутствует).
- `docs/ioainet-desktop-vpn.md`, решения 46–48, обновлены stacks/clone-plan/security-access.
- `docs/github-ioainet.md`: deploy key (публичная часть; приватная вне git), fine-grained
  PAT (один репозиторий, 90 дней, полные права в рамках репо), что настрою после ключей.
- Репозиторий: README с обложкой/лого/бейджами/иконками; `assets/stratum/` (все PWA/portal
  ассеты из Stratum); `.github/` шаблоны PR/issue; `SECURITY.md`; `scripts/links-check.mjs`,
  `scripts/github-repo-setup.mjs`; без CI-workflow (правка CI запрещена барьером — позже).
- `billing-ping` решено оставить (19.12; на почту не влияет), описаны резервы `counter`/`desktop`; VPN-имена/порты — в долг (не `vpn`).

Статус:
- На reg.ru ничего не менялось (нужны доступы владельца); на сервере ничего не развёрнуто.
- GitHub: ключ сгенерирован, но не добавлен; PAT не выпущен; push не выполнен.
- Старые заглушки (`ai.stratum.is`, `one.stratum.is`, `stratum.is/www`,
  `stratumuniverse.com/www`, `stratumworld.com/www`) и сайты reg.ru — на старом/reg.ru.
- Desktop/VPN — в плане, режимы/порты на согласовании.

Дальше:
- владелец: info@/security@, вебмастер и 14 A-записей уже сделаны; добавить DMARC `rua`
  (DKIM/DMARC уже есть, billing-ping оставлен); добавить deploy key + выдать PAT; подтвердить
  выбор VPN/WireGuard или Xray, XRDP или Guacamole;
- агент: после ключей — push, `scripts/github-repo-setup.mjs`, social preview вручную;
  после DNS — `node scripts/regru-dns-check.mjs`; обновить analysis по 02–08 (ждёт решений).

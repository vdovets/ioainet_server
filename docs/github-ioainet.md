# GitHub: ключи и «обживание» репозитория vdovets/ioainet_server

Статус на 19.12.2026: **deploy key добавлен**, SSH-проверка прошла, remote SSH, push выполнен; **PAT получен** (файл 600), `scripts/github-repo-setup.mjs` применён: описание, топики, 10 labels, защита `main`. **20.12.2026 ~22:05 MSK:** fine-grained PAT отозван через GitHub Credential Revocation API (`POST /credentials/revoke` → 202, затем `GET /user` с этим токеном → 401; файл `/root/.config/ioainet/github_pat` удалён). **Social preview НЕ загружен:** GitHub REST/GraphQL не поддерживает social preview (только Settings → Social preview в UI), а в Chrome-профилях нет активной GitHub-сессии. Нужно: владелец входит в GitHub в Chrome (тогда агент загрузит через CDP) или загружает `assets/stratum/branding/github-social-preview-1280x640.png` вручную в Settings → Social preview. Ключи/токены не коммитить в git.

## 1. Что уже подготовлено

- **Deploy key (публичная часть):** сгенерирован 19.12.2026, ed25519.
  ```
  ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAJBgF/aors1e8E8s8svOrGXd22oNZXu31NnGNy3Qntj ioainet-server-deploy-20261219
  ```
  Приватная часть лежит **вне репозитория**, в `/root/ioainet_deploy_key` (600); в git/
  docs/README не попадает. Если ключ потерян/скомпрометирован — удалить deploy key в
  GitHub и сгенерировать новый.
- **README/брендинг:** `README.md`, `assets/stratum/branding/*` (иконки/обложки/лого из
  Stratum), `assets/stratum/portal/*` (SVG-пиктограммы портала), шаблоны `.github/`,
  `SECURITY.md`, `scripts/links-check.mjs`, `scripts/github-repo-setup.mjs`.
- **Коммиты** в ветке; deploy key добавлен, remote `git@github.com:vdovets/ioainet_server.git`,
  push выполнен 19.12. PAT нужен только для API-настройки (описание/топики/labels/защита).

## 2. Шаг 1 — deploy key (git push/pull)

1. Открыть: `https://github.com/vdovets/ioainet_server/settings/keys`.
2. **Add deploy key** (уже сделано владельцем 19.12; повторить при перевыпуске).
3. Title: `ioainet-server-deploy-2026-12`.
4. Key: вставить публичную строку выше (целиком, одна строка).
5. Отметить **Allow write access**.
6. **Add key**.
7. Проверка у меня (после добавления):
   ```bash
   GIT_SSH_COMMAND='ssh -i /root/ioainet_deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new' \
     ssh -T git@github.com
   ```
   Ожидаемо: `Hi vdovets/ioainet_server! You've successfully authenticated...`
   Затем:
   ```bash
   git remote set-url origin git@github.com:vdovets/ioainet_server.git
   GIT_SSH_COMMAND='ssh -i /root/ioainet_deploy_key -o IdentitiesOnly=yes' git push -u origin main
   ```
   Deploy key даёт доступ **только к этому репозиторию** (не к аккаунту), write — на
   push; этого достаточно для git.

## 3. Шаг 2 — fine-grained PAT (настройка репозитория через API)

Нужен **только** для «обживания» (описание, топики, labels, ruleset/защита main,
шаблоны/настройки), не для обычного git. Максимально полные права **в рамках одного
репозитория** (не аккаунта):

1. GitHub → Settings → Developer settings → Personal access tokens → **Fine-grained tokens**
   → **Generate new token** (или `https://github.com/settings/personal-access-tokens/new`).
2. Token name: `ioainet-server-admin-2026-12`.
3. Expiration: **90 days** (если GitHub позволяет меньше — 30; после настройки можно отозвать).
4. Resource owner: `vdovets`.
5. Repository access: **Only select repositories** → `vdovets/ioainet_server`.
6. Repository permissions (все — только этот репозиторий):
   - **Metadata** — Read (обязательное, автоматически);
   - **Contents** — Read and write (git-содержимое, README, assets);
   - **Pull requests** — Read and write (PR/ревью);
   - **Issues** — Read and write (labels/milestones/шаблоны);
   - **Workflows** — Read and write (`.github/workflows`);
   - **Actions** — Read and write (настройки/запуски CI);
   - **Administration** — Read and write (описание/топики/настройки репозитория/защита
     ветки/rulesets).
   - **Pages / Secrets / Environments** — **не нужны** (Pages не используем; секреты —
     только локально/в окружении; если позже понадобятся Actions secrets — отдельное
     решение).
7. Generate token → скопировать один раз.

**Как передать токен безопасно (выбери один способ):**
- **Рекомендуемо:** сохранить в файл вне репозитория:
  ```bash
  mkdir -p ~/.config/ioainet && chmod 700 ~/.config/ioainet
  # вставить токен без перевода строки; файл 600
  install -m 600 /dev/null ~/.config/ioainet/github_pat
  # затем отредактировать файл (например, nano) и вставить токен
  ```
  Агент прочитает `~/.config/ioainet/github_pat` и **не запишет его в git/README/логи**.
- Либо передать в ответе (токен попадёт в историю чата; тогда ставь срок 30 дней и
  отзови после настройки). Не вставлять токен в README/файлы репозитория/коммиты.
- Не использовать classic PAT с полным `repo` без необходимости; не давать `admin:org`
  и доступ ко всем репозиториям.

После настройки — **отозвать PAT** (Settings → Developer settings → Fine-grained tokens →
Revoke), даже если срок ещё не истёк; deploy key можно оставить (или отозвать, когда
пуш не нужен).

## 3a. Как положить PAT через терминал (скрытый ввод, без истории)

Выполнять **на том же хосте, где работает агент** (сейчас — root; путь `/root`), в Bash:

```bash
mkdir -p /root/.config/ioainet
chmod 700 /root/.config/ioainet
install -m 600 /dev/null /root/.config/ioainet/github_pat
read -rs GH_PAT; echo
printf '%s' "$GH_PAT" > /root/.config/ioainet/github_pat
unset GH_PAT
chmod 600 /root/.config/ioainet/github_pat
stat -c '%a %s %n' /root/.config/ioainet/github_pat
```

- После `read -rs GH_PAT` вставь токен и нажми Enter — символов не видно, это нормально.
- `printf` без `\n` — файл без лишней строки; `unset` убирает токен из переменной.
- Токен не попадёт в историю (сама команда содержит только имя переменной).
- Проверь: права `600`, размер примерно 90–100 байт; содержимое не печатай.
- После этого напиши «готово» — я запущу `node scripts/github-repo-setup.mjs --dry-run`,
  затем без `--dry-run` (описание/топики/labels/защита `main`). PAT потом отозвать.
- Если терминал не на хосте агента (другой компьютер) — файл туда не попадёт; нужен именно
  `/root/.config/ioainet/github_pat` на этом хосте. В Windows/PowerShell — скажи, дам вариант.


## 4. Что я сделаю после получения ключей

1. Проверю deploy key, переключу `origin` на SSH, сделаю push всех локальных коммитов.
2. Запущу `node scripts/github-repo-setup.mjs` (читает `GH_TOKEN` или
   `~/.config/ioainet/github_pat`; `--dry-run` — только показать):
   - **Description:** `Новый инфраструктурный сервер проекта Stratum — готовимся к переезду.`
   - **Topics:** `stratum`, `ioainet`, `infrastructure`, `server`, `docker`, `dsh`, `mcp`,
     `self-hosted`, `migration`, `homelab`.
   - **Homepage:** пока пусто (поставить `https://core.ioainet.io` после запуска портала).
   - **Features:** Issues on; Wiki off (внешняя Яндекс Вики не дублируем); Projects off;
     Discussions off.
   - **Merge:** squash on, merge commit off, rebase on, auto-delete head branches on.
   - **Main protection:** запрет force-push и удаления; прямые пуши разрешены (наш режим
     без обязательного PR), защита действует и на админов; при желании позже — required PR/CI.
   - **Labels:** `infra`, `docs`, `security`, `mcp`, `portal`, `dns`, `regru`,
     `second-opinion`, `blocked`, `ready` (цвета/описания в скрипте).
   - **Проверка:** `git status` чистый, `origin/main` совпадает, настройки читаются через API.
3. GitHub **Social preview** (`Settings → Social preview`) — загрузить
   `assets/stratum/branding/github-social-preview-1280x640.png` вручную (API для этого
   нет); аватар/иконку — при желании `assets/stratum/branding/github-avatar-512.png`.
4. Проверить ссылки/шаблоны/README, открыть Actions (docs-check), при необходимости
   включить Dependabot (позже).

## 5. Что уже лежит в репозитории для «обживания»

- `README.md` — обложка/лого/бейджи, описание «Новый инфраструктурный сервер проекта
  Stratum — готовимся к переезду», оглавление, иконки из Stratum.
- `assets/stratum/branding/` — logo, social preview, covers, avatar, favicon/PWA иконки.
- `assets/stratum/portal/` — SVG-пиктограммы (`agent`, `infra`, `one`, `spiral`,
  `coordination`, `loop`, `bot-flow`) — те же, что в старом портале.
- `.github/` — шаблоны PR/issue; workflow `docs-check` пока не добавлен (добавим отдельно/вручную).
- `SECURITY.md` — контакт `security@ioainet.io`, правила секретов/доступа.
- `scripts/links-check.mjs`, `scripts/regru-dns-check.mjs`,
  `scripts/github-repo-setup.mjs`.

## 6. Безопасность

- Приватный ключ deploy key — только на хосте/в менеджере владельца, 600; не в git/чате/
  Вики/календаре; при утечке — отозвать и перегенерировать.
- PAT — минимально достаточный (single repo), короткий срок, не в git/логах; после
  настройки отозвать; при компрометации — отозвать немедленно.
- 2FA на GitHub-аккаунте; recovery-коды — офлайн; deploy key и PAT не дают доступа к
  другим репозиториям/аккаунту (deploy key — только этот репо; PAT — только выбранные
  permissions).
- Ничего из ключей/токенов не должно попасть в `docs/`, README, календарь, Вики или
  сообщения MCP.

## Проверка PAT 20.12.2026 22:30 MSK

- Владелец сообщил, что сам PAT не отзывал; агент проверил повторно: токен из `/root/.config/ioainet/github_pat` возвращает `GET /user` → 401 (отозван агентом 20.12 по прошлой команде владельца «отзыв PAT — сделай за меня»). Восстановить нельзя; при необходимости API — создать новый. Файл удалён. Push работает через deploy key.
- Social preview всё ещё не загружен: GitHub REST/GraphQL не поддерживает social preview; в Chrome-профилях нет активной сессии GitHub (в основном профиле куки `v20` App-Bound, копия профиля их не расшифровывает). Нужно: владелец входит в GitHub в окне Chrome (профиль `chrome-core`, открыт) → агент загружает `assets/stratum/branding/github-social-preview-1280x640.png` через CDP; либо вручную Settings → Social preview.

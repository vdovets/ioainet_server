# VS Code-DSH: чек-лист минимального контура (ioainet)

Проверено 28.12.2026 на сервере ioinet (`https://code.ioainet.io/`).
Контур: DSH — основной писатель/оркестратор; code-server — чтение и предложения.

## Проверка (сделано)

- [x] code-server: `codercom/code-server:4.146.0` (pinned digest), контейнер `code` healthy,
  user `1000:1000`, `ReadonlyRootfs=true`, `cap_drop=ALL`, `no-new-privileges`, без `privileged`.
- [x] Сети: только `ioainet_code_net` (NPM+code) и `ioainet_proxy_net`; Portainer `:9443`
  из code недоступен (проверка `curl` → `000`).
- [x] Проект: `/srv/ioainet/volume` → `/home/coder/workspace/ioainet_io`; там же
  `AGENTS.md` и вложенный `ioainet_io_crm` (общий том с DSH — `/srv/ioainet/volume`).
- [x] Расширения: `extensions.json` пустой (ничего не установлено). Реестр и порядок аудита —
  `docs/registries/vscode-plugins.md`; установка только после аудита и с pin версии:
  `code-server --install-extension <id>@<version>`.
- [x] `vscode-ro`: пресет `vscode-ro` в `/opt/stacks/mcp-proxy/config/presets.json` видит только
  теги `docs`/`thinking` (Context7 + sequential-thinking), без Yandex/Perplexity; узкий токен
  `/opt/stacks/mcp-proxy/secrets/vscode-ro-token` (600, ioainet). URL для VS Code:
  `http://mcp-gateway:3050/mcp?preset=vscode-ro`; all-scope токен DSH в VS Code не давать.
- [x] HITL: `hitl-gate` healthy; в `mcp.json` отключены изменяющие инструменты (5 Yandex-серверов),
  остаются 35 мутирующих в allowlist гейта; заявки — `hitl_request`, решения — только
  `sudo /usr/local/sbin/ioainet-hitl.py ...`; «Approve Always» для mutating не выдавать.
- [x] Сценарий «DSH пишет — VS Code читает/предлагает»: файл, созданный DSH в
  `/workspace/ioainet_io/var/`, прочитан в code-server как
  `/home/coder/workspace/ioainet_io/var/` (проверено 28.12.2026).
  Том в code-server смонтирован rw, поэтому «read/propose» пока правило процесса:
  git/память пишет DSH, code-server — только читает и предлагает правки; для жёсткого
  запрета нужен отдельный write-gate/HITL (в долгах).

## Осталось (владелец/следующие сессии)

- [ ] Аудит и установка Kilo Code (единственный визуальный агент) и Continue (по потребности),
  затем GitLens/Error Lens/языковых пакетов — по `docs/registries/vscode-plugins.md`.
- [ ] Закрепить версии/автообновление off, отдельный LLM-ключ и дневной лимит для VS Code.
- [ ] Короткоживущий токен/аудит MCP-вызовов и write-gate для предложений VS Code.
- [ ] Проверить UI после установки расширений и отсутствие секретов в настройках.

## Команды проверки

```bash
# контейнер и сети (на хосте ioinet)
sudo docker inspect code --format 'health={{.State.Health.Status}} image={{.Config.Image}} readonly={{.HostConfig.ReadonlyRootfs}}'
sudo docker inspect code --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'
sudo docker exec -u coder code sh -c 'cat /home/coder/.local/share/code-server/extensions/extensions.json'

# общий проект
ls -la /srv/ioainet/volume/ioainet_io
```

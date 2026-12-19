# infra — рабочая копия compose-стеков ioainet

Источник истины — stack file в Portainer; здесь рабочая копия из Git (см.
`docs/ioainet-operations-rules.md`, правило 7). Каждый образ — фиксированный тег + digest.

## Порядок первого запуска (после SSH-доступа и снапшота)

1. `portainer` — `infra/portainer/docker-compose.yml`: Portainer CE 2.45.6,
   `127.0.0.1:9443` (HTTPS, HTTP отключён), доступ через SSH-тоннель; 2FA, свой admin,
   API-токен агенту (600).
2. `nginx` — `infra/nginx/docker-compose.yml`: NPM 2.17.1, 80/443 наружу, 81 — loopback;
   создаёт сеть `ioainet_net`; Let's Encrypt, свой admin/2FA; внешний скан.
3. `portal` — `infra/portal/docker-compose.yml`: nginx 1.27-alpine, подключён к `ioainet_net`,
   портов наружу нет; NPM-хост `core.ioainet.io` → `http://portal:80`, ACL «Tunnel only»
   до Authelia (этап 3.1).

Digest проверены по Docker Hub 19.12.2026. При обновлении — новый digest, бэкап → проверка → откат.

# Снимок живого сервера offlinenet.io

Дата снимка (UTC): 2026-12-19T11:53:31Z
Хост: `82.23.177.216:2222`, пользователь: `agent`

> Скрипт только читает: контейнеры, сети, монтирования, порты, таймеры. Секреты и env не выводятся.

## Сервер
```
   Static hostname: stratum
         Icon name: computer-vm
           Chassis: vm 🖴
    Virtualization: kvm
  Operating System: Ubuntu 26.04.1 LTS
            Kernel: Linux 7.0.0-48-generic
      Architecture: x86-64
   Hardware Vendor: oVirt
    Hardware Model: RHEL
      Hardware SKU: 8.6.0
  6
                 total        used        free      shared  buff/cache   available
  Mem:            11Gi       5.1Gi       741Mi       287Mi       6.1Gi       6.0Gi
  /dev/mapper/vg65358-root  151G   69G   75G  48% /
```

## Контейнеры (docker ps)
```
  tgbridge-test|stratum/dsh:0.2.2-rc.5-pwm|Up 16 hours|
  beszel-agent|henrygd/beszel-agent:0.21.2|Up 19 hours|
  plane-beat-worker-1|makeplane/plane-backend:stable|Up 19 hours|8000/tcp
  plane-worker-1|makeplane/plane-backend:stable|Up 19 hours|8000/tcp
  plane-api-1|makeplane/plane-backend:stable|Up 19 hours|8000/tcp
  plane-plane-minio-1|pgsty/silo:RELEASE.2026-09-16T00-00-00Z|Up 19 hours|9000/tcp
  plane-migrator-1|makeplane/plane-backend:stable|Up Less than a second|8000/tcp
  spiral-gateway|stratum/dsh:0.2.2-rc.5-pwm3|Up 20 hours|
  memory-index|stratum/dsh:0.2.2-rc.5-pwm3|Up 20 hours|
  dsh|stratum/dsh:0.2.2-rc.5-pwm3|Up 17 hours|
  school|nginx:1.27-alpine|Up 42 hours|80/tcp
  plane-proxy-1|makeplane/plane-proxy:stable|Up 2 days|80/tcp, 443/tcp, 2019/tcp, 443/udp
  plane-live-1|makeplane/plane-live:stable|Up 2 days|3000/tcp
  plane-space-1|makeplane/plane-space:stable|Up 2 days (healthy)|3000/tcp
  plane-admin-1|makeplane/plane-admin:stable|Up 2 days (healthy)|80/tcp, 443/tcp, 2019/tcp, 3000/tcp, 443/udp
  plane-web-1|makeplane/plane-frontend:stable|Up 2 days (healthy)|80/tcp, 443/tcp, 2019/tcp, 3000/tcp, 443/udp
  plane-plane-mq-1|rabbitmq:3.13.6-management-alpine|Up 2 days|4369/tcp, 5671-5672/tcp, 15671-15672/tcp, 15691-15692/tcp, 25672/tcp
  plane-plane-db-1|postgres:15.7-alpine|Up 2 days|5432/tcp
  plane-plane-redis-1|valkey/valkey:7.2.11-alpine|Up 2 days|6379/tcp
  dsh-laptop-proxy-1|node:22-alpine|Up 2 days|
  search-mcp|node:22-alpine|Up 2 days|
  stratum-mcp|node:24-alpine|Up 2 days (healthy)|
  npm|jc21/nginx-proxy-manager:2.17.1|Up 38 hours (healthy)|0.0.0.0:80->80/tcp, [::]:80->80/tcp, 0.0.0.0:443->443/tcp, [::]:443->443/tcp, 81/tcp
  tgbridge|stratum/dsh:0.2.2-rc.5-pwm|Up 44 hours|
  autoheal|willfarrell/autoheal:1.2.0|Up 2 days (healthy)|
  btc-collector|stratum/btc-collector:0.1.2|Up 2 days (healthy)|8080/tcp
  btc-db|timescale/timescaledb:2.31.2-pg17|Up 2 days (healthy)|5432/tcp
  btc-dashboard|stratum/btc-dashboard:0.2.1|Up 2 days (healthy)|8099/tcp
  stt|fd36d1c44e45|Up 2 days (healthy)|9000/tcp
  code|codercom/code-server:4.146.0|Up 2 days|8080/tcp
  counter|python:3.13-slim|Up 2 days (healthy)|
  search|7d1e975e820c|Up 2 days|8080/tcp
  kuma|louislam/uptime-kuma:2.5.12|Up 2 days (healthy)|3001/tcp
  dozzle|amir20/dozzle:v8.14.12|Up 2 days|8080/tcp
  plane-hook|node:22-alpine|Up 2 days (healthy)|
  ingress|node:22-alpine|Up 2 days|
  x-ui|ghcr.io/mhsanaei/3x-ui:v3.12.0|Up 2 days|127.0.0.1:2053->2053/tcp, 0.0.0.0:8443->8443/tcp, [::]:8443->8443/tcp
  portal|nginx:1.27-alpine|Up 2 days|80/tcp
  stub|nginx:1.27-alpine|Up 2 days|80/tcp
  spiral-site|nginx:1.27-alpine|Up 2 days|80/tcp
  beszel|henrygd/beszel:0.21.2|Up 19 hours|8090/tcp
  ollama|ollama/ollama:latest|Up 2 days|172.20.0.1:11434->11434/tcp
  portainer|portainer/portainer-ce:2.45.5|Up 2 days|8000/tcp, 9000/tcp, 9443/tcp
```

## Сети и тома Docker
```
  bridge|bridge
  btc_btc_internal|bridge
  host|host
  none|null
  ollama_default|bridge
  plane_default|bridge
  proxy_net|bridge
  x-ui_xui_net|bridge
  ---
  5be4443dfb448004d556cf30fa00746964ab9b38f3c9daf29c86bc9d709c1c2d
  8f7579e7eee48a112377de2262e46a304e7cc7febe2381a1821b8a646e5448fd
  23bd1f563279280d6f640cfefc94d77efc04165b81e4628fe55eb95bce8deda9
  172ff71ac8cf59e0a605acaa2e93c672920a736bf6a57742b4e9293d17c9d3c0
  c16b98aca099f880d173b7d110ee1190f6eb9efbffd5d50eac70727a816215ad
  cbc435c59ba5664d34318fcefecd44a82c700bc92c7d60d59ab77b6b9068fd71
  ollama_ollama-models
  plane_logs_api
  plane_logs_beat-worker
  plane_logs_migrator
  plane_logs_worker
  plane_pgdata
  plane_proxy_config
  plane_proxy_data
  plane_rabbitmq_data
  plane_redisdata
  plane_uploads
  portainer_data
  search_cache
```

## Монтирования и сети контейнеров (источник -> назначение)
```
  /autoheal|infra|net=proxy_net |bind:/var/run/docker.sock->/var/run/docker.sock 
  /beszel-agent|beszel|net=host |bind:beszel/agent_data->/var/lib/beszel-agent bind:/var/run/docker.sock->/var/run/docker.sock 
  /beszel|beszel|net=proxy_net |bind:beszel/data->/beszel_data 
  /btc-collector|btc|net=btc_btc_internal proxy_net |bind:btc/secrets/collector_password->/run/secrets/db_password 
  /btc-dashboard|btc|net=proxy_net |bind:btc/data->/data 
  /btc-db|btc|net=btc_btc_internal |bind:btc/secrets/db_password->/run/secrets/db_password bind:btc/pgdata->/var/lib/postgresql/data 
  /code|code|net=proxy_net |bind:code/projects->/home/coder/projects bind:code/data->/home/coder/.local/share/code-server 
  /counter|counter|net=proxy_net |bind:counter/app->/app bind:counter/data->/data bind:counter/secrets/counter-salt->/run/secrets/counter-salt 
  /dozzle|monitor|net=proxy_net |bind:/var/run/docker.sock->/var/run/docker.sock 
  /dsh-laptop-proxy-1|dsh|net=proxy_net |bind:dsh/laptop-proxy/index.mjs->/app/index.mjs 
  /dsh|dsh|net=proxy_net |bind:/srv/stratum/volume->/workspace bind:dsh/home->/root/.dsh bind:dsh/secrets->/run/secrets bind:dsh/pwm-config->/root/.config/perplexity-web-mcp bind:dsh/web-entrypoint.sh->/usr/local/bin/web-entrypoint.sh 
  /ingress|ingress|net=proxy_net |bind:/srv/stratum/volume/infra/ingress->/app bind:/srv/stratum/volume->/workspace bind:/srv/stratum/volume/inbox/ingress-keys->/run/secrets/ingress-keys 
  /kuma|monitor|net=proxy_net |bind:monitor/kuma->/app/data 
  /memory-index|dsh|net=proxy_net |bind:/srv/stratum/volume->/workspace 
  /npm|infra|net=proxy_net |bind:infra/npm/data->/data bind:infra/npm/letsencrypt->/etc/letsencrypt 
  /ollama|ollama|net=ollama_default |volume:ollama_ollama-models/_data->/root/.ollama 
  /plane-admin-1|plane|net=plane_default |
  /plane-api-1|plane|net=plane_default |volume:plane_logs_api/_data->/code/plane/logs 
  /plane-beat-worker-1|plane|net=plane_default |volume:plane_logs_beat-worker/_data->/code/plane/logs 
  /plane-hook|plane-hook|net=plane_default proxy_net |bind:plane-hook/app->/app bind:plane-hook/secrets->/run/secrets bind:dsh/secrets/tgbridge.env->/run/secrets-tg/tgbridge.env 
  /plane-live-1|plane|net=plane_default |
  /plane-migrator-1|plane|net=plane_default |volume:plane_logs_migrator/_data->/code/plane/logs 
  /plane-plane-db-1|plane|net=plane_default |volume:plane_pgdata/_data->/var/lib/postgresql/data 
  /plane-plane-minio-1|plane|net=plane_default |volume:5be4443dfb448004d556cf30fa00746964ab9b38f3c9daf29c86bc9d709c1c2d/_data->/data volume:plane_uploads/_data->/export 
  /plane-plane-mq-1|plane|net=plane_default |volume:plane_rabbitmq_data/_data->/var/lib/rabbitmq 
  /plane-plane-redis-1|plane|net=plane_default |volume:plane_redisdata/_data->/data 
  /plane-proxy-1|plane|net=plane_default proxy_net |volume:plane_proxy_config/_data->/config volume:plane_proxy_data/_data->/data 
  /plane-space-1|plane|net=plane_default |
  /plane-web-1|plane|net=plane_default |
  /plane-worker-1|plane|net=plane_default |volume:plane_logs_worker/_data->/code/plane/logs 
  /portainer||net=proxy_net |volume:portainer_data/_data->/data bind:/var/run/docker.sock->/var/run/docker.sock 
  /portal|portal|net=proxy_net |bind:portal/nginx.conf->/etc/nginx/conf.d/default.conf bind:portal/html->/usr/share/nginx/html 
  /school|school|net=proxy_net |bind:school/nginx.conf->/etc/nginx/conf.d/default.conf bind:school/html->/usr/share/nginx/html 
  /search-mcp|search-mcp|net=proxy_net |bind:/srv/stratum/volume/infra/search-mcp->/app bind:search-mcp/data->/data 
  /search|search|net=proxy_net |bind:search/config->/etc/searxng volume:search_cache/_data->/var/cache/searxng 
  /spiral-gateway|dsh|net=proxy_net |bind:dsh/spiral-gateway.config.json->/app/config.json bind:/srv/stratum/volume/infra/spiral-home/gateway/index.mjs->/app/index.mjs bind:dsh/secrets/plane.env->/run/secrets/plane.env 
  /spiral-site|spiral-site|net=proxy_net |bind:spiral-site/html->/usr/share/nginx/html 
  /stratum-mcp|stratum-mcp|net=proxy_net |bind:/srv/stratum/volume/infra/stratum-mcp->/app bind:stratum-mcp/data->/data bind:stratum-mcp/secrets/tokens.json->/run/secrets/tokens.json 
  /stt|stt|net=proxy_net |bind:stt/cache->/root/.cache 
  /stub|stub|net=proxy_net |bind:stub/html->/usr/share/nginx/html 
  /tgbridge-test|tgbridge-test|net=proxy_net |bind:tgbridge-test/app->/app bind:tgbridge-test/data->/data bind:/srv/stratum/volume->/workspace bind:dsh/home->/root/.dsh bind:tgbridge-test/secrets->/run/secrets bind:dsh/secrets->/run/secrets-deepseek 
  /tgbridge|tgbridge|net=proxy_net |bind:tgbridge/app->/app bind:tgbridge/data->/data bind:/srv/stratum/volume->/workspace bind:dsh/home->/root/.dsh bind:tgbridge/secrets->/run/secrets bind:dsh/secrets->/run/secrets-deepseek 
  /x-ui|x-ui|net=x-ui_xui_net |bind:x-ui/db->/etc/x-ui 
```

## Слушающие порты
```
  0.0.0.0:2222
  0.0.0.0:443
  0.0.0.0:80
  0.0.0.0:8443
  127.0.0.1:2053
  127.0.0.1:3389
  127.0.0.53%lo:53
  127.0.0.54:53
  172.20.0.1:11434
  172.20.0.1:8099
  172.20.0.1:8410
  172.20.0.1:8411
  [::]:2222
  [::]:443
  [::]:80
  [::]:8443
```

## UFW
```
  Status: active
  
  To                         Action      From
  --                         ------      ----
  2222/tcp                   ALLOW       Anywhere                  
  80/tcp                     ALLOW       Anywhere                  
  443/tcp                    ALLOW       Anywhere                  
  172.20.0.1 8099/tcp        ALLOW       172.20.0.0/16             
  172.20.0.1 8410/tcp        ALLOW       172.20.0.0/16              # dsh laptop bridge 8410
  172.20.0.1 8411/tcp        ALLOW       172.20.0.0/16              # dsh laptop bridge 8411
  2222/tcp (v6)              ALLOW       Anywhere (v6)             
  80/tcp (v6)                ALLOW       Anywhere (v6)             
  443/tcp (v6)               ALLOW       Anywhere (v6)             
  
```

## Docker daemon.json
```json
  {
    "log-driver": "json-file",
    "log-opts": { "max-size": "10m", "max-file": "3" },
    "live-restore": true,
    "default-address-pools": [
      { "base": "172.20.0.0/16", "size": 24 }
    ]
  }
```

## systemd-таймеры
```
  agents-diet.service
  analytics-refresh.service
  apport-autoreport.service
  apt-daily-upgrade.service
  apt-daily.service
  audit-snapshot.service
  audit.service
  backup-drift.service
  backup-freshness.service
  btc-db-dump.service
  circle.service
  cross-test.service
  debt-sweep.service
  dmarc.service
  dpkg-db-backup.service
  e2scrub_all.service
  first-runs-remind.service
  fstrim.service
  geoip-update.service
  github-cycle.service
  host-pulse.service
  journal-polygon.service
  journal-slot-check.service
  log-watch.service
  logrotate.service
  memory-freshness.service
  memory-search.service
  motd-news.service
  plane-am.service
  plane-db-dump.service
  plane-engine.service
  plane-minio-mirror.service
  plane-pm.service
  plane-reconcile.service
  portal-pulse.service
  pr-behind.service
  registry.service
  restore-drill.service
  savings-weekly.service
  snapd.snap-repair.service
  stratum-antivirus-reminder.service
  stratum-backup.service
  stratum-dispatcher-alert.service
  stratum-dispatcher-collect.service
  stratum-dispatcher-digest.service
  stratum-host-patches.service
  stratum-opt-runtime.service
  stratum-token-rotation.service
  systemd-tmpfiles-clean.service
  tasks-status.service
  trivy-scan.service
  xfs_scrub_all.service
```

## Каталоги стеков
```
  12K	/opt/stacks/search
  40K	/opt/stacks/journal
  40K	/opt/stacks/stratum-mcp
  48K	/opt/stacks/search-mcp
  348K	/opt/stacks/spiral-site
  364K	/opt/stacks/plane-hook
  1.8M	/opt/stacks/school
  3.5M	/opt/stacks/stub
  3.9M	/opt/stacks/code
  5.4M	/opt/stacks/x-ui
  7.4M	/opt/stacks/beszel
  24M	/opt/stacks/portal
  24M	/opt/stacks/tgbridge-test
  28M	/opt/stacks/tgbridge
  35M	/opt/stacks/plane
  43M	/opt/stacks/monitor
  164M	/opt/stacks/infra
  311M	/opt/stacks/btc
  464M	/opt/stacks/stt
  848M	/opt/stacks/counter
  1.7G	/opt/stacks/dsh
```

# DSH Web (dsh.ioainet.io): официальный npm-пакет @deepseek-ai/dsh@0.3.0-rc.4 в тонком контейнере.
# База — официальный node:24.22.3-bookworm-slim (pinned digest); engines DSH: ^24.22.3 || >=26.13.1.
FROM node:24.22.3-bookworm-slim@sha256:873f586f3794f52281bd039bf02c048a0be08fde619338f9941bad1eb6b34530

ENV NODE_ENV=production \
    DSH_HOME=/home/node/.dsh \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    NPM_CONFIG_AUDIT=false

# Минимальный набор инструментов для агента: shell/bash (в образе), git, ripgrep, python3, jq, curl, ps.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates git ripgrep python3 jq procps curl \
 && npm install -g @deepseek-ai/dsh@0.3.0-rc.4 pnpm@10.28.0 --no-audit --no-fund \
 && npm cache clean --force \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /home/node/.dsh /workspace \
 && chmod 755 /root \
 && ln -s /workspace/ioainet_io /root/ioainet_io \
 && chown 1000:1000 /home/node/.dsh /workspace

USER node
WORKDIR /workspace
EXPOSE 3080
# Аргументы web-приложения (--host/--port/--public-url/--trusted-host) задаются в docker-compose.yml.
ENTRYPOINT ["dsh", "--profile", "web"]

# 4.2: 1MCP Agent (официальный образ ghcr.io/1mcp-app/agent:v0.41.0, pinned digest) +
# предустановленный stdio-backend @modelcontextprotocol/server-sequential-thinking@2.2.2.
# Своего кода/шлюза не пишем: 1MCP сам агрегирует MCP-серверы; пакет ставится на сборке,
# чтобы в рантайме не было npx/скачивания из сети (воспроизводимость, pin версии).
# Сборка: docker build --network host -t ioainet/mcp-proxy:0.41.0 infra/mcp-proxy (на сервере).
FROM ghcr.io/1mcp-app/agent:v0.41.0@sha256:d3bc075bb69ae311576a3962bc389f568d678c6862cef3cf6d1f3b5204414a21
# В образе 1MCP уже есть node/npm/curl; ставим только последовательное мышление (лёгкий, без сети/состояния).
RUN npm install -g @modelcontextprotocol/server-sequential-thinking@2.2.2 \
  && npm cache clean --force

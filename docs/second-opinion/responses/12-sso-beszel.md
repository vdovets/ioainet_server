---
id: 12
block: SSO/Beszel — Authelia authz и raw Authorization (PocketBase)
status: получен
request: ../requests/12-sso-beszel.md
received: 2026-12-20 ~20:05 MSK (17:05 UTC)
channel: MCP laptop/sensor_ask (Perplexity Pro, старый gateway; туннель восстановлен)
mode: standard
conversation: fe085fb1-8d97-4660-b4da-e1733825a1fc
quota_left: Pro 200 | Research 20 | Labs 25 | Agent 0 (по ответу)
verified: false (проверено фактами: POST Beszel с cookie + raw token прошёл, Add System создан, verify-core/infra/dsh OK; часть рекомендаций — к выполнению)
---

# Ответ 2 мнения 12 — Authelia authz и raw Authorization (PocketBase/Beszel)

## Ответ (сжато, по смыслу)

**Verdict:** The fix is correct and safe in principle. It's also the documented pattern: Authelia's nginx examples already clear or override headers in the auth_request location. One caveat: it only works if the rest of the subrequest config is right. I answered this from general knowledge and didn't check it against the current Authelia docs.

**Why it works:** `auth_request` subrequests inherit the original request headers. Authelia's authz endpoint parses `Authorization` as a scheme plus credentials, so a raw PocketBase token fails with "scheme is missing". Blanking the header only in the internal location affects the subrequest; the main location still passes the client's original `Authorization` upstream, because `auth_request` doesn't modify the main request's headers.

**Risks:**
- Auth bypass: Authelia now decides purely on the session cookie; any client that sent Basic/Bearer directly to Authelia loses that path.
- Header trust: ensure the main location doesn't forward client-supplied `Remote-User`/`Remote-Groups`; derive them from `auth_request_set` and strip client copies.
- Upstream still validates its own token; two independent layers.
- CSRF: change doesn't add CSRF exposure, but cookie-only gating is inherently CSRF-prone; keep cookie `SameSite=Lax`/`Strict`.
- Caching: don't enable `proxy_cache` on authz; if main location cached, include Cookie/Authorization in cache key or bypass.
- Keep `proxy_pass_request_body off; Content-Length ""`, pass `X-Original-Method`/`X-Original-URL`.
- `auth_request` can't return 302 itself; map 401→redirect for browser routes only; API/XHR should get plain 401.

**Alternatives:** bypass rule for `/api/` (removes SSO from API); move app token to custom header (app changes); split per-path (`/_/` + HTML via Authelia, API via PocketBase auth).

**Verification checks:** POST with valid Authelia cookie + raw Authorization should be 2xx and no "scheme is missing"; same without cookie → 401 and upstream must not receive it; invalid cookie + valid PocketBase token → blocked at proxy; debug/nginx -T confirms upstream gets original Authorization and no forged Remote-User; authz location has `internal;`; test GET/POST/PUT/DELETE/OPTIONS and PocketBase realtime SSE; check cookie flags and no cache headers on authenticated responses.

Routing: auto | pro | standard intent. Reason: Standard query — pro healthy (200/300). Quota: Pro 200 | Research 20 | Labs 25 | Agent 0. Downgraded: No.

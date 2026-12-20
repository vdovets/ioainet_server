#!/usr/bin/env bash
# Ограничение Docker-трафика на хосте ioainet.
# 1) DOCKER-USER (FORWARD): снаружи/из контейнеров — только 80/443 (как раньше).
# 2) Egress-сеть 172.21.0.0/16 (ioainet_mcp_egress_net) — жёсткий backstop (IPv4):
#    - egress-dns 172.21.0.10: только DNS (udp/tcp 53) в публичные адреса;
#    - egress-proxy 172.21.0.11: только TCP 443 в публичные адреса;
#    - perplexity-relay 172.21.0.12: наружу/в private — DROP (ему нужен только host-gateway 172.21.0.1:8410 через INPUT);
#    - любой другой источник из 172.21.0.0/16 — DROP; private/link-local/reserved назначения — DROP.
# 3) INPUT: из 172.21.0.0/16 на хост разрешён только relay (172.21.0.12) -> tcp/8410 на 172.21.0.1 (reverse SSH-туннель Perplexity),
#    остальное (включая 2222/80/443 хоста) — DROP. Ответы established/related — ACCEPT.
# IPv6: сеть ioainet_mcp_egress_net создана с EnableIPv6=false; ip6tables-chain не трогаем.
# Запускается systemd oneshot ioainet-docker-user.service после docker.service (и после ufw).
set -u

SUBNET="172.21.0.0/16"
GW="172.21.0.1"
DNS_IP="172.21.0.10"
PROXY_IP="172.21.0.11"
RELAY_IP="172.21.0.12"

apply_egress_chains() {
  local ipt="$1"
  "$ipt" -w -N IOAINET-EGRESS 2>/dev/null || true
  "$ipt" -w -F IOAINET-EGRESS
  "$ipt" -w -N IOAINET-EGRESS-IN 2>/dev/null || true
  "$ipt" -w -F IOAINET-EGRESS-IN

  # --- FORWARD: egress-сеть ---
  "$ipt" -w -A IOAINET-EGRESS -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  "$ipt" -w -A IOAINET-EGRESS -d 0.0.0.0/8 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 10.0.0.0/8 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 100.64.0.0/10 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 127.0.0.0/8 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 169.254.0.0/16 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 172.16.0.0/12 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 192.168.0.0/16 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 198.18.0.0/15 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 224.0.0.0/4 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -d 240.0.0.0/4 -j DROP
  "$ipt" -w -A IOAINET-EGRESS -s "$DNS_IP/32" -p udp --dport 53 -j ACCEPT
  "$ipt" -w -A IOAINET-EGRESS -s "$DNS_IP/32" -p tcp --dport 53 -j ACCEPT
  "$ipt" -w -A IOAINET-EGRESS -s "$PROXY_IP/32" -p tcp --dport 443 -j ACCEPT
  "$ipt" -w -A IOAINET-EGRESS -s "$RELAY_IP/32" -j DROP
  "$ipt" -w -A IOAINET-EGRESS -j DROP

  # --- INPUT: egress-сеть -> хост ---
  "$ipt" -w -A IOAINET-EGRESS-IN -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  "$ipt" -w -A IOAINET-EGRESS-IN -s "$RELAY_IP/32" -d "$GW/32" -p tcp --dport 8410 -j ACCEPT
  "$ipt" -w -A IOAINET-EGRESS-IN -j DROP
}

apply() {
  local ipt="$1" cmd="$2"
  command -v "$cmd" >/dev/null 2>&1 || return 0
  "$ipt" -w -S DOCKER-USER >/dev/null 2>&1 || "$ipt" -w -N DOCKER-USER 2>/dev/null || return 0
  "$ipt" -w -F DOCKER-USER
  "$ipt" -w -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  "$ipt" -w -A DOCKER-USER -i lo -j ACCEPT
  "$ipt" -w -A DOCKER-USER -i br+ -j ACCEPT
  "$ipt" -w -A DOCKER-USER -i veth+ -j ACCEPT
  "$ipt" -w -A DOCKER-USER -p tcp -m multiport --dports 80,443 -j ACCEPT
  "$ipt" -w -A DOCKER-USER -j DROP

  # Egress backstop только для IPv4-таблицы (сеть egress не имеет IPv6).
  if [ "$ipt" = "/usr/sbin/iptables" ]; then
    apply_egress_chains "$ipt"
    # Jump в DOCKER-USER — первым, иначе широкие -i br+/--dports 80,443 пропустят egress-трафик.
    "$ipt" -w -D DOCKER-USER -s "$SUBNET" -j IOAINET-EGRESS 2>/dev/null || true
    "$ipt" -w -I DOCKER-USER 1 -s "$SUBNET" -j IOAINET-EGRESS
    # Jump в INPUT — первым, до ufw-правил (2222/80/443 Anywhere).
    "$ipt" -w -D INPUT -s "$SUBNET" -j IOAINET-EGRESS-IN 2>/dev/null || true
    "$ipt" -w -I INPUT 1 -s "$SUBNET" -j IOAINET-EGRESS-IN
  fi
}

apply /usr/sbin/iptables iptables
apply /usr/sbin/ip6tables ip6tables
exit 0

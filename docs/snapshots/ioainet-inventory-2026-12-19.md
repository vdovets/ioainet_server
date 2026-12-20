# Инвентаризация ioainet

Дата снимка (UTC): 2026-12-19T20:00:41Z
Хост: `212.108.82.12:22`, пользователь: `root`

> Скрипт только читает: ОС, ресурсы, порты, sshd, ufw, Docker. Секреты и env не выводятся.

> **Решение 20.12.2026:** снимок сохранён в git как исторический (сделан до финальной настройки доступа: тогда SSH был 22/root; сейчас — 2222/ioainet, ключ; актуальные доступы и порты — [ioainet-security-access.md](../ioainet-security-access.md), проверки — `scripts/ioainet-verify-core.sh`). Не использовать как актуальную инструкцию.
## Базовое
21258.example.com
uid=0(root) gid=0(root) groups=0(root)
Linux 21258.example.com 7.0.0-48-generic #48-Ubuntu SMP PREEMPT_DYNAMIC Wed Dec  2 13:12:37 UTC 2026 x86_64 GNU/Linux
PRETTY_NAME="Ubuntu 26.04.1 LTS"
NAME="Ubuntu"
VERSION_ID="26.04"
VERSION="26.04.1 LTS (Resolute Raccoon)"
 21:00:41 up 2 min,  1 user,  load average: 0.27, 0.08, 0.02
Sat Dec 19 21:00:41 CET 2026

## Ресурсы
8
               total        used        free      shared  buff/cache   available
Mem:            30Gi       719Mi        29Gi       4.1Mi       676Mi        29Gi
Swap:          4.0Gi          0B       4.0Gi
Filesystem                Size  Used Avail Use% Mounted on
/dev/mapper/vg21258-root  230G  2.8G  215G   2% /
Filesystem                Size  Used Avail Use% Mounted on
/dev/mapper/vg21258-root  230G  2.8G  215G   2% /
               Local time: Sat 2026-12-19 21:00:41 CET
           Universal time: Sat 2026-12-19 20:00:41 UTC
                 RTC time: Sat 2026-12-19 20:00:42
                Time zone: Europe/Amsterdam (CET, +0100)
System clock synchronized: yes

## Сеть и порты
Netid State  Recv-Q Send-Q        Local Address:Port Peer Address:PortProcess                                                 
udp   UNCONN 0      0                127.0.0.54:53        0.0.0.0:*    users:(("systemd-resolve",pid=2160,fd=19))             
udp   UNCONN 0      0             127.0.0.53%lo:53        0.0.0.0:*    users:(("systemd-resolve",pid=2160,fd=17))             
udp   UNCONN 0      0      212.108.82.12%enp1s0:68        0.0.0.0:*    users:(("systemd-network",pid=2153,fd=34))             
udp   UNCONN 0      0                 127.0.0.1:323       0.0.0.0:*    users:(("chronyd",pid=1213,fd=4))                      
udp   UNCONN 0      0                     [::1]:323          [::]:*    users:(("chronyd",pid=1213,fd=5))                      
tcp   LISTEN 0      4096                0.0.0.0:22        0.0.0.0:*    users:(("sshd",pid=1504,fd=3),("systemd",pid=1,fd=195))
tcp   LISTEN 0      4096          127.0.0.53%lo:53        0.0.0.0:*    users:(("systemd-resolve",pid=2160,fd=18))             
tcp   LISTEN 0      4096             127.0.0.54:53        0.0.0.0:*    users:(("systemd-resolve",pid=2160,fd=20))             
tcp   LISTEN 0      4096                   [::]:22           [::]:*    users:(("sshd",pid=1504,fd=4),("systemd",pid=1,fd=211))

## SSH (эффективный конфиг)
gatewayports no
kbdinteractiveauthentication no
passwordauthentication yes
permitlisten any
permitrootlogin yes
port 22
pubkeyauthentication yes

## UFW

## Docker
docker: нет
compose: нет

## Занятые порты (кратко)
0.0.0.0:22
127.0.0.53%lo:53
127.0.0.54:53
[::]:22

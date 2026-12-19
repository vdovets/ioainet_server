# Инвентаризация ioainet

Дата снимка (UTC): 2026-12-19T21:36:15Z
Хост: `212.108.82.12:22`, пользователь: `root`

> Скрипт только читает: ОС, ресурсы, порты, sshd, ufw, Docker. Секреты и env не выводятся.

## Базовое
ioainet-io
uid=0(root) gid=0(root) groups=0(root)
Linux ioainet-io 7.0.0-22-generic #22-Ubuntu SMP PREEMPT_DYNAMIC Mon May 25 15:54:34 UTC 2026 x86_64 GNU/Linux
PRETTY_NAME="Ubuntu 26.04.1 LTS"
NAME="Ubuntu"
VERSION_ID="26.04"
VERSION="26.04.1 LTS (Resolute Raccoon)"
 22:36:16 up 16 min,  1 user,  load average: 0.03, 0.09, 0.08
Sat Dec 19 22:36:16 CET 2026

## Ресурсы
8
               total        used        free      shared  buff/cache   available
Mem:            30Gi       795Mi        28Gi       4.2Mi       1.2Gi        29Gi
Swap:          5.3Gi          0B       5.3Gi
Filesystem           Size  Used Avail Use% Mounted on
/dev/mapper/hk-root  235G  9.2G  216G   5% /
/dev/mapper/hk-root  235G  9.2G  216G   5% /
               Local time: Sat 2026-12-19 22:36:16 CET
           Universal time: Sat 2026-12-19 21:36:16 UTC
                 RTC time: Sat 2026-12-19 21:36:16
                Time zone: Europe/Amsterdam (CET, +0100)
System clock synchronized: yes

## Сеть и порты
Netid State  Recv-Q Send-Q                      Local Address:Port Peer Address:PortProcess                                                 
udp   UNCONN 0      0                              127.0.0.54:53        0.0.0.0:*    users:(("systemd-resolve",pid=610,fd=18))              
udp   UNCONN 0      0                           127.0.0.53%lo:53        0.0.0.0:*    users:(("systemd-resolve",pid=610,fd=16))              
udp   UNCONN 0      0                           212.108.82.12:68        0.0.0.0:*    users:(("dhcpcd",pid=1621,fd=5))                       
udp   UNCONN 0      0                               127.0.0.1:323       0.0.0.0:*    users:(("chronyd",pid=2253,fd=4))                      
udp   UNCONN 0      0                                   [::1]:323          [::]:*    users:(("chronyd",pid=2253,fd=5))                      
udp   UNCONN 0      0      [fe80::2424:b940:277a:961e]%enp1s0:546          [::]:*    users:(("dhcpcd",pid=1608,fd=5))                       
tcp   LISTEN 0      4096                        127.0.0.53%lo:53        0.0.0.0:*    users:(("systemd-resolve",pid=610,fd=17))              
tcp   LISTEN 0      4096                           127.0.0.54:53        0.0.0.0:*    users:(("systemd-resolve",pid=610,fd=19))              
tcp   LISTEN 0      4096                              0.0.0.0:22        0.0.0.0:*    users:(("sshd",pid=1563,fd=3),("systemd",pid=1,fd=108))
tcp   LISTEN 0      4096                                 [::]:22           [::]:*    users:(("sshd",pid=1563,fd=4),("systemd",pid=1,fd=116))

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
Docker version 29.10.2, build 57d3ebd
Docker Compose version v5.8.1
NAMES     IMAGE     STATUS    PORTS

## Занятые порты (кратко)
0.0.0.0:22
127.0.0.53%lo:53
127.0.0.54:53
[::]:22

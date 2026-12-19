@echo off
chcp 65001 >nul
setlocal EnableExtensions
title ioainet.io - tunnel

rem === Тоннель владельца: Windows -> ioainet (212.108.82.12:2222) ===
rem Положите рядом с этим .bat приватный ключ ioainet_tunnel_win_ed25519
rem (файл без расширения), затем запустите .bat двойным щелчком.
rem Пока открыто окно — тоннель работает; Ctrl+C закрывает.

set "HOST=212.108.82.12"
set "SSH_PORT=2222"
set "SSH_USER=ioainet"
set "KEY=%~dp0ioainet_tunnel_win_ed25519"
rem Если браузер сохранил ключ как .txt — используем его.
if not exist "%KEY%" if exist "%KEY%.txt" set "KEY=%KEY%.txt"

if not exist "%KEY%" (
  echo [ioainet] Не найден ключ: "%KEY%"
  echo [ioainet] Положите файл ioainet_tunnel_win_ed25519 (без .txt) рядом с этим .bat.
  pause
  exit /b 1
)
where ssh >nul 2>nul || (
  echo [ioainet] Не найден клиент OpenSSH. Включите: Параметры ^> Приложения ^> Дополнительные компоненты ^> Клиент OpenSSH.
  pause
  exit /b 1
)

rem Доступ к ключу — только текущему пользователю (требование Windows OpenSSH).
icacls "%KEY%" /inheritance:r /grant:r "%USERDOMAIN%\%USERNAME%:R" >nul 2>nul

rem Известные ключи сервера — отдельный файл, чтобы не трогать основной known_hosts.
set "KH=%USERPROFILE%\.ssh\known_hosts_ioainet"
if not exist "%USERPROFILE%\.ssh" mkdir "%USERPROFILE%\.ssh" >nul 2>nul

echo [ioainet] Ключ: %KEY%
echo [ioainet] Тоннель к %SSH_USER%@%HOST%:%SSH_PORT% ...
echo   Portainer:   https://127.0.0.1:9443
echo   NPM админ:   http://127.0.0.1:8081
echo   core.ioainet.io: через SOCKS5 127.0.0.1:1080
echo   Окно не закрывайте; остановка — Ctrl+C.
echo.

ssh -N -p %SSH_PORT% -i "%KEY%" ^
  -o IdentitiesOnly=yes -o BatchMode=yes -o ExitOnForwardFailure=yes ^
  -o ConnectTimeout=15 -o PreferredAuthentications=publickey ^
  -o ServerAliveInterval=30 -o ServerAliveCountMax=3 ^
  -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="%KH%" ^
  -L 127.0.0.1:9443:127.0.0.1:9443 ^
  -L 127.0.0.1:8081:127.0.0.1:81 ^
  -L 127.0.0.1:8443:127.0.0.1:443 ^
  -D 127.0.0.1:1080 ^
  %SSH_USER%@%HOST%

echo.
echo [ioainet] Тоннель закрыт. Код: %ERRORLEVEL%
echo [ioainet] Если код не 0 — скопируйте текст ошибки выше.
pause

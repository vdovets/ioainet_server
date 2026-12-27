@echo off
chcp 65001 >nul
setlocal EnableExtensions
title ioainet - ярлык core

rem === Создаёт на рабочем столе ярлык "core" (Chrome через SOCKS-тоннель 127.0.0.1:1080) ===
rem Запускать при открытом окне ioainet-tunnel.bat (тоннель должен работать).
rem Ярлык запускает Chrome с отдельным профилем (не мешает обычному Chrome).

set "CHROME=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%LocalAppData%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" (
  echo [ioainet] Chrome не найден в стандартных местах.
  echo Откройте свойства обычного ярлыка Chrome, посмотрите путь в поле "Объект" и впишите его в переменную CHROME в этом файле.
  pause
  exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -Command "$w = New-Object -ComObject WScript.Shell; $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'core.lnk'; $s = $w.CreateShortcut($lnk); $s.TargetPath = '%CHROME%'; $s.Arguments = '--proxy-server=socks5://127.0.0.1:1080 --user-data-dir=C:\ioainet\chrome-core --new-window https://core.ioainet.io'; $s.IconLocation = '%CHROME%,0'; $s.WorkingDirectory = Split-Path '%CHROME%'; $s.Save(); Write-Host ('OK: создан ярлык ' + $lnk + ' -> ' + $s.TargetPath)"

echo.
echo [ioainet] Ярлык "core" на рабочем столе готов. Запускайте его при открытом тоннеле (окно bat).
echo [ioainet] Откроется отдельный Chrome: https://core.ioainet.io / https://infra.ioainet.io
pause

# Туннели Perplexity на ноутбуке (20.12.2026)

Два bat-файла для ручного запуска туннелей (те же копии работают в задачах Windows AtLogOn):

- `tunnel-offlinenet.bat` — старый проект offlinenet: `C:\Users\vdove\dsh\repo\infra\laptop-bridge\laptop\bridge.bat -All` (reverse 172.20.0.1:8410/8411 на старый хост).
- `tunnel-ioainet.bat` — новый проект ioainet: `powershell -File C:\Users\vdove\ioainet\pplx-bridge.ps1 -All` (reverse 172.21.0.1:8410 на новый VPS).

Задачи: `dsh-laptop-bridge` (Enabled) и `ioainet-pplx-bridge` (Running); обе AtLogOn (vdove, Highest, MultipleInstances IgnoreNew), запускают эти же bat-файлы из `C:\Users\vdove\ioainet\`.

Копии для ручного запуска лежат на OneDrive Desktop: `C:\Users\vdove\OneDrive\Desktop\tunnel-offlinenet.bat` и `tunnel-ioainet.bat`.

Важно: если туннель уже запущен задачей, повторный запуск bat может поднять второй ssh-процесс/порт и не всегда безопасен — проверяйте, что туннеля нет (или остановите задачу). На ноутбуке должны быть включены `pwm serve-mcp` (порт 8000) и интернет; для старого проекта — старый хост, для нового — VPS 212.108.82.12.

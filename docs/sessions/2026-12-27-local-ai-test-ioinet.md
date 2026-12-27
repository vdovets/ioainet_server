# 2026-12-27: локальный ИИ на ioinet.io — развёртывание и тест

- Доступ: SSH `ioainet@212.108.82.12:2222`; на сервере пользователь **ioainet** (с «a»). С Windows ключ `C:\Users\vdove\.ssh\ioainet_server_key`. В контейнере агента — `/tmp/ioainet_server_key` (копия `/root/.ssh/ioainet_mount` со старого хоста, 600).
- Сервер: AMD EPYC 9354, 8 vCPU (AVX2/AVX512), 30 GiB RAM, 235 GiB диск, swap 5.3 GiB. 21 контейнер, сумма лимитов ~7.2 GiB RAM / ~9.2 CPU, фактически ~1 GiB.
- Развёрнут Ollama (тот же digest, что на старом хосте: `ollama/ollama@sha256:d7edb565…`, версия 0.40.22) скриптом `scripts/ioainet-ollama-deploy.sh` (проверки → pull → run → API → модели; откат при ошибке):
  - контейнер `ollama`, лимиты **20 GiB RAM / swap 24 GiB / 6 CPU**;
  - сеть `ioainet_net` (DSH видит как `http://ollama:11434`), порт только `127.0.0.1:11434`;
  - том `ioainet_ollama_models`, `OLLAMA_KEEP_ALIVE=30m`, `OLLAMA_MAX_LOADED_MODELS=1`, `OLLAMA_NUM_PARALLEL=1`, `OLLAMA_NUM_THREADS=6`;
  - модели: `bge-m3`, `qwen2.5:1.5b-instruct`.
- Расчёт памяти: 30 − 7.2 (лимиты остальных) − ~2.5 (ОС/docker) ≈ 20 GiB; при 24 GiB сумма 31.2 > 30 — риск OOM. CPU: 6 из 8 ядер, 2 остаются системе и прочим.
- Тест `scripts/ollama-local-test.py` (50 фраз): chat p50 0.89 c, p95 1.44 c, max 3.37 c; JSON 50/50; title 50/50; assignee 48/50; **priority 21/50** (43 из 50 ответов «high» — 1.5B не годится для приоритета; приоритет определять кодом). Эмбеддинги: p50 0.05 c, p95 0.08 c; косинус дублей 0.858, несвязанных 0.514.
- После теста: RAM 4.3/30 GiB, ollama 1.38 GiB/20 GiB, load average 5.03 (спадает), контейнеры живы.
- Откат: `docker rm -f ollama && docker volume rm ioainet_ollama_models`.
- Следующее: выбор LLM (локально Qwen3-4B/8B или внешний ключ), подключение Ollama к CRM-коду.

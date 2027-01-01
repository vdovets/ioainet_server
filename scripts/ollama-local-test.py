#!/usr/bin/env python3
# Локальный тест ИИ на ioinet.io: bge-m3 (эмбеддинги) + qwen2.5:1.5b-instruct (JSON-разбор задач).
# Запуск на сервере: python3 - < scripts/ollama-local-test.py  (или с SSH_KEY/хоста)
# Метрики: p50/p95 времени, валидность JSON, точность assignee/priority, косинусы эмбеддингов.
import json, os, statistics, sys, time, urllib.request

BASE = os.environ.get("OLLAMA_URL", "http://127.0.0.1:11434").rstrip("/")
NAMES = "Анна, Борис, Виктор, Галина"
SYSTEM = (
    "Ты помощник корпоративной системы задач. Извлеки из сообщения одну задачу. "
    "Верни строго JSON: {\"title\": string, \"assignee\": string|null, \"priority\": \"high\"|\"normal\"|\"low\"}. "
    "assignee — только если в тексте есть человек из списка: " + NAMES + ", иначе null. "
    "priority: high — если сказано срочно/важно/приоритет; low — если «потом/не срочно/когда-нибудь»; иначе normal. "
    "title — краткая суть задачи без имени исполнителя. Только JSON, без пояснений."
)

# (фраза, ожидаемый assignee, ожидаемый priority)
CASES = [
    ("Анна, подготовь отчёт по продажам за март", "Анна", "normal"),
    ("Срочно: Борис, перезвони клиенту «Ромашка»", "Борис", "high"),
    ("Виктор, почини принтер в бухгалтерии", "Виктор", "normal"),
    ("Галина, закажи канцелярию на следующую неделю", "Галина", "normal"),
    ("Борис, срочно вышли счёт клиенту", "Борис", "high"),
    ("Анна, напомни мне проверить договор с ООО «Вектор» завтра утром", "Анна", "normal"),
    ("Нужно обновить сайт компании до конца месяца", None, "normal"),
    ("Виктор, посмотри ошибку на сервере — это очень важно", "Виктор", "high"),
    ("Галина, подготовь презентацию для инвесторов к 15 числу", "Галина", "normal"),
    ("Анна, согласуй график отпусков до 20 декабря", "Анна", "normal"),
    ("Борис, когда-нибудь надо разобрать архив документов", "Борис", "low"),
    ("Виктор, срочно исправь баг на главной странице", "Виктор", "high"),
    ("Галина, не срочно, но наведи порядок в папке с договорами", "Галина", "low"),
    ("Подготовить список задач на неделю", None, "normal"),
    ("Анна, отправь письмо поставщику о переносе поставки", "Анна", "normal"),
    ("Борис, закажи билеты на конференцию как можно скорее", "Борис", "high"),
    ("Виктор, придумай новый дизайн корпоративного портала", "Виктор", "normal"),
    ("Галина, срочно предупреди всех об изменении времени встречи", "Галина", "high"),
    ("Анна, потом как-нибудь обнови инструкцию для новых сотрудников", "Анна", "low"),
    ("Виктор, проверь резервные копии сервера сегодня вечером", "Виктор", "normal"),
    ("Галина, составь смету на ремонт офиса", "Галина", "normal"),
    ("Борис, срочно свяжись с юристом по поводу договора", "Борис", "high"),
    ("Анна, нужно к пятнице собрать отзывы клиентов", "Анна", "normal"),
    ("Виктор, это срочно: восстанови доступ к системе", "Виктор", "high"),
    ("Галина, потом сделай закупку кофе в офис", "Галина", "low"),
    ("Нужно проверить счёт от подрядчика, срочно", None, "high"),
    ("Анна, переведи документы на английский язык", "Анна", "normal"),
    ("Борис, не срочно: проведи инвентаризацию склада", "Борис", "low"),
    ("Виктор, настрой VPN для нового сотрудника", "Виктор", "normal"),
    ("Галина, сделай отчёт в приоритете, он слишком долго тянется", "Галина", "high"),
    ("Анна, проверь почту и ответь клиентам до конца дня", "Анна", "normal"),
    ("Борис, срочно позвони в банк", "Борис", "high"),
    ("Виктор, свяжись с провайдером и узнай про сбои", "Виктор", "normal"),
    ("Галина, подготовь договор аренды на подпись", "Галина", "normal"),
    ("Анна, забронируй переговорную на завтра", "Анна", "normal"),
    ("Срочно нужно купить новый ноутбук для отдела продаж", None, "high"),
    ("Борис, по возможности проверь склад до конца недели", "Борис", "normal"),
    ("Виктор, обнови ПО на рабочих компьютерах", "Виктор", "normal"),
    ("Галина, запиши клиента на встречу в четверг", "Галина", "normal"),
    ("Анна, срочно подготовь документы для тендера", "Анна", "high"),
    ("Борис, когда будет время, разбери заявки из формы", "Борис", "low"),
    ("Виктор, срочно отключи доступ уволенному сотруднику", "Виктор", "high"),
    ("Галина, отправь приглашения на корпоратив", "Галина", "normal"),
    ("Анна, потом проверь, почему не работает форма на сайте", "Анна", "low"),
    ("Борис, уточни у клиента сроки оплаты", "Борис", "normal"),
    ("Виктор, закажи новый сервер для тестов", "Виктор", "normal"),
    ("Галина, срочно переделай презентацию к завтрашнему утру", "Галина", "high"),
    ("Нужно согласовать отпуск с руководителем, не срочно", None, "low"),
    ("Анна, срочно исправь опечатку в договоре", "Анна", "high"),
    ("Борис, приготовь краткий отчёт о звонках за день", "Борис", "normal"),
]

DUP_PAIRS = [
    ("подготовь отчёт по продажам", "сделай отчёт о продажах"),
    ("позвони клиенту и уточни сроки", "свяжись с клиентом, уточни сроки"),
    ("почини принтер", "принтер не работает, отремонтируй"),
    ("закажи канцелярию", "купи канцелярские товары"),
    ("отправь приглашения на корпоратив", "разошли приглашения на корпоратив"),
]
UNREL_PAIRS = [
    ("подготовь отчёт по продажам", "почини принтер в бухгалтерии"),
    ("срочно позвони в банк", "закажи канцелярию на неделю"),
    ("настрой VPN для сотрудника", "отправь приглашения на корпоратив"),
    ("составь смету на ремонт офиса", "проверь резервные копии сервера"),
    ("забронируй переговорную на завтра", "проверь ошибку на сервере"),
]


def call(path, payload, timeout=600):
    req = urllib.request.Request(
        BASE + path, data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"}, method="POST")
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    t0 = time.perf_counter()
    with opener.open(req, timeout=timeout) as r:
        body = json.loads(r.read().decode("utf-8"))
    return body, (time.perf_counter() - t0)


def pct(vals, p):
    if not vals:
        return None
    s = sorted(vals)
    k = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
    return s[k]


def cosine(a, b):
    dot = sum(x * y for x, y in zip(a, b))
    na = sum(x * x for x in a) ** 0.5
    nb = sum(x * x for x in b) ** 0.5
    return dot / (na * nb) if na and nb else 0.0


def main():
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(BASE + "/api/version", timeout=30) as r:
        ver = json.loads(r.read().decode("utf-8"))
    with opener.open(BASE + "/api/tags", timeout=30) as r:
        tags = json.loads(r.read().decode("utf-8"))
    print("ollama_version:", ver.get("version"))
    print("models:", [m.get("name") for m in tags.get("models", [])])

    # warm-up
    try:
        call("/api/chat", {"model": "qwen2.5:1.5b-instruct", "stream": False, "format": "json",
                           "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": "тест"}],
                           "options": {"temperature": 0, "num_predict": 100}})
        call("/api/embed", {"model": "bge-m3", "input": "тест"})
    except Exception as e:  # noqa
        print("warmup_error:", e)

    chat_lat = []
    valid = assignee_ok = priority_ok = title_ok = 0
    errors = 0
    details = []
    for phrase, exp_a, exp_p in CASES:
        try:
            body, dt = call("/api/chat", {
                "model": "qwen2.5:1.5b-instruct", "stream": False, "format": "json",
                "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": phrase}],
                "options": {"temperature": 0, "num_predict": 120}})
            chat_lat.append(dt)
            content = body.get("message", {}).get("content", "")
            obj = json.loads(content)
            valid += 1
            t = obj.get("title")
            a = obj.get("assignee")
            p = obj.get("priority")
            if isinstance(t, str) and t.strip():
                title_ok += 1
            if a == exp_a:
                assignee_ok += 1
            if p == exp_p:
                priority_ok += 1
            details.append({"phrase": phrase[:40], "dt": round(dt, 2), "title": t, "assignee": a,
                            "assignee_ok": a == exp_a, "priority": p, "priority_ok": p == exp_p})
        except Exception as e:  # noqa
            errors += 1
            details.append({"phrase": phrase[:40], "error": str(e)[:80]})

    print("chat_total_calls:", len(CASES), "errors:", errors)
    print("chat_latency_s: p50=%.2f p95=%.2f min=%.2f max=%.2f" % (
        pct(chat_lat, 50) or 0, pct(chat_lat, 95) or 0, min(chat_lat) if chat_lat else 0, max(chat_lat) if chat_lat else 0))
    print("json_valid: %d/%d" % (valid, len(CASES)))
    print("title_ok: %d/%d" % (title_ok, len(CASES)))
    print("assignee_ok: %d/%d" % (assignee_ok, len(CASES)))
    print("priority_ok: %d/%d" % (priority_ok, len(CASES)))

    emb_lat = []
    try:
        for phrase, _, _ in CASES:
            _, dt = call("/api/embed", {"model": "bge-m3", "input": phrase})
            emb_lat.append(dt)
        print("embed_latency_s: p50=%.2f p95=%.2f min=%.2f max=%.2f" % (
            pct(emb_lat, 50) or 0, pct(emb_lat, 95) or 0, min(emb_lat) if emb_lat else 0, max(emb_lat) if emb_lat else 0))
        # cosine pairs
        dup, unrel = [], []
        for t1, t2 in DUP_PAIRS:
            (b1, _), (b2, _) = call("/api/embed", {"model": "bge-m3", "input": t1}), call("/api/embed", {"model": "bge-m3", "input": t2})
            dup.append(cosine(b1["embeddings"][0], b2["embeddings"][0]))
        for t1, t2 in UNREL_PAIRS:
            (b1, _), (b2, _) = call("/api/embed", {"model": "bge-m3", "input": t1}), call("/api/embed", {"model": "bge-m3", "input": t2})
            unrel.append(cosine(b1["embeddings"][0], b2["embeddings"][0]))
        print("cosine_duplicates:", [round(x, 3) for x in dup], "mean=%.3f" % (sum(dup) / len(dup)))
        print("cosine_unrelated:", [round(x, 3) for x in unrel], "mean=%.3f" % (sum(unrel) / len(unrel)))
    except Exception as e:  # noqa
        print("embed_error:", str(e)[:200])

    print("---DETAILS---")
    for d in details:
        print(json.dumps(d, ensure_ascii=False))


if __name__ == "__main__":
    main()

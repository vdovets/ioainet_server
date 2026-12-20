#!/usr/bin/env python3
# 4.5+: HITL CLI (вне MCP-канала): список заявок, одобрение/отказ изменяющих MCP-действий.
# Одобряет человек: root или отдельный пользователь hitl-approver (без sudo/агентских прав; SSH forced-command wrapper).
# Заявки создаёт агент через MCP-инструмент hitl_request (hitl-gate); здесь человек видит ПОЛНЫЕ аргументы
# и явно одобряет/отклоняет. Решение пишется в decisions/<id>.json (каталог root:hitl-approvers 775, шлюз читает read-only).
# Использование:
#   sudo /usr/local/sbin/ioainet-hitl.py list
#   sudo /usr/local/sbin/ioainet-hitl.py show <id>
#   sudo /usr/local/sbin/ioainet-hitl.py approve <id>
#   sudo /usr/local/sbin/ioainet-hitl.py deny <id> "причина"
# (пользователь hitl-approver — через SSH forced-command: ssh ... hitl-approver@host list|show|approve|deny)
# Каталог по умолчанию /opt/stacks/mcp-proxy/hitl (переопределяется IOAINET_HITL_DIR).
import datetime
import hashlib
import json
import os
import pwd
import sys
import time
import sys
import time

DATA = os.environ.get("IOAINET_HITL_DIR", "/opt/stacks/mcp-proxy/hitl")
Q = os.path.join(DATA, "queue")
D = os.path.join(DATA, "decisions")
R = os.path.join(DATA, "results")
POLICY = os.path.join(DATA, "policy.json")
ALLOWED_ID = set("0123456789abcdef-")


def canon(v):
    return json.dumps(v, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def sha(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()


def load(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return None


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sanitize(s):
    out = []
    for ch in str(s):
        o = ord(ch)
        if ch in "\n\t" or (o >= 32 and o != 127):
            out.append(ch)
        else:
            out.append("\\u%04x" % o)
    return "".join(out)


def cmd_list():
    if not os.path.isdir(Q):
        print("очередь пуста")
        return 0
    found = False
    for f in sorted(os.listdir(Q)):
        if not f.endswith(".json"):
            continue
        rec = load(os.path.join(Q, f))
        if not rec or rec.get("status") != "pending":
            continue
        found = True
        dec = load(os.path.join(D, rec["id"] + ".json"))
        print("=" * 70)
        print("id: %s  status=%s  created=%s  expires=%s" % (rec["id"], rec["status"], rec.get("created"), rec.get("expiresAt")))
        print("server: %s  tool: %s" % (rec.get("server"), rec.get("tool")))
        print("requester: %s remote=%s forwarded=%s ua=%s" % (rec.get("requester"), rec.get("requesterRemote"), rec.get("requesterForwarded"), str(rec.get("requesterUa", ""))[:120]))
        print("argsHash: %s  policyHash: %s" % (rec.get("argsHash"), rec.get("policyHash")))
        print("решение: %s" % (json.dumps(dec, ensure_ascii=False) if dec else "нет (ждёт человека)"))
        print("args (полностью; контрол-символы экранированы):")
        print(sanitize(json.dumps(rec.get("args", {}), ensure_ascii=False, indent=2, sort_keys=True)))
        print("Одобрить: sudo /usr/local/sbin/ioainet-hitl.py approve %s" % rec["id"])
        print("Отклонить: sudo /usr/local/sbin/ioainet-hitl.py deny %s \"причина\"" % rec["id"])
    if not found:
        print("pending-заявок нет")
    return 0


def cmd_show(rid):
    if not rid or any(c not in ALLOWED_ID for c in rid):
        print("некорректный id", file=sys.stderr)
        return 1
    print(
        json.dumps(
            {
                "queue": load(os.path.join(Q, rid + ".json")),
                "decision": load(os.path.join(D, rid + ".json")),
                "result": load(os.path.join(R, rid + ".json")),
            },
            ensure_ascii=False,
            indent=2,
        )
    )
    return 0


def cmd_decide(cmd, rid, reason=""):
    try:
        approver_name = pwd.getpwuid(os.geteuid()).pw_name
    except KeyError:
        approver_name = ""
    if os.geteuid() != 0 and approver_name != "hitl-approver":
        print("нужен hitl-approver (без sudo) или root", file=sys.stderr)
        return 1
    if not rid or any(c not in ALLOWED_ID for c in rid):
        print("некорректный id", file=sys.stderr)
        return 1
    rec = load(os.path.join(Q, rid + ".json"))
    if not rec:
        print("заявка не найдена", file=sys.stderr)
        return 1
    if rec.get("status") != "pending":
        print("нельзя: status=%s" % rec.get("status"), file=sys.stderr)
        return 1
    pol = load(POLICY)
    if not pol:
        print("policy не читается: %s" % POLICY, file=sys.stderr)
        return 1
    polh = sha(canon(pol))
    if rec.get("policyHash") != polh:
        print("ОТКАЗ: policy изменилась с момента заявки — создайте новую заявку", file=sys.stderr)
        return 1
    cur = sha(canon({"server": rec.get("server"), "tool": rec.get("tool"), "args": rec.get("args", {}), "policyHash": polh}))
    if cur != rec.get("argsHash"):
        print("ОТКАЗ: argsHash не совпадает с аргументами в заявке (подмена аргументов?)", file=sys.stderr)
        return 1
    if time.time() > float(rec.get("expiresAt", 0)):
        print("ОТКАЗ: заявка истекла", file=sys.stderr)
        return 1
    dd = os.path.join(D, rid + ".json")
    if os.path.exists(dd):
        print("решение по заявке уже принято", file=sys.stderr)
        return 1
    approver = os.environ.get("SUDO_USER") or os.environ.get("USER") or "root"
    obj = {
        "decision": "approve" if cmd == "approve" else "deny",
        "approver": approver,
        "decidedAt": now(),
        "argsHash": rec.get("argsHash"),
        "policyHash": polh,
    }
    if cmd == "deny":
        obj["reason"] = reason
    os.makedirs(D, exist_ok=True)
    try:
        fd = os.open(dd, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
    except FileExistsError:
        print("решение по заявке уже принято", file=sys.stderr)
        return 1
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=2)
    os.chmod(dd, 0o644)
    print(("ОДОБРЕНО: " if cmd == "approve" else "ОТКЛОНЕНО: ") + rid + ("" if cmd == "deny" else " — шлюз исполнит в течение ~2с (статус: show)"))
    return 0


def main():
    argv = sys.argv[1:]
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__ or "usage: ioainet-hitl.py list|show <id>|approve <id>|deny <id> [причина]")
        return 0
    cmd = argv[0]
    if cmd == "list":
        return cmd_list()
    if cmd == "show" and len(argv) >= 2:
        return cmd_show(argv[1])
    if cmd == "approve" and len(argv) >= 2:
        return cmd_decide("approve", argv[1])
    if cmd == "deny" and len(argv) >= 2:
        return cmd_decide("deny", argv[1], argv[2] if len(argv) > 2 else "")
    print("usage: ioainet-hitl.py list | show <id> | approve <id> | deny <id> [причина]", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())

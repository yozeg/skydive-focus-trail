"""Deterministic QA peer. No Codex login, models, network or files."""
import json
import sys


def emit(**msg):
    print(json.dumps(msg), flush=True)


emit(state="ready", model="gpt-6.2-sol", tier="ultrafast")
for line in sys.stdin:
    req = json.loads(line)
    rid = req["id"]
    if req.get("op") == "cancel":
        emit(id=rid, state="cancelled")
    else:
        emit(id=rid, state="running")
        emit(id=rid, state="stream", data='{"a":"')
        if req["q"] == "hold":
            continue
        if req["q"] == "echo":
            body = json.dumps(req)
        else:
            body = "Resume #1. Check line heights and notes."
        emit(id=rid, state="done", a=body, ops=["#1"], workers=0, ms=22)

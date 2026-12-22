"""Drive a separate QA board over its real socket and the production MCP bridge."""
import json
from pathlib import Path
import subprocess
import sys
import time

home = Path(sys.argv[1])
assert home.parent == Path("/private/tmp") and home.name.startswith("tbui-")
bootstrap = """import runpy,sys
from pathlib import Path
m=runpy.run_path('Tools/threadbar')
m['request'].__globals__['SOCKET']=Path(sys.argv[1])/'control.sock'
sys.argv=['threadbar','--mcp']
sys.exit(m['main']())"""
p = subprocess.Popen([sys.executable, "-IB", "-c", bootstrap, str(home)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
counter = 0


def rpc(tool, **args):
    global counter
    counter += 1
    packet = dict(id=counter, jsonrpc="2.0", method="tools/call", params=dict(name="threadbar_"+tool, arguments=args))
    p.stdin.write(json.dumps(packet)+"\n")
    p.stdin.flush()
    response = json.loads(p.stdout.readline())
    assert response["id"] == counter and "error" not in response
    return json.loads(response["result"]["content"][0]["text"])


def call(verb, error=None, **args):
    obj = rpc("codex_"+verb, **args)
    if error:
        assert obj.get("error") == error and not obj["ok"], (verb, error, obj)
    else:
        assert obj["ok"] and obj["codex"]["id"] == args["id"], (verb, obj)
        return obj["codex"]


def finish(rid):
    for i in range(60):
        r = call("read", id=rid)
        if r["state"] == "done":
            return r
        time.sleep(0.05)
    raise AssertionError("no terminal frame")


try:
    snapshot = rpc("state")
    assert snapshot["ok"] and snapshot["current"] == 1
    for bad in [{"id":"bad id"}, {"fan":3}, {"ctx":"task"}, {"ctx":"today","task":1}, {"task":-1}, {"q":"  "}]:
        call("send", error="packet", **dict({"id":"bad","q":"x"}, **bad))
    call("send", id="missing", q="echo", ctx="task", task=9999, error="task")
    call("send", id="a0", q="echo", ref="missing", error="ref")
    call("send", id="a0", q="echo")
    first = finish("a0")
    assert "context" not in json.loads(first["a"])
    assert call("send", id="a0", q="echo") == first
    call("send", id="a0", q="other", error="id_conflict")
    call("send", id="a1", q="echo", ctx="task", task=1, ref="a0")
    second = json.loads(finish("a1")["a"])
    assert "Task panel" in second["context"] and "Colors" not in second["context"]
    assert second["previous"]["a"] == first["a"]
    assert call("ack", id="a0")["ack"]
    call("send", id="slow", q="hold")
    call("send", id="b", q="echo", error="busy")
    call("ack", id="slow", error="pending")
    assert call("cancel", id="slow")["state"] == "cancelled"
    assert call("read", id="slow")["state"] == "cancelled"
    assert rpc("state")["revision"] == snapshot["revision"]
    for i in range(14):
        rid="queue"+str(i)
        call("send", id=rid, q="echo")
        finish(rid)
    call("send", id="a0", q="echo", error="expired")
    call("send", id="overflow", q="echo", error="ack_required")
    call("ack", id="slow")
    call("send", id="overflow", q="echo")
    finish("overflow")
    assert rpc("state")["revision"] == snapshot["revision"]
    assert rpc("run", text="/meet Sam Mary")["ok"]
    call("read", id="overflow", error="open_codex")
    print("✓ MCP + socket + coordinator · scopes, retries, references, cancel, ACK, bounded replay and meeting reset")
finally:
    p.stdin.close()
    p.wait(timeout=4)

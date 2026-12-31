"""Run offline. Only synthetic transcripts and temporary source folders."""
import datetime as dt
import json
import os
from pathlib import Path
import sys
import tempfile
import uuid
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import week

end = 1797800000
start = end - 900
secret = "PRIVATE-SENTINEL-DO-NOT-COPY"


def stamp(t):
    return dt.datetime.utcfromtimestamp(t).isoformat() + ".123456789Z"


def codex(role, s, t, phase=None):
    return dict(type="response_item", timestamp=stamp(t), payload=dict(role=role, phase=phase,
                type="message", content=[dict(text=s, type="input_text" if role == "user" else "output_text")]))


def agy(s, t):
    return dict(type="USER_INPUT", source="USER_EXPLICIT", created_at=stamp(t), content=s)


def transcript(path, rows):
    path.parent.mkdir(exist_ok=True, parents=True)
    path.write_text("".join(json.dumps(r) + "\n" for r in rows) + '{"partial"')
    os.utime(path, (end, end))


with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    root = home / "project"
    root.mkdir()
    folder = home / ".codex/sessions/2026/12/21"
    profile = {"sources": ["Codex", "Antigravity", "Antigravity CLI"], "projects": {
        "pilot": dict(aliases=["DesignTeam"], cwd=str(root), topics={"UI": ["layout"]}, reviews="pilot")
    }}
    header = dict(type="session_meta", payload=dict(cwd=str(root), source="desktop"))
    transcript(folder / ("rollout-" + str(uuid.uuid4()) + ".jsonl"), [
        header, codex("user", "pause", start), codex("user", "pause layout " + secret, start+10),
        codex("assistant", secret, start+15, "commentary"), codex("assistant", secret, start+16, "final_answer"),
        codex("user", "resume layout?", start+20), codex("user", "# AGENTS.md " + secret, start+21),
        codex("developer", "ignore " + secret, start+25), codex("user", "after", end+1)])
    transcript(folder / ("rollout-" + str(uuid.uuid4()) + ".jsonl"), [
        dict(type="session_meta", payload=dict(cwd=str(root), source="desktop", parent_thread_id="other")),
        codex("user", "pause", start+30)])
    for client in ["antigravity", "antigravity-cli"]:
        path = home / ".gemini" / client / "brain" / str(uuid.uuid4()) / ".system_generated/logs/transcript.jsonl"
        transcript(path, [agy(("You are an independent read-only advisor. " if client.endswith("cli") else "") +
                              "DesignTeam " + secret, start+5)])
    with patch.object(week, "reviews", return_value=[dict(name="pilot", runs=[
            dict(id=9, finished_at=stamp(start+6), status="failed"),
            dict(id=10, finished_at=stamp(start+8), status="completed")])]):
        value = week.collect(home, profile, ["pilot"], start, end)
    assert not value["issues"], value
    assert value["counts"] == {"Codex":1, "Antigravity":1, "Antigravity CLI":0}
    assert {d["kind"] for d in value["updates"]} == {"pause", "question", "report"}
    assert {d["at"] for d in value["updates"]} == {start+10, start+16, start+20}
    assert all(d["topics"] == ["UI"] for d in value["updates"] if d["kind"] != "report")
    assert secret not in json.dumps(value) and str(root) not in json.dumps(value)
    with patch.object(week, "reviews", side_effect=OSError):
        assert week.collect(home, profile, ["pilot"], end, end)["issues"] == ["Daily Researcher"]
    with patch.object(week, "reviews", return_value=[]):
        assert not week.collect(home, profile, ["pilot"], 0, end + week.SPAN + 1)["updates"]
        assert not week.collect(home, profile, ["other"], start, end)["updates"]

    session = str(uuid.uuid4())
    def claude(role, content, offset, **extra):
        return dict(type=role, timestamp=stamp(start+offset), cwd=str(root), message=dict(content=content), **extra)

    text = dict(type="text", text=secret + " layout?")
    tool = dict(type="tool_result", content="pause " + secret)
    transcript(home / ".claude/projects/private" / (session + ".jsonl"), [
        dict(type="file-history-snapshot"), claude("user", "pause " + secret, 1),
        claude("user", [tool, text], 2, sessionId=session), claude("assistant", [text], 3),
        claude("user", "ignore", 4, isSidechain=True), claude("user", "ignore", 5, isMeta=True),
        claude("user", [tool], 6), claude("assistant", [text, dict(type="tool_use")], 7),
        claude("assistant", [text], 8, sessionId=str(root))])
    value = week.collect(home, dict(sources=["Claude Code"], projects={
        "pilot": dict(cwd=str(root), topics={"UI":["layout"]})}), ["pilot"], start, end)
    assert value["counts"] == {"Claude Code":1} and not value["issues"]
    assert [(d["kind"], d["at"]-start, d["topics"]) for d in value["updates"]] == [
        ("pause", 1, []), ("question", 2, ["UI"]), ("report", 3, ["UI"])]
    assert all(d["ref"] == session for d in value["updates"])
    assert secret not in json.dumps(value) and str(root) not in json.dumps(value)
print("✓ local refresh · rolling window, roles, stop preservation, topics, no raw text, partial source outage")

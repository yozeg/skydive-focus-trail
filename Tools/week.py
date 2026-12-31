#!/usr/bin/env python3
"""Local evidence for a reviewed brief. No transcript text, commands or paths in output."""
import datetime as dt
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import time

SPAN = 7 * 86400
TAIL = 8 * 1024 * 1024
SOURCES = {
    "Codex": ".codex/sessions/*/*/*/rollout-*.jsonl",
    "Claude Code": ".claude/projects/*/*.jsonl",
    "Antigravity": ".gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl",
    "Antigravity CLI": ".gemini/antigravity-cli/brain/*/.system_generated/logs/transcript.jsonl",
}


def epoch(s):
    try:
        # The system Python on macOS accepts only 3 or 6 fractional digits.
        s = re.sub(r"\.(\d+)(?=Z|[+-])", lambda m: "." + m[1][:6].ljust(6, "0"), s)
        d = dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
        return int(d.timestamp()) if d.tzinfo else 0
    except (AttributeError, TypeError, ValueError, OverflowError):
        return 0


def item(source, o):
    if source == "Codex":
        p = o.get("payload", {})
        if o.get("type") != "response_item" or p.get("type") != "message":
            return
        user = p.get("role") == "user"
        if not user and (p.get("role") != "assistant" or p.get("phase") != "final_answer" or
                         p.get("status") not in (None, "completed")):
            return
        s = " ".join(t.get("text", "") for t in p.get("content", [])
                     if t.get("type") in ("input_text", "output_text")).strip()
        if user and s.startswith(("# Files mentioned", "# Files pasted", "# Response annotations")):
            s = s.partition("## My request:")[2]
        stamp = o.get("timestamp")
    elif source == "Claude Code":
        role = o.get("type")
        if o.get("isSidechain") or o.get("isMeta") or role not in ("user", "assistant"):
            return
        user = role == "user"
        content = o.get("message", {}).get("content")
        if user and isinstance(content, str):
            s = content
        elif isinstance(content, list):
            if not user and any(t.get("type") == "tool_use" for t in content):
                return
            s = " ".join(t.get("text", "") for t in content if t.get("type") == "text")
        else:
            return
        stamp = o.get("timestamp")
    else:
        user = o.get("type") == "USER_INPUT" and o.get("source") == "USER_EXPLICIT"
        if not user and (o.get("type") != "PLANNER_RESPONSE" or o.get("source") != "MODEL" or o.get("tool_calls")):
            return
        s = o.get("content") or ""
        if "<SYSTEM_MESSAGE>" in s:
            return
        m = re.search(r"<USER_REQUEST>(.*?)</USER_REQUEST>", s, re.S)
        s = m[1] if m else s
        stamp = o.get("created_at")
    s = s.strip()[:4000]
    if not s or s.startswith(("<", "# AGENTS.md", "This session is being continued", "## Environment")):
        return
    return epoch(stamp), user, s


def intent(s):
    if re.search(r"(?i)\b(stop|cancel|pause|hold|отмен\w*|не надо|не делай|стоп|тормози|отключи|останов\w*)\b", s):
        return "pause"
    if re.search(r"(?i)\b(instead|actually|correction|вместо|переделай|уточню|поменяй|погоди)\b", s):
        return "correction"
    return "question" if s.rstrip().endswith("?") else "request"


def project_for(projects, ref, cwd):
    matches = [k for k, v in projects.items() if ref in v.get("threads", [])]
    if not matches and cwd:
        matches = [k for k, v in projects.items() if v.get("cwd") == cwd]
    return matches[0] if len(matches) == 1 else None


def scan(path, source, projects, since, now):
    codex = source == "Codex"
    claude = source == "Claude Code"
    ref = path.stem if claude else path.stem[-36:] if codex else path.parents[2].name
    if not claude and not re.fullmatch(r"[0-9a-fA-F-]{36}", ref):
        return
    with path.open("rb") as f:
        # Claude files can start with unrelated metadata. Only bind eligible messages.
        head = None if claude else json.loads(f.readline(2_000_000))
        cwd = ""
        if codex:
            p = head.get("payload", {})
            if (head.get("type") != "session_meta" or p.get("source") not in ("vscode", "desktop", "cli")
                    or p.get("parent_thread_id") or p.get("thread_source") not in (None, "user")):
                return
            cwd = p.get("cwd") or ""
        elif not claude:
            first = item(source, head)
            if first and first[2].lower().startswith(("you are an independent", "independent read-only")):
                return
        bound = None if claude else project_for(projects, ref, cwd)
        size = os.fstat(f.fileno()).st_size
        f.seek(max(0, size - TAIL))
        if size > TAIL:
            f.readline(TAIL)
        active, events = False, {}
        for row in f:
            if not row.endswith(b"\n") or len(row) > 2_000_000:
                continue
            try:
                o = json.loads(row)
                msg = item(source, o)
            except (AttributeError, TypeError, ValueError):
                continue
            if not msg:
                continue
            if claude:
                session = o.get("sessionId") or path.stem
                if not isinstance(session, str) or not re.fullmatch(
                        r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", session, re.I):
                    continue
                directory = o.get("cwd") or ""
                if session != ref or (directory and directory != cwd) or not bound:
                    ref, cwd = session, directory
                    bound = project_for(projects, ref, cwd)
            t, user, s = msg
            if user and s.lower().startswith(("you are an independent", "independent read-only", "read and execute the complete repository")):
                return
            if not since < t <= now:
                continue
            active = True
            if not bound and user:
                hits = [k for k, v in projects.items() if any(
                    re.search(r"(?<!\w)" + re.escape(a) + r"(?!\w)", s, re.I) for a in v.get("aliases", []) if len(a) >= 4)]
                if len(hits) == 1:
                    bound = hits[0]
            if bound:
                kind = intent(s) if user else "report"
                slot = "pause" if kind == "pause" else "user" if user else "report"
                # Use the owner's vocabulary only. Never take a label from the message itself.
                topics = [name for name, words in projects[bound].get("topics", {}).items()
                          if any(word.casefold() in s.casefold() for word in words if len(word) >= 2)]
                events[slot] = dict(key=bound, at=t, kind=kind, source=source, ref=ref, topics=topics[:2])
        if active:
            return list(events.values())


def graph(root, rel):
    # Consume only code anchors that are still present in the exact project.
    key = hashlib.sha256(os.fsencode(root)).hexdigest()
    index = Path(tempfile.gettempdir()) / ("graphify-%d" % os.getuid()) / key / "graphify-out/graph.json"
    target = root / rel
    if (not index.is_file() or index.is_symlink() or index.stat().st_uid != os.getuid()
            or index.stat().st_size > 80_000_000 or Path(rel).is_absolute() or ".." in Path(rel).parts
            or not target.is_file() or root not in target.resolve().parents or target.stat().st_mtime > index.stat().st_mtime):
        return []
    if any(n.get("source_file") == rel for n in json.loads(index.read_bytes())["nodes"]):
        return ["Graphify · " + rel]
    return []


def memory(pmem, root, query, now):
    # The executable and search terms come solely from the owner's local profile.
    if (not Path(pmem).is_absolute() or Path(pmem).name != "pmem" or not query.strip()
            or query.startswith("-") or not root.is_dir() or root in (Path.home(), Path("/"))):
        raise ValueError()
    proc = subprocess.run([pmem, "recall", query, "--budget", "500"], cwd=root,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=12, check=True)
    out = []
    for ref, day in re.findall(rb"(?m)^\[([0-9a-f]{12}) \S+ (\d{4}-\d{2}-\d{2}) ", proc.stdout):
        if dt.date.fromtimestamp(now-SPAN) <= dt.date.fromisoformat(day.decode()) <= dt.date.fromtimestamp(now):
            out.append("Project Memory · " + ref.decode() + " · " + day.decode())
    return out[:3]


def reviews():
    # No redirects, external host, browser login or system proxy.
    client = http.client.HTTPConnection("127.0.0.1", 18773, timeout=4)
    try:
        client.request("GET", "/api/state")
        r = client.getresponse()
        if r.status != 200:
            raise ValueError()
        return json.loads(r.read(8_000_000))["projects"]
    finally:
        client.close()


def collect(home, profile, keys, through, now):
    projects = {k:v for k,v in profile["projects"].items() if k in keys}
    since = max(through, now - SPAN)
    counts, updates, anchors, issues = {}, [], {}, set()
    for source in profile.get("sources", []):
        pattern = SOURCES[source]
        if not (home / pattern.split("*")[0]).is_dir():
            issues.add(source)
            continue
        counts[source] = 0
        for path in home.glob(pattern):
            try:
                if path.is_symlink() or path.stat().st_mtime < since:
                    continue
                signals = scan(path, source, projects, since, now)
                if signals is not None:
                    counts[source] += 1
                    updates.extend(signals)
            except (OSError, TypeError, ValueError, AttributeError):
                issues.add(source)
    for key, project in projects.items():
        root = Path(project.get("cwd", "")).resolve()
        refs = []
        if project.get("file") and project.get("cwd"):
            try:
                found = graph(root, project["file"])
                if not found:
                    issues.add("Graphify")
                refs.extend(found)
            except (ValueError, KeyError, OSError, TypeError):
                issues.add("Graphify")
        if project.get("query") and project.get("cwd"):
            try:
                refs.extend(memory(profile["pmem"], root, project["query"], now))
            except (ValueError, OSError, KeyError, subprocess.SubprocessError):
                issues.add("Project Memory")
        if refs:
            anchors[key] = refs
    if any(p.get("reviews") for p in projects.values()):
        try:
            for entry in reviews():
                for key, v in projects.items():
                    if entry["name"] != v.get("reviews"):
                        continue
                    for run in entry["runs"]:
                        t = epoch(run.get("finished_at"))
                        if run["status"] == "completed" and since < t <= now:
                            updates.append(dict(key=key, at=t, source="Daily Researcher", ref=str(int(run["id"])), kind="review"))
        except (KeyError, TypeError, ValueError, OSError, http.client.HTTPException):
            issues.add("Daily Researcher")
    # Keep stop requests visible even if subsequent reports are newer.
    latest = {}
    for d in sorted(updates, key=lambda e: e["at"]):
        group = "pause" if d["kind"] == "pause" else "report" if d["kind"] in ("review", "report") else "user"
        latest[d["key"], group] = d
    return dict(checked=now, counts=counts, anchors=anchors, updates=list(latest.values()), issues=sorted(issues))


def main():
    home = Path.home()
    config = home / "Library/Application Support/Threadbar/weekly-sources.json"
    st = config.lstat()
    if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o077 or st.st_size > 64000:
        raise ValueError()
    profile = json.loads(config.read_text())
    print(json.dumps(collect(home, profile, sys.argv[2:], int(sys.argv[1]), int(time.time()))))


if __name__ == "__main__":
    main()

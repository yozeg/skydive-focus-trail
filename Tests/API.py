"""Full app socket + persistent stdio MCP exercise. Never connect to the personal board."""
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import socket
import statistics
import subprocess
import sys
import time


home = Path(sys.argv[1])
assert home.parent == Path('/private/tmp') and home.name.startswith('tbui-')
loader = importlib.machinery.SourceFileLoader('tb', 'Tools/threadbar')
spec = importlib.util.spec_from_loader(loader.name, loader)
tb = importlib.util.module_from_spec(spec)
loader.exec_module(tb)
tb.SOCKET = home / 'control.sock'
assert tb.request('status')['ok']
# Fragment the request, split Unicode and force the line boundary into a separate read.
def fragmented(pieces):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as peer:
        peer.settimeout(4)
        peer.connect(str(tb.SOCKET))
        for part in pieces:
            peer.sendall(part)
            time.sleep(0.01)
        return json.loads(peer.makefile("rb").readline())


frame = '{"method":"status","text":"☁"}'.encode()
cut = frame.index("☁".encode()) + 1
assert fragmented([frame[:cut], frame[cut:], b" " * (65535 - len(frame)), b"\n"])["ok"]
assert not fragmented([frame, b" " * (65536 - len(frame)), b"\n"])["ok"]
assert fragmented([frame + b"\n" + b'{"method":"bogus"}\n'])["ok"]
print("✓ fragmented UTF-8, exact socket limit and one request per connection")
original = tb.request('state')['items']
initial = tb.request('settings')
revision = initial['revision']
changed = tb.request('run', text=';language fr; theme ocean; width 480; size 110; icons all')
assert changed['ok'] and changed['language'] == 'fr' and changed['appearance']['width'] == 480
assert ';language fr' in tb.request('rules')['instructions']
assert not tb.request('run', text=';width 500; opacity 3')['ok']
assert tb.request('settings')['appearance'] == changed['appearance']
assert tb.request('run', text=initial['styleCommand'])['ok']
assert tb.request('state')['items'] == original and tb.request('settings')['revision'] == revision
print('✓ API settings validate as a unit without touching task data')
guide = tb.request('instructions')
assert guide['ok'] and '/wait 3 >7' in guide['instructions'] and not guide['guideVisible']
assert 'items' not in guide and 'events' not in guide
assert tb.request('guide')['guideVisible']
assert tb.request('status')['visible']
assert tb.request('guide')['guideVisible']
assert tb.request('hide')['guideVisible'] is False
assert tb.request('state')['items'] == original
print('✓ guide API opens once, hides and preserves tasks')
for command in ('/clear', '/reset', '/CLEAR', '/RESET', '/clear confirm'):
    assert not tb.request('run', text=command)['ok']
assert tb.request('state')['items'] == original
print('✓ local API cannot confirm a reset')
assert not tb.request('run', text='#994433 Get nothing')['ok']
assert tb.request('hide')['visible'] is False
item = tb.request('run', text='! Test API')['lastID']
assert tb.request('run', text='=Saved while hidden')['current'] == item
assert tb.request('state')['items'][0]['note'] == 'Saved while hidden'
assert tb.request('history', id=item, limit=1)['events'][0]['source'] == 'API'
assert tb.request('run', text=f'/wait {item} >3 Another task')['current'] == 3
assert tb.request('run', text='/undo')['current'] == item
assert not tb.request('status')['visible']
initial = tb.request('run', text='=Do not duplicate')
retry = tb.request('run', text='=Do not duplicate')
assert retry['duplicate'] and retry['receiptRevision'] == initial['revision'] == retry['revision']
assert retry['undoDepth'] == initial['undoDepth']
assert tb.request('run', text='/undo')['ok']
assert not tb.request('run', text='=Do not duplicate')['duplicate']
for target in (3, item, 3, item):
    response = tb.request('run', text=f'#{target}')
    assert response['current'] == target and not response['duplicate']
handoff = tb.request('run', text='/wait >3')
retry = tb.request('run', text='/wait >3')
assert handoff['current'] == 3 and retry['duplicate'] and retry['revision'] == handoff['revision']
assert tb.request('run', text='/undo')['current'] == item
print('✓ revision, duplicate, retry after undo and fast switch back')
print('✓ hidden app / socket / state / history / handoff / undo')


def measure(method, **params):
    values = []
    for _ in range(21):
        start = time.perf_counter()
        call = dict(params)
        if method == 'run':
            call['text'] += ' ' + str(_)
        response = tb.request(method, **call)
        assert not response.get('duplicate')
        assert response['ok']
        values.append((time.perf_counter()-start) * 1000)
    print(f'✓ {method} (ms, n=21) median={statistics.median(values):.2f} p95={sorted(values)[-2]:.2f}')


measure('state')
measure('run', text='=Test write path')
# Keep this subprocess on the temporary socket. Exercise real JSON-RPC stdin/stdout.
code = """
import runpy, sys
from pathlib import Path
entry = runpy.run_path('Tools/threadbar')['main']
entry.__globals__['SOCKET'] = Path(sys.argv[1]) / 'control.sock'
sys.argv = ['threadbar', '--mcp']
entry()
"""
p = subprocess.Popen([sys.executable, '-c', code, str(home)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)


def rpc(method, **params):
    p.stdin.write(json.dumps(dict(jsonrpc='2.0', id=1, method=method, params=params)) + '\n')
    p.stdin.flush()
    return json.loads(p.stdout.readline())['result']


assert rpc('initialize', protocolVersion='2025-06-18')['protocolVersion'] == '2025-06-18'
tools = {t['name']: t for t in rpc('tools/list')['tools']}
assert len(tools) == 18
assert tools["threadbar_codex_send"]["annotations"]["openWorldHint"]
assert tools["threadbar_codex_read"]["annotations"]["readOnlyHint"]
for verb in ("send", "read", "ack", "cancel"):
    args = {"id": "offline"}
    if verb == "send":
        args["q"] = "This request must not start a model"
    blocked = rpc("tools/call", name="threadbar_codex_" + verb, arguments=args)
    assert blocked["isError"] and "open_codex" in blocked["content"][0]["text"]
assert tools['threadbar_week_import']['annotations']['destructiveHint']
assert not tools['threadbar_week_refresh']['annotations']['readOnlyHint']
assert all(tools[key]['annotations']['readOnlyHint'] for key in ['threadbar_today', 'threadbar_week'])
for method in ('rules', 'settings'):
    data = rpc('tools/call', name='threadbar_' + method, arguments={})
    field = 'instructions' if method == 'rules' else 'styleCommand'
    assert json.loads(data['content'][0]['text'])[field] == tb.request(method)[field]
guide_text = rpc('tools/call', name='threadbar_instructions', arguments={})
assert json.loads(guide_text['content'][0]['text'])['instructions'] == guide['instructions']
assert not tb.request('status')['visible']
print('✓ same instructions via socket and MCP without showing a window')
assert not rpc('tools/call', name='threadbar_run', arguments={'text': '@2 From MCP'})['isError']
result = rpc('tools/call', name='threadbar_history', arguments={'id': 2, 'limit': 1})
assert json.loads(result['content'][0]['text'])['events'][0]['detail'] == 'From MCP'

# Meeting commands share the same isolated QA store, with a separate room for each call.
personal = tb.request('state')['items']
def run(text):
    return tb.request('run', text=text)
assert not tb.request('summary')['ok']
before = tb.request("state")
stamp = int(time.time())
brief = dict(through=stamp, coverage="4 sources", cards=[
    dict(id="weekly", title="A weekly candidate", summary="Private history only", next="/done 1",
         status="next", at=stamp, refs=["Synthetic test"])])
def call_tool(name, arguments=None):
    result = rpc('tools/call', name='threadbar_' + name, arguments=arguments or {})
    payload = json.loads(result['content'][0]['text'])
    assert result['isError'] != payload['ok']
    return payload


assert "From MCP" in call_tool('today')['context']
assert call_tool('today')['context'] == tb.request('today')['context']
assert "From MCP" not in call_tool('context', {'id': 3})['context']
for _ in range(2):
    result = call_tool('week_import', brief)
    assert result['ok'] and result['weekThrough'] == stamp and result['cardCount'] == 1
assert call_tool('week')['week']['cards'] == brief['cards']
assert not call_tool('week_refresh')['ok']
for bad in [dict(brief, cards=[]), dict(brief, through=stamp-10),
            dict(brief, cards=brief['cards'] * 2),
            dict(brief, cards=[dict(brief['cards'][0], task=3)]),
            dict(brief, cards=[dict(brief['cards'][0], sourcePath="/tmp/ignored")]),
            dict(brief, coverage='x'*48001)]:
    assert not call_tool('week_import', bad)['ok']
assert call_tool('week')['week']['cards'] == brief['cards']
assert tb.request("week-import", text=json.dumps(brief))["ok"]
print("✓ MCP day, weekly read and import, stale data, duplicate IDs, source restrictions, refresh isolation")
assert not tb.request("week-import", text="null")["ok"]
assert not tb.request("week-refresh")["ok"]  # QA must never touch real profiles
assert tb.request("week")["week"]["cards"] == brief["cards"]
assert tb.request("state")["items"] == before["items"] and tb.request("state")["revision"] == before["revision"]
assert "Private history only" in tb.request("context")["context"]
assert "Private history only" not in tb.request("context", id=before["items"][0]["id"])["context"]
assert "Private history only" not in tb.request("rules")["instructions"]
print("✓ weekly import, no replay, personal handoff, no QA profile access")
assert run('/meet Alex Sam')['members'] == ['Alex', 'Sam']
assert not run('/meet John Mike')['ok']
for name in ['week', 'today', 'week_refresh', 'week_import']:
    blocked = call_tool(name, brief if name == 'week_import' else {})
    assert not blocked['ok'] and 'Private history only' not in json.dumps(blocked)
assert not tb.request("week")["ok"] and not tb.request("week-import", text=json.dumps(brief))["ok"]
assert "Private history only" not in tb.request("context")["context"]
assert not tb.request('state')['items'] and not tb.request('history')['events']
assert run('! Decisions')['current'] == 1
assert run('/to Sam Text')['lastID'] == 2
assert run('/by Alex I want two options')['current'] == 1
assert run('/join Mary')['members'][-1] == 'Mary'
assert run('/assign 2 Mary')['current'] == 1
assert any(i.get('owner') == 'Mary' for i in tb.request('state')['items'])
assert 'Mary\n• #2 Text' in tb.request('summary')['summary']
assert 'Alex · I want' in tb.request('summary')['summary']
mcp_recap = rpc('tools/call', name='threadbar_summary', arguments={})
assert json.loads(mcp_recap['content'][0]['text'])['summary'] == tb.request('summary')['summary']
before, history = tb.request('state')['items'], tb.request('history')['events']
for tail in ['/to Who Error', '/undo', '/clear', '/end', '/stats', '/context', '/summary', '/help']:
    result = tb.request('batch', text='/to Sam Do not add\n' + tail)
    assert not result['ok'] and 'Line 2' in result['error']
assert before == tb.request('state')['items'] and history == tb.request('history')['events']
batch = rpc('tools/call', name='threadbar_batch', arguments={'text': '/to Sam Deadline\n/by Mary Discussed'})
body = json.loads(batch['content'][0]['text'])
assert not batch['isError'] and body['applied'] == 2 and body['changedIDs'] == [3, 1] and '2/2' in body['receipt']
stats = tb.request('stats', limit=0)['stats']
assert stats['count'] == 1 and stats['sessions'] == [] and stats['totals']['apiCommands'] > 0
assert 'Deadline' not in json.dumps(stats)
retry = run('/to Sam Deadline ;; /by Mary Discussed')
assert retry['duplicate'] and retry['applied'] == 0 and retry['receiptRevision'] == body['revision']
report = rpc('tools/call', name='threadbar_stats', arguments={'limit': 1})
stats_after = json.loads(report['content'][0]['text'])['stats']
assert len(stats_after['sessions']) == 1 and stats_after['totals']['apiCommands'] == stats['totals']['apiCommands']
assert run('/stats')['stats']['count'] == 1
print('✓ scope, privacy, retry and read-only MCP session report')
snapshot = tb.request('context')['context']
assert 'Sam · Deadline' in snapshot and 'Mary · Discussed' in snapshot and 'Test API' not in snapshot
assert 'Discussed' not in tb.request('context', id=3)['context'] and not tb.request('context', id=92)['ok']
assert json.loads(rpc('tools/call', name='threadbar_context', arguments={})['content'][0]['text'])['context'] == snapshot
assert run('/undo')['ok'] and before == tb.request('state')['items']
print('✓ MCP + socket batch, rollback, one undo, team-only context and target scope')
p.stdin.close()
assert p.wait(timeout=4) == 0
print('✓ MCP stdio / initialize / tools / target note / history / meeting recap')
assert run('/summary')['summary'] == tb.request('summary')['summary']
assert 'Discussed' not in run('/summary')['summary']
assert run('/to Sam Agree ;; /to ? Price ;; /by ? Check ;; /by Sam Second')['applied'] == 4
recap = run('/summary')['summary']
assert 'Agree' in recap and 'Confirm assignee' in recap and 'Confirm speaker · Check' in recap and 'Sam · Second' in recap
assert not run('/clear')['ok']
assert run('/end')['visible'] is False
assert personal == tb.request('state')['items']
print('✓ API meeting, summary, ownership, scope and hidden return')

# Daily activity and the weekly brief

Open **Weekly brief** with the calendar and clock icon on the personal panel or its collapsed strip. The first row shows live focus and two independent times. **Reviewed through** is the cutoff for the last human or agent review. **Local check** is when the Mac last looked for changes. Reading the board works offline.

**Context** or `/context` copies the open list, the return trail, pinned steps, today’s recent activity and the weekly brief to the clipboard. A client's `context` request returns the same text without changing the clipboard. Read the current task and interrupted work first. Ask about one next step. Check newer activity before suggesting that anything is complete. The brief can include sensitive work. Use the on-screen view if the clipboard is busy. Copying never sends a message.

- **Focus** selects an existing task. **Add to list** creates a ready task with its suggested plan. It preserves focus and supports a single undo. Source text never runs as a tracker command.
- **Copy sources** copies references for one card. Inspect these when an earlier conclusion conflicts with a recent report. A review or an agent report alone does not establish completion.
- **Refresh local** starts an asynchronous check immediately. A check can be paused or resumed from the header. While the app runs, the first eligible check is due at startup and another is due every 30 minutes. A missed check runs when the personal board is active again. Failed reads keep the last good brief. Individual outages appear by name.
- **Copy web request** copies a request for Codex. Paste it into a trusted session with access to your accounts. This is an explicit request to re-evaluate the last seven days, including web conversations. A background check never opens a browser, signs in, sends text or starts an AI session.

## Today on this Mac

**Today** copies a short activity list. The `today` client command and `threadbar_today` return it in the `context` field without changing the clipboard. The app reads the current personal journal, which keeps the most recent 5,000 events in memory. It selects up to eight eligible events from local midnight through the current time, newest first. A restart reloads the journal. Midnight changes the selection without deleting history.

Task creation, focus switches, interruptions, status changes and notes can appear. Only tasks that are still open qualify. The result omits undone batches, old task names, window links and meeting data. A note preview is capped at 140 characters. An empty day returns an empty string. The separate **Sessions** view measures work across launches. A session can cross midnight.

To contribute, use the same commands that update the board. A compatible client can call `threadbar_run` with `{"text":"@3 Waiting for a reply"}` or `threadbar_batch` with `{"text":"@3 Sent the draft\n#7 Review the test results"}`. Read the live IDs first. This produces a real task event and updates Today automatically. There is no second diary to maintain.

## Populate the brief through MCP

1. Read `threadbar_context` once when resuming work. For a review, also read `threadbar_week` to get the full previous set and its cutoff. Check recent source material only with the owner's permission.
2. Build one complete replacement with 1–24 cards. Preserve still-relevant cards. Use Unix seconds and replace the example timestamps with the real review cutoff and evidence time. Supply the fields directly as arguments, without a file path or an outer text field.
3. Call `threadbar_week_import` once. Confirm `ok`, `weekThrough` and `cardCount`, then read `threadbar_week` again. This changes the reviewed layer only. A proposed next step remains plain text.
4. If a private source profile is configured, `threadbar_week_refresh` requests one local check. Poll `threadbar_week` and inspect `refreshing`, `refreshError` and `week.activity.issues`. A successful request means the check was scheduled. The reviewed text changes only after another import.

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "threadbar_week_import",
    "arguments": {
      "through": 1797894000,
      "coverage": "Reviewed the design thread. No web chats were available.",
      "cards": [{
        "id": "design",
        "title": "Compare the two layouts",
        "at": 1797890000,
        "status": "next",
        "summary": "Both layouts are ready.",
        "next": "Review at a narrow width.",
        "refs": ["Design thread · sample"]
      }]
    }
  }
}
```

The MCP client passes the object through the same local socket as the CLI. File paths, executable names, permission changes and raw source profile fields are outside its import schema. A refresh cannot grant itself access to another project. These four tools are personal only. Meeting context continues to show the shared list.

## Prepare a review

Keep the input file and profile **outside any repository**. Inspect a few final messages per relevant thread and expand only where the result is unclear. Separate user decisions, later corrections, agent reports and advice. Deduplicate repeated reviews. Check a local work product or test before calling a result verified. Keep sources and gaps visible. Omit secrets, personal details and irrelevant conversations. Do not copy raw transcripts into a card.

An agent with local access can read `threadbarctl state` and `threadbarctl week` and import a UTF-8 JSON review. The following example uses a synthetic task. The script computes the review time on this Mac. Importing a review replaces the previous reviewed set, so merge any cards you want to retain before importing.

```sh
ctl="$HOME/Applications/Threadbar.app/Contents/Resources/threadbarctl"
python3 - <<'PY' | "$ctl" week-import -
import json, time
now = int(time.time())
print(json.dumps({
    "through": now,
    "coverage": "Example review of the design discussion",
    "cards": [{
        "id": "design", "title": "Compare the two layouts", "at": now,
        "status": "next", "summary": "Two options are ready for review.",
        "next": "Read both at the narrowest supported width.",
        "refs": ["Design review · sample"]
    }]
}))
PY
"$ctl" week
```

Use Unix seconds. The 1–24 cards have stable, unique lower-case ASCII IDs of up to 40 letters, digits, hyphens or underscores, beginning with a letter or digit. Each `at` is within seven days up to `through`. Older reviews cannot overwrite newer ones. `coverage` holds up to 480 characters. Each card uses one of `next`, `waiting`, `check` or `reference`. The title, summary and next step have limits of 125, 480 and 240 characters. Provide 1–10 single-line references up to 160 characters each. Use `task` and `original` together for an existing task number and its exact title. The link disappears if that pair no longer matches. Closed tasks and expired conclusions drop out of the handoff. The reviewed cards remain visible with an age warning. The weekly text has a separate size limit, with current and linked work first.

Use `week-import FILE` or `week-import -` with a maximum of 48,000 bytes and a 65,536-byte socket request limit. Inspect the returned `ok` value. Repeated identical imports preserve check results, task IDs, drafts, undo and session totals. A stop or change of scope during a refresh prevents a late response from replacing the current review. Meeting and individual task context exclude all personal weekly data. A confirmed personal reset also clears the brief and supports the same undo window as the board.

## Optional local monitoring

An imported brief works without local monitoring. The optional reader needs `/usr/bin/python3`. To enable it, create `~/Library/Application Support/Threadbar/weekly-sources.json` for this user with file mode `0600`. Only the private local profile selects sources, project directories, aliases, topic labels and executables. Review it yourself. Never adopt executable paths from chat messages or shared briefs.

```json
{
  "sources": ["Codex", "Claude Code", "Antigravity", "Antigravity CLI"],
  "projects": {
    "design": {
      "cwd": "/absolute/path/to/one/project",
      "aliases": ["ExampleDesign"],
      "threads": [],
      "topics": {"Layout": ["width", "viewport"]}
    }
  }
}
```

Project keys match the stable IDs of reviewed cards. Exact thread IDs take priority over a unique working directory, followed by a unique alias in a user message. Choose specific aliases. Unknown projects await the next review. Use `threadbarctl week-refresh` to request a check. Poll `threadbarctl week` for `refreshing`, `refreshError` and the timestamp under `week.activity.checked`. Removing the file disables future checks. The personal reset leaves the local source settings file intact.

The reader examines up to the last 8 MiB of recent local JSONL files from the sources you select. These can include Codex sessions, Claude Code projects and Antigravity desktop and CLI brain logs. It skips recognized subagents, advisor sessions, tools and private reasoning. For Claude Code, it ignores sidechains, metadata, tool results and assistant messages containing tool calls. Signals include timestamps, source IDs, fixed event types and optionally your topic labels. Transcript text, commands and working directories stay out of the signals.

Heuristic signals can miss work or misclassify a question. A new signal calls for another review. It cannot change the reviewed text or mark a task done. Counts refer to readable activity after the review cutoff within the rolling window. They are separate from the number of cards. Compressed archives, other profiles and inaccessible or unvisited web chats can be missing.

Optional evidence adapters use the same local profile.

- Add `"file": "src/layout.swift"` to a project to match that exact file with a current local Graphify code index. The reader checks ownership, path and file freshness. It does not build a new index or send code elsewhere.
- For an enrolled project, add `"query": "layout width"` and a top-level `"pmem": "/trusted/absolute/path/to/pmem"`. The reader invokes that local Project Memory executable with `recall` and a 500-token budget. Only recent reference IDs and dates are retained. Enrollment, indexing and synchronization are managed by Project Memory.
- Add `"reviews": "example-project"` to check matching completed runs from a compatible Daily Researcher at `http://127.0.0.1:18773/api/state`. The reader performs one read-only request with no redirects or proxy.

A single private PostgreSQL row holds the review and the latest activity. These reads and writes are independent of the task journal. They require no MCP connection or cloud account. The clipboard, local socket and same-user processes remain part of the trust boundary.

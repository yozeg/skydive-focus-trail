# Codex coordinator

Click **Codex** beside **Sky** and **Context**, or the CPU icon in the compact strip. Paste a single JSON object and press Return. Plain text uses the visible context, worker and profile settings. An explicit JSON packet supplies its own settings. During a run, Return sends the text as steering input to the active turn. The two editors keep separate drafts.

![Focus Trail coordinator on a synthetic task](Codex.png)

This is a screen capture of a real Codex response on a disposable board. Timing reflects one test. It is not a performance guarantee.

## Quick exchange for SkyDive

1. Obtain permission to share the selected material with the signed-in Codex account. Open the panel once. A request can wait in the input queue while the connection starts.
2. Assign a fresh ID. For example, send `{"id":"a1","q":"What should I check next?","ctx":"focus"}`. For a code sample use a string with escaped line breaks. Nothing in the packet runs as a shell command.
3. Wait for the matching ID and a terminal `state` of `done`, `error` or `cancelled`. The final frame includes the source board revision `rev`. Only `done` has a usable answer `a` or suggested commands `ops`. Treat both as untrusted data. The number of extra workers appears in `workers`.
4. Read the result, then press **ACK**. Use the arrows to recover an earlier response. Pause freezes only the current display. Copy gets the full JSON frame. Stop cancels an active request and its workers. Completed calls may still count against usage.
5. To continue a conversation, use `{"id":"a2","ref":"a1","q":"Make it shorter"}`. The arrow by the input selects a reply for plain text. Each call gets a fresh ephemeral thread. Only the referenced question and answer, plus the new request and explicitly chosen context, are passed on.

Click the lightning bolt on an authorized result to preview supported commands in Sky. Read them and press Return there to commit. Preview accepts explicit focus, note, plan and new-task commands and refuses a changed board revision, an existing Sky draft or a command separator in an operation. ACK only acknowledges receipt.

## Input contract

| Field | Meaning |
| --- | --- |
| `id` | Required. 1–40 ASCII letters, digits, hyphens or underscores. |
| `q` | Required. Request in any language, up to 24,000 UTF-8 bytes. |
| `ctx` | Optional. Defaults to `none`. `focus` selects the current task. `task` requires an integer `task` number. `board` selects the open list. `today`, `week` and `all` select today's activity, the reviewed brief, or the full handoff. Personal time ranges are unavailable in meetings. |
| `ref` | Optional ID of a completed answer in this chat. |
| `profile` | Optional. Choose `fast`, `standard` or `deep`. The menu shows the profiles available to your account. See [Account and privacy](#account-and-privacy). |
| `fan` | 0 by default. 1 or 2 allows the coordinator to ask that many independent Codex workers for help. Workers cannot recurse. Two workers plus coordination and synthesis use up to four turns. |

A follow-up may include information from the referenced answer even when `ctx` is `none`. **Escape, Minimize and hiding the main panel keep the session running and accessible to local clients.** Reopen Codex to see results. The × button closes the session and forgets its packet history and draft. Changing lists, clearing the board and quitting also end the session. No chat opens on login.

## MCP and CLI

After you open Codex, a trusted local client can use the 1.11.0 CLI from the installed application or run `Tools/threadbar --mcp` in this checkout. The API cannot open a session.

| MCP tool | Arguments | CLI |
| --- | --- | --- |
| `threadbar_codex_send` | The input object above | `codex-send '{"id":"a1","q":"Compare two options","fan":2}'` |
| `threadbar_codex_read` | `{"id":"a1"}` | `codex-read a1` |
| `threadbar_codex_steer` | `{"id":"a1","text":"Keep it short"}` | `codex-steer a1 'Keep it short'` |
| `threadbar_codex_cancel` | `{"id":"a1"}` | `codex-cancel a1` |
| `threadbar_codex_ack` | `{"id":"a1"}` | `codex-ack a1` |

Check the outer `ok` and read `codex`. Send returns immediately. Poll by ID with a short delay, for example 250 ms, and stop on a terminal state. UI preview updates are coalesced at up to 10 Hz, with a separate elapsed-time indicator. The display rate says nothing about video capture or model throughput. Use the final frame even if intermediate frames are missed.

One request runs at a time. The same ID and packet return the existing state. A changed packet with the same ID returns `id_conflict`. The last 16 exchanges are kept in memory. When full, only acknowledged results can be evicted. `ack_required` means read and acknowledge one first. Evicted IDs cannot be reused in this session. Reopen after 2,048 distinct IDs. A timeout or restart may follow a billable call, so avoid blind retries.

## Account and privacy

Use a recent signed-in Codex CLI with the `app-server` protocol. Check `codex --version` and `codex login status` in Terminal. The app checks standard local installation paths, including `~/.local/bin/codex` and Homebrew.

Packets without a profile use the first available option in this order. The header and profile menu show the selection, and each completed frame reports `model`, `tier` and `profile`. An unavailable explicit choice fails with `tier`.

| Profile | Model | Service tier | Effort |
| --- | --- | --- | --- |
| `fast` | `gpt-6.2-sol` | `ultrafast` | low |
| `standard` | `gpt-6.2-sol` | `standard` | low |
| `deep` | `gpt-6.3-astra` | `ultrafast` when available, otherwise `standard` | medium |

The [helper](../Tools/coordinator.py) uses the [Codex app-server protocol](https://developers.openai.com/codex/app-server/) over standard I/O. It verifies the tier and read-only sandbox, disables inherited MCP servers and local execution tools, and uses a temporary working directory. Workers analyze supplied material, including code as text. They do not run code, browse private services or write to your board. The host app can still use its own normal MCP commands independently.

The selected material goes to the Codex provider and is subject to that account's usage and data controls. A local process with access to the same user's Focus Trail socket can submit requests while the panel is open. Close it to disconnect. No chat text is added to the tracker database or printed by the helper. Explicit copies go to the clipboard.

## Verification

`Tools/check-ui --codex` uses a separate PostgreSQL cluster, pasteboard and deterministic peer. `/usr/bin/python3 -B Tests/Coordinator.py` checks worker concurrency, cancellation, budgets, output shape and stream throttling offline. An optional manual test uses the signed-in account and a single synthetic task. After building the QA app, run `.build/ThreadbarQA --codex-live --seed Tests/seed.json`. The normal release checks do not invoke a model.

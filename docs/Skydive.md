# Using Focus Trail with Skydive

[One-time setup prompt](Skydive-Setup.txt) · [Codex coordinator](Codex.md) · [Eight rules](Skydive-rules.txt) · [Complete command reference](Skydive.txt) · [Meeting script](Skydive-Meeting.txt)

Focus Trail is designed specifically for **Skydive**, the agent in ChatGPT. The intended workflow is conversational. Skydive records switches and notes in **Sky**, Focus Trail’s dedicated editor, then checks the visible receipt. When a task slips out of focus, the strip and return card help Skydive [bring it back with its last note](../README.md#pick-up-where-you-left-off).

Every action also has a [manual path](../README.md#manual-controls). The [local client and MCP bridge](../README.md#local-api-and-mcp) serve compatible clients separately.

## Setup

1. Open Focus Trail's sliders icon, or enter `;settings`. Select the language in which the agent should read its instructions.
2. Under **Set up Skydive**, choose **Copy Skydive instructions**. The same block is available from **? → Copy rules**. It uses the registered shortcuts on this Mac, with button fallbacks. It contains no board content.
3. In the desktop version examined for this project, use **ChatGPT → Settings → Integrations → Skydive → Custom instructions → Edit**. Append the marked block after existing instructions and save. If the editor is unavailable or the text will not fit, leave existing preferences intact and paste the rules in the current session instead. [Skydive guide](https://learn.chatgpt.com/docs/features/skydive)
4. Reopen to verify the block appears once. Changing the language later does not edit ChatGPT preferences. Copy the block again to update it.

The full-screen **? → All commands** reference can include meeting names. **Context** includes open work, recent notes, today's activity and any personal weekly brief. Use **Weekly brief → Today** to copy just the recent timeline. Connected agents can [write a reviewed brief through MCP](Weekly.md#populate-the-brief-through-mcp). Always check the destination before pasting. Keep standing instructions separate from data or messages.

## Starting from recent work

Read the live focus and interrupted tasks on the strip. Click the calendar icon for **Weekly brief**. The first line shows the current task, the last review and the last local check. If these disagree, prefer the current board and ask for clarification. Suggest a single useful next step. A delivered build can still be waiting for feedback. Confirm intent before closing anything.

**Refresh local** looks for recent activity without opening web tabs. **Copy web request** places a review request on the clipboard for a trusted Codex session. Only use this when the owner requests a new review. If the clipboard holds important content, read the cards on screen. No user data belongs in the reusable instructions.

[Weekly sources and import instructions](Weekly.md)

## A short operating routine

At the beginning of work, after a break and when the topic changes, check the active list, ID, plan and red reminders. Use actual task numbers. A quick clarification can be saved with `@3 Recheck this later`, while `#3 Check the reply` changes focus and adds a note. `/wait 3 >7 Check licenses` also sets a reason for leaving #3. Undo restores both rows.

Press **Ctrl+Shift+Space** for a single line, then Enter. A previous quick draft is set aside. Check that the correct editor is active. When a row action has already selected a target, enter the content only. If a draft is visible, preserve it. For several lines use **Ctrl+Shift+S**, then paste once.

```text
#3 Review
/plan . Run the checks
@7 Follow up tomorrow
```

Both editors [color the draft](../README.md#sky-mode) while you type or paste. In `/pause 3 >7 Check licenses`, amber applies to #3 and green applies to #7, including its note. In `/wait 3 ;; @7 Follow up`, blue marks the wait and violet marks the note. Use the IDs and receipt to verify the change.

**Enter** saves the batch and keeps Sky active. **Shift+Enter** adds a line. **Cmd+Enter** saves and returns to the previous work window. **Esc** leaves the editor. Drafts are separate and last only while the application runs. An error leaves the batch editable and identifies the failing line. Check the receipt and the latest event before retrying a write. The eight-second retry guard is limited to the running app.

Use the chain icon for optional window suggestions. Focus Trail waits for the user to confirm a suggested switch. A timer, the strip and instructions can remind a person or an agent, but the app never starts a Skydive session on its own.

## At the end of work

Open the chart icon or enter `/stats` on its own. Review [session history](../README.md#session-history) with the user. Only press **End session** if asked. The next successful task command starts another session. In a meeting, the report stays scoped to that meeting.

## Appearance by request

For “make the panel wider, enlarge the text and use an ocean color scheme”, type the following line into the regular command field or Sky, then press Enter.

```text
;theme ocean; width 500; size 115; accent #7DD3FC
```

Use a separate line for appearance, outside task batches. The preview and **Copy settings command** are available in **Appearance**. See the [complete ranges](../README.md#appearance-and-language). A local client can read `settings`, apply a command with `run` and reread `settings`. It does not need to focus a window.

## Meetings on one Mac

Open the meeting before sharing your screen. Use the roster shown on the panel. A name filters the list and the plus sign beside it creates an assignment. `/to Sam Review the layout` keeps the shared focus. `/by Alex Two sizes` records the speaker. `/assign 3 -` makes a task shared. `/to ?` and `/by ?` followed by text flag uncertainty.

The [meeting examples](Skydive-Meeting.txt) assume explicit names. The original review found microphone input documented, but could not establish that the agent gets a separate Zoom audio track or reliably identifies speakers. Check attribution and recap before sharing. **End and hide** keeps the private board out of view. Stop sharing before opening it.

## How the connection works

SkyDive can drive the macOS panel with shortcuts, accessible buttons and text commands. Focus Trail waits for commands. It does not start the agent, record audio, or install a hidden prompt. The local API and MCP server are available to clients you set up separately. Check the receipt in the active list after every write.

## Reproducing the examples

The [development checks](../README.md#development) use synthetic tasks, a separate PostgreSQL cluster and a private pasteboard. They exercise the editor and the local client. End-to-end response times depend on the agent and connection.

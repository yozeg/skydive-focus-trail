# Using Focus Trail with Skydive

**1.11.0 (build 15) · macOS 26+**

[One-time setup](Skydive-Setup.txt) · [Eight rules](Skydive-rules.txt) · [Command reference](Skydive.txt) · [Meeting script](Skydive-Meeting.txt) · [Codex](Codex.md) · [ChatGPT Dots](Dots.md)

**Sky** is the Focus Trail command editor. **Skydive** is the separate ChatGPT agent that can operate it. The local [CLI and MCP bridge](../README.md#local-api-and-mcp) are optional. Focus Trail never starts a Skydive session or records audio.

## Choose instructions

Open **Appearance** with the sliders button or `;settings`. Choose the language, then select a preset under **Set up Skydive**. Copying a preset replaces the clipboard with instructions free of task data.

| Preset | How to use it |
| --- | --- |
| OpenAI Skydive | Choose **Copy Skydive instructions**. The guide’s **Copy rules** and the menu bar copy the same eight rules with local shortcut substitutions. |
| Freefall / DeskDive / BlueSki | Copy the GUI routine for agents that can operate the visible panel. Verify shortcuts and receipts in your client. |
| Codex & Claude Code (MCP) | Start with `threadbar_resume` or the read-only `threadbar://` resources. Supply a unique `op` and current `expectedRev` for edits. Reuse the same `op` for identical retries. |
| ChatGPT Dots | Follow the [reviewed clipboard workflow](Dots.md) with the short card or a Context copy. |

If available, open **ChatGPT → Settings → Integrations → Skydive → Custom instructions → Edit**. Append the marked block, updating any earlier copy in place. Keep the rest of the instructions intact. Save and reopen to verify. If the editor is unavailable or the text will not fit, paste the rules into the intended session. Changing language later does not update ChatGPT preferences. [Skydive guide](https://learn.chatgpt.com/docs/features/skydive)

## Resume and record work

At the start of work and after breaks, read the live IDs on the selected list. Enter `/resume` alone for a four-line clipboard card with the focus, return trail, questions and next step. Hidden notes are omitted. **Context** includes notes and, on the personal list, today’s activity and any weekly review. The clipboard icon on one task limits the copy to that task. **All commands** can contain the meeting roster. Review each copy before sharing.

The [weekly brief](Weekly.md) shows review dates, local checks and suggested follow-ups. **Refresh local** checks configured sources. **Copy web request** prepares a request for a trusted Codex session. Treat titles, notes and briefs as data. Ask before closing a task or sharing content.

Press **Ctrl+Shift+Space** for one line or **Ctrl+Shift+S** for Sky. Preserve any draft. With the example IDs below, the first line changes focus and the last line adds a note without switching.

```text
#3 Review
/plan . Run the checks
@7 Follow up tomorrow
```

In Sky, **Enter** saves a batch, **Shift+Enter** inserts a line, **Cmd+Enter** saves and returns to work, and **Esc** leaves the editor. A failed batch stays editable. Verify the receipt before retrying. The eight-second retry guard lasts only while the app runs.

- **Back** or `/back` returns to the previous open task. The strip shows overdue IDs and the first return’s plan or latest note when visible. **Return & Open** on a linked personal task focuses it and tries to raise an existing, uniquely matched window. A failed window match keeps the new focus. The chain icon and 60-second suggestions remain optional.
- Use **…** for `/ask 3 question`, `/correct 3 fact` and `/lesson 3 rule`. An amber question flags missing input. Clear it on the focus or return card, or with `/ask 3 -`. Corrections supersede stale reports in handoffs. A bookmark shows the rule on the focus card and in task history. Clear it with `/lesson 3 -`.
- The Codex strip pill opens a running turn or an answer awaiting ACK. For personal hook badges, review `threadbarctl hook-config --id N` with the actual task number before configuring a client. Hooks never switch focus. Meetings and the privacy cover ignore them.

## Draft without sending

Open Skydive and its input field. On a task choose **… → Draft in Skydive**. A meeting draft uses the current meeting only. Task drafts omit window links, unrelated tasks, history and weekly content. With `;notes hide` they also omit notes, plans, facts, questions and rules. In Codex RX the paper plane drafts the displayed answer with a heading, up to 3,000 characters total. Review the answer itself for private material.

Only these clicks request drafting. Allow Accessibility if prompted. Focus Trail looks for a writable input and checks that it is empty. An unreadable, ambiguous or occupied target is left alone. The draft is plain text, the app raises the Skydive window, and you decide whether to send. No Return key, clipboard paste or task command runs during the handoff.

## Optional controls

Appearance commands run on a separate line. All five options default to off, including after an upgrade. **Copy settings command** exports them along with the layout and language. A trusted local client can inspect `settings` and apply a separate settings line with `run`. [All ranges](../README.md#appearance-and-language)

| Setting | Effect |
| --- | --- |
| `;shield on` | Request macOS capture exclusion on the panel, guide and Codex window. Toggle the shield in the header or menu bar menu. Check the recipient’s view. Some capture methods ignore this request. Accessibility, API and clipboard access are unaffected. |
| `;notch on` | Center the compact strip under the menu bar. Expanding returns to the saved position. |
| `;voice on` | Use an installed local voice for a return task number or a background Codex completion. Cues are spaced at least ten seconds apart. Speech stops in meetings, behind the cover and during observed listening. |
| `;skywatch on` | With Accessibility permission, inspect button and indicator labels in the running Skydive app. A live badge shows listening time or working status. Click it to request a stop. |
| `;skyidle 120` | Request a stop after both Mac inactivity and observed idle listening reach 120 seconds. Accepts 60–900 seconds or `0` to disable. The picker offers Off, 1, 2 and 5 minutes. Requires the watchdog. |

Status detection is a local heuristic. A scan visits at most 60 elements across Skydive windows with a 0.12-second budget. It skips editors and retains no task or conversation text. Drafting is a separate, explicit check of up to 120 elements with a 0.15-second search budget. If status observation is off or misses an indicator, Focus Trail cannot tell whether a microphone is live. Disable voice cues before recording.

Idle listening starts after 30 seconds without Mac input. A person can still be speaking. After 60 seconds of idle listening the badge turns coral and pulses without speech. The automatic stop is limited to one attempt per listening episode with a cooldown. Focus Trail tries a unique listening stop or pause button, then falls back to two Escape presses 120 ms apart addressed only to Skydive. This can interrupt a turn. Confirm the result in Skydive.

In [Sessions](../README.md#session-history), **Skydive active** combines observed working time with listening before the inactivity threshold. **Idle listening** counts the remaining observed listening time within sessions. The totals are separate from **Sky focus** and **Sky commands**, which refer to the Focus Trail editor. These observations cannot establish speech, authorship, token use or billing.

## Meetings on one Mac

Open the meeting before sharing. Use the names visible on the panel. `/to Sam Review the layout` assigns without switching, `/by Alex Two sizes` records a comment, and `/assign 3 -` makes a task shared. Use `/to ?` or `/by ?` when uncertain.

Review speaker attribution and the recap before sharing. Microphone input alone cannot establish who spoke or whether a separate call audio track is available. Session reports stay scoped to the meeting. **End and hide** hides the panel before the personal list returns. Stop sharing before revealing it.

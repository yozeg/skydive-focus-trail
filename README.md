# Focus Trail for SkyDive

**Work at the speed of thought. Pick up right where you left off.**

[**Download Focus Trail 1.11.0 for Apple Silicon**](https://github.com/yozeg/skydive-focus-trail/releases/download/v1.11.0/Focus-Trail-for-SkyDive-1.11.0-macOS-arm64-Notarized.zip) · [Checksum and release notes](https://github.com/yozeg/skydive-focus-trail/releases/tag/v1.11.0) · [Installation](#install)

macOS 26+ · Apple Silicon · Developer ID signed · Notarized by Apple · PostgreSQL 16 included

SkyDive lets you move from one idea to the next in seconds. Focus Trail keeps track of what you were doing, what interrupted you and what to do next in a floating panel — with a compact strip for overdue returns, pending Codex answers and optional Skydive status.

Designed for people who switch context often, including people with ADHD. Use it directly, let SkyDive drive the panel in batches, or connect Codex and Claude Code through 20 local MCP tools, 6 read-only resources, hooks and the Universal Agent Plugin.

<p align="center"><a href="docs/Focus-Trail-Demo.gif"><img src="docs/Focus-Trail-Demo.gif" width="760" alt="Focus Trail for SkyDive v1.11.0 walkthrough: context switch, return card, compact strip, /back return, Sky batch mode, Codex Coordinator 2.0, and Weekly Brief"></a></p>

[Set up SkyDive](docs/Skydive-Setup.txt) · [See a return](#pick-up-where-you-left-off) · [Today and this week](#start-with-your-week) · [Review sessions](#session-history) · [Commands](#commands) · [Install](#install) · [Manual controls](#manual-controls)

[ChatGPT Dots](docs/Dots.md) · [Codex coordinator](docs/Codex.md) · [Agent skill](#agent-skill) · [MCP bundle](#mcp-bundle) · [Release checklist](docs/Release-checklist.md) · [Performance results](docs/Performance.md) · [macOS checks](https://github.com/yozeg/skydive-focus-trail/actions/workflows/checks.yml)

## Pick up where you left off

Losing focus is normal. The hard part is remembering exactly where to resume.

Imagine you’re drafting a launch email. You’ve just decided where to put the demo link when a mobile sign-in bug interrupts you. As soon as Skydive records the switch, Focus Trail keeps the email, its last note and the name of the task that took its place.

Four minutes later, the red **Return #1** card sits above the sign-in bug. The card shows the next step or latest note right there.

> **You** — “Sky, what was I doing before we switched to the sign-in bug?”<br>
> **Skydive** — “Drafting the launch email. You wanted to add the demo link below the opening line.”<br>
> **You** — “Take me back.”

Skydive can bring the email back into focus with one command, `#1`. The green card shows exactly where to resume.

<p align="center"><strong>1 · Before returning</strong><br>The email is waiting. The red card tells you exactly where to resume.</p>

<p align="center"><a href="docs/Threadbar-Return-Reminder.png"><img src="docs/Threadbar-Return-Reminder.png" width="360" valign="top" alt="Before returning. Red RETURN #1 shows Draft the launch email, 4 min away and Switched to Fix mobile sign-in. Green IN FOCUS #2 shows the sign-in bug."></a></p>

---

<p align="center"><strong>2 · After returning</strong><br>The email is back in focus. The sign-in task keeps its own countdown.</p>

<p align="center"><a href="docs/Threadbar-Return-Resumed.png"><img src="docs/Threadbar-Return-Resumed.png" width="360" valign="top" alt="After returning. The email is in focus again with the saved note Add the demo link below the opening line. The unfinished sign-in task now has a countdown."></a></p>

The collapsed strip shows **↩ #1** and, when notes are visible, the first overdue task’s pinned plan or latest note. The strip grows from 94 to 112 points only when a return step or live status needs the extra row.

<p align="center"><img src="docs/Threadbar-Return-Strip.png" width="408" alt="Compact strip showing a red return marker for task 1 while task 2 stays in focus"></p>

### How Skydive records a switch

The [eight operating rules](docs/Skydive-rules.txt) tell Skydive to check the strip at the start of work and after breaks, then record each change of topic. Focus Trail starts the return timer as soon as it receives the switch. It doesn’t listen to conversations or infer changes from speech on its own.

| What you say | What Skydive does | What happens |
| --- | --- | --- |
| “Remember to put the demo link under the opening line.” | `=Add the demo link below the opening line.` | The email keeps a precise next step. |
| “Let’s switch to mobile sign-in and check the redirect.” | `#2 Check the redirect on a phone.` | Task 2 takes focus. The email keeps its note and gets a [two-minute countdown](docs/Threadbar-Return-Switch.png). |
| “What did we leave unfinished?” | Reads the strip and return card, then checks the task history for the last note. | Once the timer expires, the card shows the full time away and what interrupted the email. |
| “Take me back to the email.” | `#1` | The original note is visible again. The unfinished bug gets its own countdown. [History](docs/Threadbar-Return-History.png) keeps the switch, reminder and return. |

If you’re only mentioning the bug, Skydive can use `@2 Check the redirect on a phone.` to add a note without interrupting the email. If the fix is finished, `/done 2 >1` closes the bug and resumes the email in one step. If someone else is investigating, `/wait 2 >1` keeps the bug out of the reminder list.

### Why the interface works for Skydive

- **Stable task numbers** let Skydive address a task after its row moves. One line can switch focus and record a note.
- **Sky mode** keeps a dedicated editor ready for another command. Skydive can paste up to 50 commands in one batch without replacing your quick-input draft. [Live colors](#sky-mode) show where each action starts.
- **Visible confirmations** show which tasks changed. If a line fails, the entire batch stays editable and nothing is saved. Skydive can check the receipt before retrying.
- **One-screen help** puts examples and shortcuts together. Native controls expose task numbers and actions to macOS Accessibility.
- **Shared meetings** let one Skydive track one topic and separate assignments for two or three people on a single Mac. [Meeting script](docs/Skydive-Meeting.txt)
- **Appearance commands** let Skydive change the language, colors and size in one line, such as `;theme ocean; width 460; size 110`. [All settings](#appearance-and-language)

<details>
<summary>Command sequence for the example</summary>

On an empty list, Skydive can press **Ctrl+Shift+S**, paste these lines and press **Enter**. The first three lines set up the example. The last line switches to the bug. On a real board, Skydive should read the current IDs first.

```text
! Draft the launch email
=Add the demo link below the opening line.
+ Fix mobile sign-in
#2 Check the redirect on a phone.
```

Skydive can send `#1` immediately or wait for the reminder. The screenshots show a simulated timeline in the real Focus Trail interface. The dialogue illustrates the intended workflow.

</details>

## Start with your week

SkyDive can pick up an unfinished project even after a few days away. Open **Weekly brief** with the calendar icon on the strip or panel. Read the current task first, then look at the return trail, outstanding questions and recent reports. A useful opening might be “The build was delivered. Did the tester reply, or should we keep it waiting?”

![The full-screen weekly brief with live task numbers, review dates, sources and one-click next steps. The example uses synthetic projects.](docs/Weekly.png)

Each card has a dated summary, a suggested next step and a button to copy its sources. **Focus** returns to an existing task. **Add to list** queues a candidate without interrupting the current task. Suggestions stay separate from your board and session totals until you act.

**Context** answers three questions in order. What's active? What changed today? What should I revisit from last week?

| Layer | How it gets populated | Where to read it |
| --- | --- | --- |
| Live board | Record a switch, plan or note from the panel, a shortcut, the CLI or MCP. The previous focus keeps its return trail. | Strip, panel or `threadbar_state` |
| Today | The app selects the latest eight eligible events on open personal tasks since local midnight. This works before the first weekly import. | Calendar → **Today** or `threadbar_today` |
| Weekly review | A person or an agent reviews seven days of work and imports dated cards with sources. Optional local checks flag newer activity. | Calendar → **Weekly brief** or `threadbar_week` |

One `threadbar_context` call returns the combined handoff without touching the clipboard. The **Context** button copies it. A single-task request stays scoped to that task. Meetings exclude both personal time ranges. SkyDive can read the panel without an MCP connection.

Use **Copy web request** to ask Codex for a seven-day review of Codex, Antigravity, ChatGPT and Gemini. You choose when to share the request and which conversations are available. With an optional private source profile, **Refresh local** checks for subsequent activity on this Mac. The same check can run every 30 minutes while Focus Trail is running. Project Memory can supply past decisions and Graphify can link them to source files. Local checks mark changes for review and leave task status alone.

[Set up local sources, import a brief and understand the privacy boundaries](docs/Weekly.md)

## Session history

Click the **bar chart** on the panel or compact strip, or type `/stats`. Pick a session on the left to see how much time went to each task, which tasks pulled you away and how often you came back. **All sessions** shows the combined time and counts for this list. From your personal list, **All work** also includes the meetings that have recorded sessions. Each meeting stays separate during screen sharing.

[![Session dashboard with four sessions, focus time by task, switches, returns and Sky commands](docs/Sessions.png)](docs/Sessions.png)

[One session](docs/Session-Detail.png) · [Personal work and meetings](docs/Sessions-Overall.png) · [Light theme](docs/Sessions-Paper.png)

- **Focus time** adds the intervals when a task held focus within a recorded session. The clock on the task itself shows wall time since selection and can include breaks.
- **Sky focus** is the part of focus time that followed a selection in the Sky editor. The **Sky commands** counter includes each accepted task command from that editor. Anyone can use it. The app cannot tell who typed a command or measure model compute time.
- **Skydive active** counts optional local observations of working status, plus listening with less than 30 seconds of Mac inactivity. **Idle listening** counts listening after that threshold. These are separate session totals that can overlap focus time. They measure neither speech nor billable usage. Missing observations add zero. A personal break trims the session and its observed times back to the last input. Earlier sessions retain their original Sky counters.
- **Switches** count changes between task numbers. A handoff counts once, even with an attached note. **Returns** count refocusing an interrupted task. A retry adds nothing. Undo changes the board and leaves the time already spent in the report.
- A session starts with the first successful task command. **End session** preserves your focus and starts a fresh record on the next action. A personal idle break, sleep, switching lists or quitting also ends a session. Meetings allow quiet discussion. Closing the panel only hides it.
- Earlier events stay in History. Previously closed hours are never reconstructed from gaps in the journal. The app saves a checkpoint every 30 seconds while tracking. An abrupt exit can lose the time since the last checkpoint.

## Install

For a Skydive-led installation, start with the [setup prompt](docs/Skydive-Setup.txt). It covers installation, copying the rules and checking that your existing ChatGPT instructions are preserved.

### Download the Mac app

The [Apple Silicon ZIP](https://github.com/yozeg/skydive-focus-trail/releases/download/v1.11.0/Focus-Trail-for-SkyDive-1.11.0-macOS-arm64-Notarized.zip) runs on **macOS 26 or later**. The app includes PostgreSQL 16.16 and starts it on a private Unix socket. The tracker works without a compiler, Homebrew or a separate database service.

Choose the file ending in `-Notarized.zip`. It contains the Developer ID signed app with its Apple notarization ticket. See [signature verification](docs/Signing.md).

1. Download the ZIP and its [SHA-256 file](https://github.com/yozeg/skydive-focus-trail/releases/download/v1.11.0/Focus-Trail-for-SkyDive-1.11.0-macOS-arm64-Notarized.zip.sha256) to the same folder. From that folder run `shasum -a 256 -c Focus-Trail-for-SkyDive-1.11.0-macOS-arm64-Notarized.zip.sha256`. Stop if verification fails.
2. Extract the ZIP. Save drafts and quit the old copy before updating. In Finder press **Shift+Cmd+H**, open **Applications** (create it if needed) and move `Threadbar.app` there. Open the app. Leave the data folder in place.
3. Click the Focus Trail menu bar icon or press **Ctrl+Shift+Space**. Use **Ctrl+Shift+S** for the Sky editor.

Optional integrations use `/usr/bin/python3` for the CLI, MCP, local weekly refresh and the [Codex coordinator](docs/Codex.md). Codex needs a signed-in CLI with a supported profile. You can track tasks without connecting an account.

### Build on your Mac

Source builds require Xcode with a current macOS SDK and Homebrew PostgreSQL 16. Python 3 is required for the checks.

To **build from source**, review the [installer](Tools/install) and open Terminal. Skip the first two commands if you are already in a clean checkout. For a versioned checkout, see the [releases](https://github.com/yozeg/skydive-focus-trail/releases) and follow the README for your tag.

```sh
git clone https://github.com/yozeg/skydive-focus-trail.git
cd skydive-focus-trail
brew install postgresql@16
Tools/install
```

To start with the Sky editor selected, pass `--start-sky` to `Tools/install` or to the `Install.command` script in a locally built package. Add `--start-hidden` for a background launch or `--start-expanded` for an open panel. These flags apply to that launch only.

To create a local ZIP run `Tools/package`. To build and test a ZIP with the embedded PostgreSQL server run `Tools/verify-release --portable`. See [Signing a build](docs/Signing.md) for signature types and release checks.

Both paths install in `~/Applications/Threadbar.app`. Save drafts and quit any running copy before upgrading. The installer checks the application identity, keeps the previous bundle in a local staging folder during replacement and leaves the database alone. The menu bar icon toggles the panel. Right-click the icon to open **Appearance**, get help, move the panel or quit.

### Open the app again

Search for **Threadbar** in Spotlight or run the following command in Terminal.

```sh
open "$HOME/Applications/Threadbar.app"
```

Look for the menu bar icon. Press **Ctrl+Shift+Space** for quick input or **Ctrl+Shift+S** for the Sky editor. The calendar icon opens the weekly brief. The app keeps its original filename so updates can reuse the existing installation.

### Start with Skydive

If Focus Trail is already installed, you can add its operating rules to Skydive in a few steps.

1. Open **Focus Trail → sliders icon → Appearance** or type `;settings` in quick input.
2. In **Set up Skydive**, select **OpenAI Skydive** and press **Copy Skydive instructions**. This copies eight reusable rules in the selected language. The block excludes tasks, participants, notes and drafts.
3. In the ChatGPT desktop app, go to **Settings → Integrations → Skydive → Custom instructions → Edit** if available. Append the block after your existing text. Update a previous `[Threadbar]` block in place to avoid duplicates. Save and reopen to verify.
4. Ask Skydive to read the current focus, return trail and **Weekly brief** before work. It can suggest one next step and update Focus Trail on topic changes. For a one-off session, paste the [rules](docs/Skydive-rules.txt) directly into that session.

The same picker offers **Freefall / DeskDive / BlueSki** for GUI agents, **Codex & Claude Code (MCP)** for connected clients, and [**ChatGPT Dots**](docs/Dots.md) for reviewed clipboard handoffs. Choose **Copy rules** for those presets. The button only writes to the clipboard. You control the editable instructions. Focus Trail cannot edit a hidden system prompt or guarantee that a model follows the rules. [Integration notes and limits](docs/Skydive.md)

## Manual controls

Every action is also available manually. You can use Focus Trail without running Skydive. Click a task title to switch, click the red **Return** card to resume it, or use the same commands Skydive uses. The buttons, keyboard shortcuts and settings all work on the same list, so you can take over at any point.

<p align="center"><strong>Task panel</strong><br>Click a task to focus it or use the actions on its row.</p>

<p align="center"><img src="docs/Threadbar-Panel.png" alt="Personal tasks with actions and a focused prototype review" width="355"></p>

---

<p align="center"><strong>Sky editor</strong><br>Paste several actions and check the receipt in one place.</p>

<p align="center"><img src="docs/Threadbar-Sky.png" alt="Sky editor with two assignments and a meeting comment" width="355"></p>

| Shortcut | What happens |
| --- | --- |
| **Ctrl+Shift+Space** | Open quick input. Enter saves and returns to the previous app. |
| **Ctrl+Shift+S** | Open Sky, Focus Trail's persistent batch editor. |
| **Ctrl+Shift+/** | Open the full-screen guide and settings. |
| **Ctrl+Shift+M** | Start or resume a meeting, or review the active meeting. |
| **Esc** | Leave a field, exit Sky or return from the guide. |

Check the shortcuts shown on your Mac. If quick input conflicts with another registration, Focus Trail tries **Ctrl+Shift+Cmd+Space**. Native buttons also work without global shortcuts. The **?** button opens the [full-screen guide](docs/Threadbar-Guide.png). Use the eye icon to keep row actions visible. The latest note appears on the task card and history retains earlier entries.

The five direct writing tools add a note, focus with a note, pin a plan, record a report or mark a verified result. Open **…** for **Needs input**, **Correction**, **Rule**, **Draft in Skydive** and, on linked personal tasks, **Return & Open**. An amber question mark flags pending input. Clear it on the focus or return card. The bookmark shows a saved rule on the focus card and in task history. Hiding notes also hides the question text and rule.

## When the return reminder appears

- **Switching** starts a separate countdown for each unfinished task you leave. If you go from A to B to C, the first card remembers the move to B and the second remembers C. The strip shows up to three overdue IDs and a count of any others.
- **Timing** defaults to 120 seconds. Set the interval in the guide or use `/delay 300` for five minutes. After a long idle break, switching can move the previous task straight to **Return**. Going idle by itself leaves the current task in focus. The timer on the card includes idle time. Session reports exclude recorded breaks. Focus Trail reads the system idle duration without recording keystrokes.
- **Intentional stops** have their own statuses. Waiting, paused, queued and deferred tasks stay out of the return timer. Use `/ready 3` when a task is ready to start again.
- **Window links** are optional. Link a personal task with the chain icon. macOS Accessibility permission lets Focus Trail match the exact window title and app identifier. After 60 seconds in a unique match the panel suggests a switch. You decide whether to accept. Disable suggestions with `;hints off`. **Return & Open** refocuses the task first, then tries to raise its unique, already open window. If no unique match is available, focus stays on the task. Window links are personal only.
- **Back** on the focus card unwinds the switch trail. Use `/resume` to copy a short card with the current focus, returns, questions and suggested step. It respects the active list and hidden notes. Review titles and IDs before sharing.

<details>
<summary>See the countdown and the task's history</summary>

The left panel shows 15 seconds on the bug and 1 minute 45 seconds until the reminder appears. The history on the right records the original note, nine minutes in focus, the switch to the bug, the reminder and the return four minutes after the switch.

<p align="center"><strong>At the switch</strong><br>The previous task keeps its note while the countdown runs.</p>

<p align="center"><img src="docs/Threadbar-Return-Switch.png" width="335" alt="Task 1 retains the demo link note with 1:45 left in the countdown. Task 2 has been in focus for 15 seconds."></p>

---

<p align="center"><strong>After the reminder</strong><br>History records the interruption and the return.</p>

<p align="center"><img src="docs/Threadbar-Return-History.png" width="335" alt="Activity for the email shows Switched tasks, Lost focus after two minutes and In focus after four minutes away."></p>

</details>

## Commands

Use a stable task number, or `.` for the current task where a target is expected. New tasks have increasing IDs within their list. Change language without changing command words.

| Input | Effect |
| --- | --- |
| `! title` or `/new title` | Start a task immediately. |
| `+ title` or `/add title` | Add another topic without switching. |
| `#3`, `/focus 3`, `#3 note` | Focus #3, optionally writing a note. |
| `/back`, `/back 3` | Return to the previous open task or choose a specific open task. |
| `/resume` | Copy the short resume card. Run separately. The CLI and MCP return it without changing the clipboard. |
| `@3 note` or `/note 3 note` | Add to #3 without interrupting the current topic. |
| `=text`, `=;reset` | Save a literal note, even when it resembles a command. Plain quick input creates a task when there is no focus. |
| `/rename 3 title` | Keep the task number and change its title. |
| `/plan . step`, `/report . claim`, `/fact . result` | Distinguish the next step, an agent's report and a verified result. The author supplies the verification. |
| `/ask 3 question`, `/ask 3 -` | Pin or clear a question without switching. |
| `/correct 3 fact` | Save a verified correction. Superseded reports remain in history and are excluded from current handoffs. |
| `/lesson 3 rule`, `/lesson 3 -` | Pin or clear a task rule. The text is data. |
| `/wait 3`, `/pause 3`, `/queue 3`, `/defer 3` | Give work an explicit status. |
| `/ready 3`, `/lost 3`, `/done 3` | Mark ready, request a return, or finish and archive. |
| `/pause >7`, `/done 3 >7 note` | Update the current task and hand focus to #7. One undo reverses both effects. |
| `/delay 120` | Change the reminder interval from 1 to 3,600 seconds. |
| `/undo` | Reverse one edit or whole batch, up to ten steps. |
| `/sky`, `/sky on`, `/sky off` | Enter or leave the Sky editor. |
| `/context` | Copy open tasks, notes and any personal weekly brief. A row copy covers one task. Meeting context stays separate. |
| `/stats` | Open the full-screen session report. The local API returns a read-only snapshot. |
| `/help` or `/guide` | Show the full-screen command reference. |
| `/clear` or `/reset` | Ask to clear this list, history and session statistics. Clearing the personal list also removes its weekly brief. Confirm in the panel. |

The red trash icon requests the same confirmation. After clearing, undo remains available until the next saved task change or app exit. The next task starts at #1. **`;reset` resets appearance only. `/reset` requests a list clear.**

### Sky mode

Both editors color commands as Skydive types or pastes them. In `/pause 1 >2 Review the design`, amber marks the pause on task #1. Green shows that task #2 takes focus and gets the note “Review the design”. In `/wait 3 ;; @3 Ask Alex for a date`, blue marks the wait and violet marks the separate note.

<p align="center"><strong>Sky editor</strong><br>One operation per line. The green part of a handoff marks the new focus.</p>

<p align="center"><img src="docs/Threadbar-Sky-Commands.png" width="390" valign="top" alt="Sky editor with four color-coded commands on three lines. The note after the green arrow belongs to task 2."></p>

---

<p align="center"><strong>Quick input</strong><br>Separate commands on the same line with two semicolons.</p>

<p align="center"><img src="docs/Threadbar-Quick-Commands.png" width="340" valign="top" alt="Quick input with amber pause, green focus and violet note on one line."></p>

The [full-screen guide](docs/Threadbar-Guide.png) uses the same colors. Compare the unsent batch on [Graphite](docs/Threadbar-Sky-Colors.png) and [Paper](docs/Threadbar-Sky-Colors-Paper.png). Copying a command preserves the original plain text.

Colors preview the actions. Check the [receipt](docs/Threadbar-Sky-Receipt.png) to confirm they were saved before repeating a command.

Paste up to 50 explicitly prefixed commands (48 KB) into Sky. **Enter** saves, **Shift+Enter** inserts a line, and **Cmd+Enter** saves and returns to work. A single-line batch like `#3 ;; @7 Check date` also works in quick input. Keep spaces around `;;`. A line starting with `=` stays literal. A [line error](docs/Threadbar-Sky-Error.png) leaves the entire batch unsaved and editable. Quick input and Sky keep separate in-memory drafts.

### Meetings

Start a room with `/meet Alex Sam`, or use **Ctrl+Shift+M** to choose or resume one. Use two or three distinct, single-word names of up to 20 characters. A bare `/meet` uses Alex and Sam. Meetings have separate tasks, notes, history, numbers and undo. Uninterrupted conversation without typing does not trigger a personal idle break.

| Input | Meeting action |
| --- | --- |
| `/join Mia` | Add a third participant. |
| `/to Sam Check mobile` | Create an assignment without changing the shared focus. |
| `/by Alex We need two sizes` | Attribute a comment to the current topic. |
| `/to ? task`, `/by ? comment` | Mark an unknown assignee or speaker for confirmation. |
| `/assign 3 Mia`, `/assign 3 -` | Reassign task #3 or return it to the group. |
| `/summary` | Show the recap grouped by person, excluding undone batches. |
| `/end` | Save the meeting and hide the panel. |

Stop screen sharing before opening the personal list. For the first minute after ending a meeting, Focus Trail asks before showing it. The shared room is a single local list and has no remote accounts or call recording. [Meeting panel](docs/Threadbar-Meeting.png) · [Guide](docs/Threadbar-Meeting-Guide.png) · [Recap](docs/Threadbar-Recap.png) · [Call instructions](docs/Skydive-Meeting.txt)

## Appearance and language

English is the default even when macOS uses another language. Select **English, Spanish, French, German, Italian or Russian** at the top of Appearance. The app changes instantly. The settings screen has color wells, a preview, sliders, toggles and a **Copy settings command** button. Preferences are local to your Mac. Task titles, names and free text stay as entered.

![Full-screen Appearance with language buttons, palette, layout sliders, preview and instructions](docs/Threadbar-Appearance.png)

Use the same commands in quick input, Sky, the settings field or the local `run` method. Put appearance changes on their own line. One invalid value rejects the whole line. Use `=;theme paper` to save the command as a literal note.

```text
;language es; theme ocean; width 460; size 110; icons all
;background #101B2B; text #F0F7FF; accent #7DD3FC; alert #FFA185
```

| Command | Values |
| --- | --- |
| `;settings` | Open Appearance. `;ui` and `;appearance` also work. |
| `;language` | `en`, `es`, `fr`, `de`, `it`, `ru` |
| `;theme` | `graphite`, `ocean`, `plum`, `paper` |
| `;background`, `;text`, `;accent`, `;alert` | Six-digit `#RRGGBB`. Contrast against the background must reach 4.5 for text and 3 for accents and alerts. |
| `;width` | 408–720 points before scaling |
| `;size` | 85–135 percent |
| `;opacity` | 70–100 percent |
| `;radius` | 0–30 points |
| `;icons` | `all` or `hover` |
| `;notes` | `show` or `hide` |
| `;hints` | `on` or `off` |
| `;shield` | `on` or `off` to request capture protection. Toggle from the header or right-click the menu bar icon. |
| `;notch` | `on` centers the collapsed strip just below the menu bar. Expanding restores the panel position. `off` keeps the strip at the panel. |
| `;voice` | `on` or `off` for quiet local cues in the selected language. |
| `;skywatch` | `on` or `off` for local Skydive status observation. Requires Accessibility. |
| `;skyidle` | `0` disables automatic stop. With the watchdog on, choose 60–900 seconds. The picker offers Off, 1, 2 and 5 minutes. |
| `;reset` | Restore default appearance and disable the five options above. Keep the language and all task data. |

All five options start off, including on upgrade. **Copy settings command** includes them. Review a settings line before applying it.

### Privacy, Skydive status and drafts

- **Privacy Shield** sets macOS window sharing to `.none` on the panel, guide and Codex window. The filled shield indicates the request. Some screen capture tools can bypass this setting. Verify the shared view and stop sharing before revealing personal work. The setting does not restrict Accessibility, the clipboard or the local API.
- **Skydive watchdog** checks only button and indicator metadata in the running Skydive app. It does not read chats, drafts or audio. The listening timer or working badge appears in the header and strip. Click it to request a stop. A minute of idle listening turns the badge coral without speaking. Idle means no Mac input for at least 30 seconds. Someone can still be talking.
- **Idle stop** requires both Mac inactivity and observed idle listening to reach the threshold. For example, `60` can trigger after about 90 seconds without input. The app tries a unique listening stop or pause button, then two Escapes addressed only to Skydive if needed. It can interrupt work. Verify the result in Skydive.
- **Voice cues** use an installed system voice for overdue task numbers and background Codex completions, at least ten seconds apart. Speech stops in meetings, behind the privacy cover and when Skydive is observed listening. With observation off or unavailable, Focus Trail cannot detect a live mic. Turn cues off when recording.
- **Draft in Skydive** puts one reviewed task into an empty Skydive editor via Accessibility. The task draft skips window links and, with notes hidden, all note fields. The paper plane in Codex RX drafts the displayed answer, capped at 3,000 characters including its heading. Both require a click. They never press Return. Review the destination and content before sending.

## Codex coordinator

From the panel or compact strip, press **Codex**. Version 1.11.0 shows available GPT-6.2 Sol and GPT-6.3 Astra profiles with their service tiers. The default sends just your question. Include the current focus explicitly or opt into up to two parallel workers. Type during a turn to steer it. Escape and Minimize keep the session accessible to local clients. Click × to close and forget it. The lightning button previews proposed edits in Sky. The strip shows a running turn or a completed answer awaiting ACK. Click the pill to reopen Codex.

For optional personal task badges, review the output of `threadbarctl hook-config --id 3` with the correct task number before installing hooks in your client. A hook can mark a row **Codex active** or **Codex ready** without changing focus. The bridge forwards event identifiers and drops prompt and tool content. Meetings and the privacy cover ignore hooks.

```json
{"id":"a1","q":"What is the next check?","ctx":"focus"}
```

[Setup, privacy, protocol and limits](docs/Codex.md) · [Example response](docs/Codex.png)

## Agent skill

Ask your agent “Where did I leave off?” It can show the interrupted task, the next step you recorded and what took its place. Ask “Take me back” to switch. The [Focus Trail skill](skills/focus-trail/SKILL.md) teaches compatible agents how to read the board and record switches through MCP or the local CLI.

First [install and run the app](#install). Review the [skill on skills.sh](https://www.skills.sh/yozeg/skydive-focus-trail/focus-trail). From the workspace where you want it, use the [skills CLI](https://skills.sh/docs/cli).

```sh
npx skills add yozeg/skydive-focus-trail --skill focus-trail
```

This adds the operating instructions to the agents you choose. The Mac app and the connection to it are separate. SkyDive can also use the [on-screen controls](docs/Skydive-Setup.txt).

## MCP bundle

Use the [1.11.0 MCP bundle](https://github.com/yozeg/skydive-focus-trail/releases/download/v1.11.0/skydive-focus-trail.mcpb) with the 1.11.0 app, or install the [Agent Plugin archive](https://github.com/yozeg/skydive-focus-trail/releases/download/v1.11.0/focus-trail-1.11.0-agent-plugin.zip). The bridge offers 20 tools and six read-only resources. Use the matching installed CLI or `Tools/threadbar --mcp`. Verify the version in the [official MCP Registry](https://registry.modelcontextprotocol.io/?q=skydive-focus-trail). To build the Python bundle locally run `Tools/package-mcp`. It writes `dist/skydive-focus-trail.mcpb`, `dist/focus-trail-1.11.0-agent-plugin.zip` and checks the MCP digest against [server.json](server.json).

The bundle contains the [Python bridge](Tools/threadbar), its manifest, an icon and the MIT license. It requires `/usr/bin/python3` and a matching running app on the same Mac. Enable it only in a trusted client. Tools can read notes, change tasks, replace a weekly review and ask Codex while the chat is open. Your client may forward results to its model provider.

## Local API and MCP

Focus Trail must be running. The installed client works while the panel is hidden. While the post-meeting privacy cover is active, the API blocks task reads, edits and session reports, suppresses personal status details and ignores hooks. [Tools/threadbar](Tools/threadbar) also runs from a checkout. Read-only examples follow.

```sh
client="$HOME/Applications/Threadbar.app/Contents/Resources/threadbarctl"
"$client" status
"$client" settings
"$client" rules
"$client" instructions
"$client" resume
"$client" state
"$client" context
"$client" today
"$client" context --id 3
"$client" week
"$client" history --id 3 --limit 10
"$client" stats --limit 10
```

To make a change use `"$client" run ';theme paper; width 520'`. To write a task batch use `"$client" batch '@3 Review layout' '/plan 3 Compare versions'`. Commands act on the currently selected list. Read state first. The CLI also provides `summary`, `guide`, `show`, `hide` and `input`.

The personal `week` endpoint returns the reviewed brief, update signals and refresh status. `week-import` replaces the reviewed set. `week-refresh` schedules an immediate local read. The review and local settings stay outside the reusable instructions. See [Weekly brief](docs/Weekly.md) for the JSON schema and examples.

A client sends one UTF-8 JSON line ending in LF per connection to `~/Library/Application Support/Threadbar/control.sock`. The request limit is 65,536 bytes. For example, `{"method":"settings"}` returns `ok`, `appearance` and `styleCommand` alongside status. A failure returns `ok: false` and `error`. The `run` method takes `text`. The `batch` method accepts newline-separated task commands. For task edits use a unique `op` and the current revision as `expectedRev`. Retry identical requests with the same `op`. Check `duplicate`, `receiptRevision`, `applied` and `changedIDs`. Without an operation ID the in-process retry window lasts eight seconds. Clearing cannot be confirmed through this API.

For clients supporting MCP over stdio, use the same client with `--mcp`. For example, to register it with Codex for the current user, run the following once.

```sh
codex mcp add threadbar -- "$HOME/Applications/Threadbar.app/Contents/Resources/threadbarctl" --mcp
codex mcp get threadbar
```

### Populate context through MCP

A compatible agent can make one read at startup and write only when something changes. The interface is available to clients you connect separately. SkyDive can operate the same board through the UI.

| Purpose | MCP tools | Effect |
| --- | --- | --- |
| Resume | `threadbar_resume`, `threadbar_context`, `threadbar_today`, `threadbar_week` | Read a compact resume card, the handoff, recent personal activity or full review |
| Track work | `threadbar_run`, `threadbar_batch` | Save task changes and notes. These populate Today automatically. |
| Update the brief | `threadbar_week_import` | Replace the entire reviewed set with a validated object. Read first and retain still-relevant cards. |
| Check local sources | `threadbar_week_refresh` | Request an asynchronous check of configured sources. Poll `threadbar_week` until `refreshing` is false. |
| Inspect the list | `threadbar_state`, `threadbar_history`, `threadbar_stats`, `threadbar_summary` | Read current tasks, events, durations or the meeting recap |
| Coordinate | `threadbar_codex_send`, `threadbar_codex_read`, `threadbar_codex_steer`, `threadbar_codex_ack`, `threadbar_codex_cancel` | Use the open [Codex chat](docs/Codex.md) by packet ID |
| Learn the controls | `threadbar_instructions`, `threadbar_rules`, `threadbar_settings` | Read the guide, reusable rules or appearance |

See [MCP requests and privacy boundaries](docs/Weekly.md#populate-the-brief-through-mcp) for a complete example. The 1.8.1 MCP bridge exposed task updates and the combined handoff. The four dedicated day and week tools require version 1.9.0 or later of both the app and client.

The `stats` method returns all-time totals for the active list and up to 200 recent session records (30 by default). Use `--limit 0` for totals only. Rows are keyed by task number. Durations are seconds and timestamps use ISO 8601. Session totals may include `skydiveActiveSeconds` and `skydiveIdleSeconds`. The session table contains task numbers, timestamps, durations and counters. It excludes task titles, notes and window names. It resolves task names from the active board when displaying the report.

## Data and privacy

The app manages PostgreSQL 16 under `~/Library/Application Support/Threadbar/pg16`. It commits board changes and history in a single transaction, keeps a recent event window in memory and stops its cluster on normal exit. It does not require a database server listening on TCP. Other services are separate. Data is stored without additional application-level encryption.

The application directory has mode `0700` and the control socket has mode `0600`. Other permitted processes running as the same macOS user can contact it. Review which clients you authorize. `rules` excludes task content. `instructions` can include the current meeting roster. `today`, `week`, `state`, `context`, `summary` and `history` may contain private data. Copying places text on the clipboard. Check it before sharing.

## Development

Focus Trail is an independent macOS companion for SkyDive. The executable, local folder, accessibility identifiers, instruction markers and CLI retain the original `Threadbar` name so existing installations keep their data and integrations.

Run `Tools/verify-release` on a Mac with PostgreSQL 16 installed for a complete local build and staging check, or `Tools/verify-release --portable` for the portable build. Use the [release checklist](docs/Release-checklist.md) for interactive checks on a disposable board. The screenshots above show illustrative sample data from earlier builds. See the [translation guide](docs/Localization.md) for the catalog and instruction export workflow.

## License

[MIT](LICENSE) · Copyright © 2026 yozeg.

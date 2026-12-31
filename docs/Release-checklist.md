# Open-source release checklist

**Focus Trail for SkyDive 1.11.0 (build 15) · MIT · macOS 26+**

[Version 1.11.0](https://github.com/yozeg/skydive-focus-trail/releases/tag/v1.11.0) includes an Apple Silicon ZIP with PostgreSQL 16.16, a SHA-256 file, an optional MCP bundle, an Agent Plugin ZIP and source. Choose the Developer ID signed `-Notarized.zip`. See [installation](../README.md#install) and [signing](Signing.md).

## 1. Prepare the public tree

- [ ] Use a separate working copy for publication. Keep the previous project, installed app and live PostgreSQL cluster untouched.
- [ ] Keep the public name, owner, license, app version and command-line client version consistent. Retain `Threadbar.app`, the bundle identifier, socket path and rule markers for upgrades.
- [ ] Include only source, resources, test fixtures, build scripts, workflow, documentation and license. Exclude private development history, chat exports, profiles, local briefs, database files, build directories and environment files.
- [ ] Check tracked filenames, text, documentation links, file modes and image metadata for unintended content. Use an author address intended for public commits.
- [ ] Inspect all documentation screenshots. The QA database contains sample tasks and meeting participants. Include the [switch, reminder and return](../README.md#pick-up-where-you-left-off) sequence.
- [ ] Describe the privacy boundary for same-user socket access, clipboard, weekly imports and optional local readers. Keep task text out of the reusable rules.

## 2. Verify a clean build and package

Run `Tools/verify-release --portable` from the repository root for the downloadable app. Use `Tools/verify-release` for a local Homebrew build. It exits on failure. Use a fresh checkout for the final run. The installer’s `--stage` option creates a fresh test directory and exits before opening the app.

- [x] Parse shell scripts and property lists. Run `Tools/check-languages` against all five translation catalogs. Check English keys, duplicates and numbered placeholders. Regenerate both English instruction exports in a temporary folder and compare their contents.
- [x] Compile Swift model and storage tests. Run `Tests/Checks.swift` against synthetic state and isolated PostgreSQL 16 clusters. Verify legacy appearance preferences, old session totals and hidden-note redaction. Check transaction failure, stale updates, single ownership, restart, clear, restore and undo.
- [x] Run the weekly source and coordinator Python suites. Check the local day boundary, cancelled events and single-task privacy. Check weekly source filters, the seven-day window, private text exclusion, paused scans and a partially unavailable source. Check focus priority, stable order, matching by task, expiry and meeting isolation.
- [x] Check a four-command batch for dropped switches, incorrect destinations and note order. Compare with the [earlier performance results](Performance.md) if needed.
- [x] Build the release executable. Compare its deployment target with `LSMinimumSystemVersion`. Both must be `26.0`. Check the architecture, expected application identifier and signature.
- [x] Produce a local ZIP, compute and verify SHA-256, test the archive, extract it and compare the installer, license and setup prompt. Reject an unknown installer argument.
- [x] Stage the extracted app, verify the copied signature and compare the executable, reader, command-line client and translations. Check MCP initialization and discover 20 tools and six read-only resources without contacting a live board. Run `--check-install` on the extracted binary to create and reopen an isolated sample board. Verify that the portable app uses its included runtime and every Mach-O component links only system libraries. Reopen a disposable Homebrew 16 board with the packaged server.

## 3. Exercise the interface on macOS

Use an interactive Mac, disposable board, test windows and invented content. Record results for this build separately from previous releases.

- [ ] Check six languages, light and dark themes, 408-point width, scaling, drafts, shortcuts and receipts. Try all four instruction presets. Confirm the default copy still contains eight rules and no board data. Try the [Dots clipboard routine](Dots.md).
- [ ] Round-trip the appearance command. Reject `;skyidle 59` and `;skyidle 901`. Verify the five new defaults are off. Collapse with Notch-Dock on, then expand and confirm the original position survives a relaunch.
- [ ] Toggle Privacy Shield from Appearance, the header and the menu bar. Check the panel, guide and Codex windows, including windows opened later. Verify each capture method from the receiving side and document limitations.
- [ ] Switch twice, try Back, `/resume`, Return & Open and a missing or ambiguous linked window. Check the first overdue plan or note in the strip, hidden notes, question clearing, corrections, rules, hook badges, Codex completion and ACK.
- [ ] Try the watchdog off, untrusted and enabled. Check idle, working, listening and the silent coral warning. Test a manual stop, an opt-in idle stop and cooldown. Confirm Escape never reaches another app. Verify that no audio or conversation content is read or recorded by observation.
- [ ] Verify local voice cues for overdue numbers and background completions. Check ten-second spacing and immediate silence during observed listening, meetings and the privacy cover. Verify session counts and times across inactivity, sleep, list changes and a restart. Distinguish Sky editor time from optional Skydive observations.
- [ ] Try task and Codex drafts with a missing, read-only, occupied and empty Skydive input. Check redaction, the answer length limit, focus and window activation. Confirm no submission, unrelated task, window link or command execution.
- [ ] Try two- and three-person meetings, owners, filters, recap, drafts and the covered personal list. Check that meetings exclude personal history, weekly content, linked windows and hooks. Inspect single-task and meeting context with equal IDs on both lists.
- [ ] Check the CLI and MCP with a hidden panel, fragmented UTF-8, byte limits, identical retries, revision conflicts and blocked remote clear confirmation. Exercise weekly refresh and undo with an unsaved draft.

## 4. Publish and verify on GitHub

Use this sequence for the initial release. For later versions, preserve public history and tag a reviewed commit. Compare source and build versions before publishing.

1. Run `git diff --cached --check` and inspect `git ls-files -s`. Build the exact staged contents. Check that no symlink, submodule, generated artifact or personal configuration entered the tree.
2. Create a single root commit for the first publication. Confirm the intended repository owner, visibility and default branch. Push only `main` to [yozeg/skydive-focus-trail](https://github.com/yozeg/skydive-focus-trail).
3. Match the remote commit and tree to the tested copy. Check the [macOS workflow](https://github.com/yozeg/skydive-focus-trail/actions/workflows/checks.yml) for that exact revision. The workflow uses a read-only token and a pinned checkout action. GUI tests remain local.
4. Tag the verified source revision and check the [release list](https://github.com/yozeg/skydive-focus-trail/releases). Verify the public archive against Git and check that the README, license, setup prompt and linked screenshots open without authentication.
5. For an ad hoc download, label the signing limitations on the release and in the README. Attach the tested ZIP and matching `.zip.sha256` by exact filename. Keep development builds private. Download both assets without authentication, verify their bytes and repeat the installation check.
6. If verification fails, hold the tag, correct the issue on a branch and rerun the failed check and its dependencies. Never upload a full working directory or a personal data backup.

## 5. Separate follow-up checks

- [ ] **Development signing**. Verify the [Apple Development build](Signing.md) with Hardened Runtime after extracting the ZIP. Run storage tests against the static client.

- [ ] **Live SkyDive**. In a disposable workspace, try the setup prompt, read the current focus, switch twice, attach notes, trigger the return reminder and verify the receipt and restored context. Record human-visible latency and errors separately from local timing.
- [ ] **Intel hardware**. Run the full build and UI checks on an Intel Mac before claiming tested support. Document the architecture used for each check.
- [x] **Developer ID**. Verify the timestamped signatures, notarization ticket, Gatekeeper assessment, distribution check and sample board restart after extracting the recommended ZIP.
- [ ] **First launch on a clean Mac**. Test a browser download and first launch on a second Mac without development tools.

## Publish the optional MCP bridge

1. Keep the app, bridge and release versions in sync. Run `Tools/package-mcp --update` when preparing a new version. Review the digest, release URL and [manifest](../server.json). Run `Tools/verify-release` on a clean checkout.
2. Attach `dist/skydive-focus-trail.mcpb` as a separate asset on the matching GitHub release. Clearly state the local app and Python requirements. Keep development builds private.
3. Verify the public download against the recorded SHA-256. On the upstream repository, dispatch **Publish MCP bridge** manually from `main`. The workflow checks the downloaded bytes and authenticates to the registry with GitHub OIDC.
4. Check the version and digest in the [public registry response](https://registry.modelcontextprotocol.io/v0.1/servers/io.github.yozeg%2Fskydive-focus-trail/versions/latest). Use a new version for changes to a published bundle.

For a failed upgrade, save drafts, quit the app and restore the previously saved bundle only after checking its identity. Preserve the data directory. Report the version, macOS version, architecture and reproduction steps using invented tasks.

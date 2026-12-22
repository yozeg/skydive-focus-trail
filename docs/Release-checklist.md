# Open-source release checklist

**Focus Trail for SkyDive 1.10.0 · build 14 · MIT · macOS 26+**

[Version 1.10.0](https://github.com/yozeg/skydive-focus-trail/releases/tag/v1.10.0) includes an Apple Silicon ZIP with PostgreSQL 16.16, a SHA-256 file, an optional MCP bundle and source. Choose the Developer ID signed `-Notarized.zip`. The original ad hoc ZIP is retained for existing links. See [installation](../README.md#install) and [signing status](Signing.md).

## 1. Prepare the public tree

- [x] Use a separate working copy for publication. Keep the previous project, installed app and live PostgreSQL cluster untouched.
- [x] Keep the public name, owner, license, app version and command-line client version consistent. Retain `Threadbar.app`, the bundle identifier, socket path and rule markers for upgrades.
- [x] Include only source, resources, test fixtures, build scripts, workflow, documentation and license. Exclude private development history, chat exports, profiles, local briefs, database files, build directories and environment files.
- [x] Check tracked filenames, text, documentation links, file modes and image metadata for unintended content. Use an author address intended for public commits.
- [x] Inspect all documentation screenshots. The QA database contains sample tasks and meeting participants. Include the [switch, reminder and return](../README.md#pick-up-where-you-left-off) sequence.
- [x] Describe the privacy boundary for same-user socket access, clipboard, weekly imports and optional local readers. Keep task text out of the reusable rules.

## 2. Verify a clean build and package

Run `Tools/verify-release --portable` from the repository root for the downloadable app. Use `Tools/verify-release` for a local Homebrew build. It exits on failure. Use a fresh checkout for the final run. The installer’s `--stage` option creates a fresh test directory and exits before opening the app.

- [x] Parse shell scripts and property lists. Check five translation catalogs, 517 entries each, against English keys and placeholders. Regenerate both English instruction exports in a temporary folder and compare their contents.
- [x] Compile Swift model and storage tests. Run 140 assertions against synthetic state and isolated PostgreSQL 16 clusters. Check transaction failure, stale updates, single ownership, restart, clear, restore and undo.
- [x] Check the local day boundary, cancelled events and single-task privacy. Check weekly source filters, the seven-day window, private text exclusion, paused scans and a partially unavailable source. Check focus priority, stable order, matching by task, expiry and meeting isolation.
- [x] Run 50 measured four-command batches after warmup. Fail on a dropped switch, wrong destination or incorrect note sequence. Check [performance on small and large boards](Performance.md).
- [x] Build the release executable. Compare its deployment target with `LSMinimumSystemVersion`. Both must be `26.0`. Check the architecture, expected application identifier and signature.
- [x] Produce a local ZIP, compute and verify SHA-256, test the archive, extract it and compare the installer, license and setup prompt. Reject an unknown installer argument.
- [x] Stage the extracted app, verify the copied signature and compare the executable, reader, command-line client and translations. Check MCP initialization and discover 18 tools without contacting a live board. Run `--check-install` on the extracted binary to create and reopen an isolated sample board. Verify that the portable app uses its included runtime and every Mach-O component links only system libraries. Reopen a disposable Homebrew 16 board with the packaged server.

## 3. Exercise the interface on macOS

Run these checks in an interactive session. They create test data, a separate pasteboard and a dedicated socket. Avoid using real meeting notes, credentials and window titles in fixtures.

| Command | Evidence required | Local result |
| --- | --- | --- |
| `Tools/check-ui` | Native buttons and task actions, shortcuts, six interface languages, light and dark themes, batch highlighting, keyboard focus, validation errors, receipts and undo | Passed |
| `Tools/check-ui` | Two or three participants with one shared focus, individual owners, filters, recap, saved drafts and return to the personal list | Passed |
| `Tools/check-ui` | Hidden panel, local API, CLI and MCP, fragmented UTF-8, byte limit, duplicate requests, read-only statistics and blocked remote clear confirmation | Passed |
| `Tools/check-ui --return-demo` | Switch tasks, advance the clock, see the reminder on the strip, resume in one click and recover the previous note and history | Passed |
| `Tools/check-ui --session-demo` | History, combined totals, a meeting, session finish, draft restoration and `/stats` | Passed |
| `Tools/check-ui --week-demo` | Current task, source references, isolated refresh, queued suggestion, undo and preserved draft | Passed |

## 4. Publish and verify on GitHub

Use this sequence for the initial release. For later versions, preserve public history and tag a reviewed commit. Compare source and build versions before publishing.

1. Run `git diff --cached --check` and inspect `git ls-files -s`. Build the exact staged contents. Check that no symlink, submodule, generated artifact or personal configuration entered the tree.
2. Create a single root commit for the first publication. Confirm the intended repository owner, visibility and default branch. Push only `main` to [yozeg/skydive-focus-trail](https://github.com/yozeg/skydive-focus-trail).
3. Match the remote commit and tree to the tested copy. Check the [macOS workflow](https://github.com/yozeg/skydive-focus-trail/actions/workflows/checks.yml) for that exact revision. The workflow uses a read-only token and a pinned checkout action. GUI tests remain local.
4. Tag the verified source revision and check the [release list](https://github.com/yozeg/skydive-focus-trail/releases). Verify the public archive against Git and check that the README, license, setup prompt and linked screenshots open without authentication.
5. For an ad hoc download, label the signing limitations on the release and in the README. Attach the tested ZIP and matching `.zip.sha256` by exact filename. Keep development builds private. Download both assets without authentication, verify their bytes and repeat the installation check.
6. If verification fails, hold the tag, correct the issue on a branch and rerun the failed check and its dependencies. Never upload a full working directory or a personal data backup.

## 5. Separate follow-up checks

- [x] **Development signing**. Verify the [Apple Development build](Signing.md) with Hardened Runtime after extracting the ZIP. Run storage tests against the static client.

- [ ] **Live SkyDive**. In a disposable workspace, try the setup prompt, read the current focus, switch twice, attach notes, trigger the return reminder and verify the receipt and restored context. Record human-visible latency and errors separately from local timing.
- [ ] **Intel hardware**. Run the full build and UI checks on an Intel Mac before claiming tested support. Local release checks used Apple Silicon.
- [x] **Developer ID**. Verify the timestamped signatures, notarization ticket, Gatekeeper assessment, distribution check and sample board restart after extracting the recommended ZIP.
- [ ] **First launch on a clean Mac**. Test a browser download and first launch on a second Mac without development tools.

## Publish the optional MCP bridge

1. Keep the app, bridge and release versions in sync. Run `Tools/package-mcp --update` when preparing a new version. Review the digest, release URL and [manifest](../server.json). Run `Tools/verify-release` on a clean checkout.
2. Attach `dist/skydive-focus-trail.mcpb` as a separate asset on the matching GitHub release. Clearly state the local app and Python requirements. Keep development builds private.
3. Verify the public download against the recorded SHA-256. On the upstream repository, dispatch **Publish MCP bridge** manually from `main`. The workflow checks the downloaded bytes and authenticates to the registry with GitHub OIDC.
4. Check the version and digest in the [public registry response](https://registry.modelcontextprotocol.io/v0.1/servers/io.github.yozeg%2Fskydive-focus-trail/versions/latest). Use a new version for changes to a published bundle.

For a failed upgrade, save drafts, quit the app and restore the previously saved bundle only after checking its identity. Preserve the data directory. Report the version, macOS version, architecture and reproduction steps using invented tasks.

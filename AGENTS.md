# Focus Trail for SkyDive — Agent Guide

macOS Swift/AppKit focus tracker backed by PostgreSQL 16, with a local Unix-socket/MCP bridge (`Tools/threadbar`), offline weekly transcript scanner (`Tools/week.py`), and bounded Codex coordinator (`Tools/coordinator.py`).

## Verification

- Core headless tests:
  - `Tools/check-languages`
  - `/usr/bin/python3 -B Tests/WeeklySources.py`
  - `/usr/bin/python3 -B Tests/Coordinator.py`
  - `Tools/swift-build Tests/Checks.swift -o .build/checks && .build/checks`
- Full release verification (isolated board, builds and stages app + MCP bundle):
  - `Tools/verify-release` (or `Tools/verify-release --portable`)

## Testing Policy (Mandatory — Anti-Test-Bloat)

- **Ordinary edits do NOT add tests.** Feature tweaks, refactors, UI/theme/layout polish, localization updates, copy/formatter adjustments, and CLI flag additions must not add new test files or duplicate test cases.
- **Add a test ONLY if** a regression could harm **people**, **money** (e.g., unbounded Codex worker fanout or runaway API calls), **data integrity** (e.g., PostgreSQL transactions, exclusive lock ownership, undo/clear/restore, ID non-recycling, atomic `SkyBatch` execution), **access/privacy** (e.g., meeting vs. personal isolation, transcript/secret redaction, scoped handoff/context leakage), or **take down the service**, **AND** no existing test catches that breakage.
- Never add GUI screenshot-capture harnesses, ad-hoc microbenchmark scripts, trivial getter/formatter/theme assertions, or mock theatre to `Tests/`.
- Run the existing surviving suite (`Checks.swift`, `Coordinator.py`, `WeeklySources.py`, `Tools/check-languages`) and `Tools/build` to verify changes.

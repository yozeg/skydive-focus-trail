# Security Policy

## Supported Versions

Security fixes are released for the latest `1.x` version of **Focus Trail for SkyDive** on macOS 26+ (Apple Silicon).

| Version | Supported |
| --- | --- |
| `1.11.x` | Yes |
| `< 1.11.0` | Upgrade to latest |

## Security Model & Local Boundaries

- **Local-only storage:** PostgreSQL 16 runs on a private Unix domain socket (`0600`) inside a private user directory (`0700`) with no TCP listener and no cloud backend.
- **Same-user trust boundary:** Local processes running under the same macOS user can connect to `control.sock`. Enable the MCP bridge (`Tools/threadbar --mcp` / `skydive-focus-trail.mcpb`) only in trusted clients.
- **Untrusted content:** Task titles, notes, weekly briefs, hooks and Codex responses are treated as data and never executed as commands.
- **Opt-in Accessibility features:** Window links, Skydive status observation (`;skywatch`) and safe task/Codex drafting require explicit user action or opt-in. Drafting refuses to overwrite non-empty fields and never presses Return.

## Reporting a Vulnerability

Please report security issues privately using [GitHub Security Advisories](https://github.com/yozeg/skydive-focus-trail/security/advisories/new) instead of opening a public issue.

Include:
- Affected version and macOS version
- Clear reproduction steps using synthetic/invented task data (never real credentials or private transcripts)
- Expected vs. observed impact

We aim to acknowledge reports within 72 hours and publish verified fixes promptly.

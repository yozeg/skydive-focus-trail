# Signing Focus Trail on macOS

The ordinary `Tools/build` and `Tools/package` commands create local ad hoc builds. The separate `Tools/sign` command signs a fresh copy, archives it, extracts the result and checks that the signature survives. It leaves installed apps and boards alone. A signed app exposes its developer identity. Review that identity before distributing any archive.

## Downloadable build

The recommended [Apple Silicon download](https://github.com/yozeg/skydive-focus-trail/releases/download/v1.10.0/Focus-Trail-for-SkyDive-1.10.0-macOS-arm64-Notarized.zip) includes a stapled Apple notarization ticket. The app, three PostgreSQL programs and 26 loadable modules carry timestamped Developer ID signatures. The older ZIP without `-Notarized` has an ad hoc signature and may be blocked by Gatekeeper.

After verifying the [SHA-256 file](https://github.com/yozeg/skydive-focus-trail/releases/download/v1.10.0/Focus-Trail-for-SkyDive-1.10.0-macOS-arm64-Notarized.zip.sha256), extract the archive. Run the following commands from the folder containing `Threadbar.app`. Look for acceptance with `source=Notarized Developer ID`. If either check fails, keep system protections enabled and stop the installation.

```sh
codesign --verify --strict --deep Threadbar.app
spctl --assess --type execute --verbose=2 Threadbar.app
```

For maintainers, `Tools/verify-release --portable` creates and tests the local ad hoc package in `dist/` before distribution signing. It verifies the upstream PostgreSQL archive, builds a static client and packages the server, `initdb`, `pg_ctl`, loadable modules, support files and copyright notice. The installed app looks up the bundled tools first. Plain source builds use Homebrew. A previously downloaded archive may be supplied as `FOCUS_PG_ARCHIVE`. The same SHA-256 check applies.

The staged executable’s `--check-install` mode starts a temporary sample board, verifies a restart and exits. It never opens the user’s board or contacts Codex. The packaging test also opens an isolated Homebrew 16 fixture with the new server and checks the runtime links. A clean Mac and a Gatekeeper assessment are separate checks.

## Choose the right build

| Command | Identity | Intended use |
| --- | --- | --- |
| `Tools/sign --development` | Apple Development | Test a local build on a development Mac |
| `Tools/sign` | Developer ID Application | Create a timestamped app for subsequent notarization |
| `Tools/sign --notarize PROFILE` | Developer ID Application and a Keychain profile for notarytool | Submit to Apple, wait for acceptance, staple and validate the ticket, check Gatekeeper and create the final ZIP |

The output in `dist/` has a suffix of `-Development`, `-DeveloperID` or `-Notarized` and a matching SHA-256 file. The ZIP contains `Threadbar.app`. The script never uploads a release to GitHub. Keep Apple Development archives private. Label any ad hoc downloads clearly. Announce Developer ID signing and notarization only after validating the final archive.

1. Complete Xcode setup and sign in under **Xcode → Settings → Apple Accounts**. Select the team and open **Manage Certificates**. To distribute outside the Mac App Store, obtain a [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) with its private key on this Mac. A development certificate serves a different purpose.
2. Check available signing identities locally with `security find-identity -v -p codesigning`. If more than one valid identity matches, set `FOCUS_SIGN_ID` to the intended certificate fingerprint for this command. Keep private keys, passwords, team configuration and profiles out of Git.
3. For notarization, create a Keychain profile interactively with `xcrun notarytool store-credentials FocusTrail`. Follow the prompts locally. See [Apple’s notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/).
4. Run `Tools/verify-release` and the [interactive tests](Release-checklist.md) on sample data. For a portable build run `FOCUS_LIBPQ="$(Tools/prepare-libpq --server)" Tools/sign --notarize FocusTrail` to sign the embedded tools first and submit the app to Apple. A failed submission, ticket check or signature check stops packaging.
5. Verify the SHA-256 file, install on a separate Mac and test launch and an update against disposable data. Verify the final version and the operating system's assessment before uploading the app.

## Why there is a separate client build

The ordinary Homebrew client links shared libraries on the build Mac. For Hardened Runtime, `Tools/prepare-libpq` downloads the [PostgreSQL 16.16 source archive](https://www.postgresql.org/ftp/source/v16.16/), verifies a pinned SHA-256 and builds a minimal static client for the private local Unix socket. The app includes the PostgreSQL copyright notice. The signing step checks dynamic library paths and keeps library validation enabled. With `--server` the same script also builds a relocatable PostgreSQL runtime. Without it, the app requires Homebrew PostgreSQL 16.

The signing script prepares the client by default. To reuse the same verified libraries for additional builds in this checkout, run the following in a single shell.

```sh
export FOCUS_LIBPQ="$(Tools/prepare-libpq)"
Tools/sign --development
```

When updating the pinned release, compare the archive with the upstream SHA-256, rebuild from a new temporary directory and rerun the storage tests with `FOCUS_LIBPQ` exported.

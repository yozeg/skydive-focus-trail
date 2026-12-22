# Signing Focus Trail on macOS

The ordinary `Tools/build` and `Tools/package` commands create local ad hoc builds. The separate `Tools/sign` command signs a fresh copy, archives it, extracts the result and checks that the signature survives. It leaves installed apps and boards alone. A signed app exposes its developer identity. Review that identity before distributing any archive.

## Choose the right build

| Command | Identity | Intended use |
| --- | --- | --- |
| `Tools/sign --development` | Apple Development | Test a local build on a development Mac |
| `Tools/sign` | Developer ID Application | Create a timestamped app for subsequent notarization |
| `Tools/sign --notarize PROFILE` | Developer ID Application and a Keychain profile for notarytool | Submit to Apple, wait for acceptance, staple and validate the ticket, check Gatekeeper and create the final ZIP |

The output in `dist/` has a suffix of `-Development`, `-DeveloperID` or `-Notarized` and a matching SHA-256 file. The ZIP contains `Threadbar.app`. The script never uploads a release to GitHub. Reserve public application downloads for successful notarized builds. The source code remains available separately.

1. Complete Xcode setup and sign in under **Xcode → Settings → Apple Accounts**. Select the team and open **Manage Certificates**. To distribute outside the Mac App Store, obtain a [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) with its private key on this Mac. A development certificate serves a different purpose.
2. Check available signing identities locally with `security find-identity -v -p codesigning`. If more than one valid identity matches, set `FOCUS_SIGN_ID` to the intended certificate fingerprint for this command. Keep private keys, passwords, team configuration and profiles out of Git.
3. For notarization, create a Keychain profile interactively with `xcrun notarytool store-credentials FocusTrail`. Follow the prompts locally. See [Apple’s notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/).
4. Run `Tools/verify-release` and the [interactive tests](Release-checklist.md) on sample data. Run `Tools/sign --notarize FocusTrail` to send the signed app to Apple. A failed submission, ticket check or signature check stops packaging.
5. Verify the SHA-256 file, install on a separate Mac and test launch and an update against disposable data. Verify the final version and the operating system's assessment before uploading the app.

## Why there is a separate client build

The ordinary Homebrew client links shared libraries on the build Mac. For Hardened Runtime, `Tools/prepare-libpq` downloads the [PostgreSQL 16.16 source archive](https://www.postgresql.org/ftp/source/v16.16/), verifies a pinned SHA-256 and builds a minimal static client for the private local Unix socket. The app includes the PostgreSQL copyright notice. The signing step checks dynamic library paths and keeps library validation enabled. PostgreSQL server tools remain a separate runtime requirement for PostgreSQL boards.

The signing script prepares the client by default. To reuse the same verified libraries for additional builds in this checkout, run the following in a single shell.

```sh
export FOCUS_LIBPQ="$(Tools/prepare-libpq)"
Tools/sign --development
```

When updating the pinned release, compare the archive with the upstream SHA-256, rebuild from a new temporary directory and rerun the storage tests with `FOCUS_LIBPQ` exported.

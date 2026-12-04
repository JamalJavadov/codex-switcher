<p align="center">
  <img src="Resources/GoyAlma.png" alt="GöyAlma blue apple mascot" width="128">
</p>

<h1 align="center">Codex Account Switcher</h1>

<p align="center">
  A native macOS dashboard for your Codex accounts, built by <a href="https://itsgoyalma.com/az">GöyAlma</a>.
</p>

<p align="center">
  <a href="https://github.com/JamalJavadov/codex-switcher/releases/latest/download/Codex-Account-Switcher-macOS.dmg"><strong>Download for macOS</strong></a>
  · <a href="https://github.com/JamalJavadov/codex-switcher/releases/latest">Release notes</a>
  · <a href="LICENSE">MIT license</a>
</p>

## Install on macOS

Codex Account Switcher requires **macOS 14 or later**. The universal build contains both Apple silicon and Intel executables. Desktop switching requires the [OpenAI desktop app](https://learn.chatgpt.com/docs/app), which is available for Apple silicon Macs. The [Codex CLI](https://github.com/openai/codex) also supports browser sign-in and quota lookups, including on Intel Macs with a compatible CLI build.

1. [Download the DMG](https://github.com/JamalJavadov/codex-switcher/releases/latest/download/Codex-Account-Switcher-macOS.dmg).
2. Open the disk image and drag **Codex Account Switcher** into **Applications**.
3. Open the app from **Applications**. In the Azerbaijani interface, choose **Hesab əlavə et** to import your current Codex account or sign in to another account through OpenAI in your browser.

The GitHub build is ad-hoc signed and Apple notarization is unavailable for this release. If macOS blocks the first launch, verify that the file came from the GitHub release and compare it with the published SHA-256 checksum. Apple documents how to approve an individual trusted app in **System Settings → Privacy & Security**. [Apple’s first-launch instructions](https://support.apple.com/en-us/102445)

<details>
<summary>Verify the download</summary>

Download the DMG and its `.sha256` file from the [same GitHub release](https://github.com/JamalJavadov/codex-switcher/releases/latest), save them together, and run this command in that directory.

```bash
shasum -a 256 -c Codex-Account-Switcher-macOS.dmg.sha256
```

</details>

## What you can do

- Organize multiple accounts with names, labels, notes, colors, and drag-and-drop ordering.
- See subscription plans, remaining quota, and the next reset in the Mac’s local time. Refresh one account or let the app refresh in the background.
- Identify profiles using the same login or workspace. Accounts using the same login share a quota reading.
- Import the active session with **Sinxronlaşdır** and switch profiles from the dashboard.
- Explicitly request a measured increase in usage with **1% istifadə et**. This sends real Codex requests and can exceed one percentage point.

![Codex Account Switcher dashboard with fictional profiles](docs/screenshots/dashboard.png)

## Account switching and privacy

Switching uses file-based ChatGPT OAuth credentials in the selected `CODEX_HOME`, which defaults to `~/.codex`. Sign in through the official OpenAI browser flow. Saved authentication payloads are stored in macOS Keychain. The local profile file holds metadata such as display names, email labels, and preferences.

Save active Codex work before switching. The switcher asks Codex Desktop to quit, verifies the account identities, installs the selected credentials, and reopens Desktop. If a CLI session is still running, finish and close it before retrying. When an account launch fails, the switcher can roll back if the written credentials remain unchanged.

The optional **1% istifadə et** action is limited to 12 requests per selected account and 10 minutes to start new requests. Batch mode uses one verified account per workspace. Delayed accounting and concurrent Codex requests can affect the observed change.

See the [security policy](SECURITY.md) for reporting instructions and sensitive data handling.

## Build from source

Install Xcode 16 or later, or a Swift 6 toolchain and the macOS build utilities.

```bash
git clone https://github.com/JamalJavadov/codex-switcher.git
cd codex-switcher
swift test
./Scripts/build_app.sh
open "build/Codex Account Switcher.app"
```

To explore the interface with fictional profiles, launch the bundled executable with preview mode enabled.

```bash
CODEX_SWITCHER_PREVIEW_DATA=1 "build/Codex Account Switcher.app/Contents/MacOS/CodexAccountSwitcher"
```

To build the universal release with Xcode, run `./Scripts/package_release.sh`. The DMG and checksum are written to `build/`.

## Contribute

See the [contribution guide](CONTRIBUTING.md) and [issue tracker](https://github.com/JamalJavadov/codex-switcher/issues).

Codex Account Switcher is an independent MIT-licensed project by [GöyAlma](https://itsgoyalma.com/az), unaffiliated with OpenAI.

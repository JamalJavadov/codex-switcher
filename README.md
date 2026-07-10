# Codex Account Switcher

A native macOS utility for developers who work with multiple Codex accounts. See every account's Codex usage limits in one dashboard and switch accounts without manually replacing authentication files.

> This is an independent community project and is not affiliated with or endorsed by OpenAI.

![Codex Account Switcher dashboard](docs/screenshots/dashboard.png)

## Why it exists

Managing several Codex accounts normally means checking limits account by account, signing out, signing back in, and keeping track of which account is active. Codex Account Switcher brings that workflow into one focused desktop app.

## Features

- Manage up to 10 Codex account profiles.
- View the remaining percentage for each account's short-term and weekly limit windows.
- Refresh one account or all accounts from a single dashboard.
- Switch the active Codex account with one click.
- Add the currently active account or connect another account through the official OpenAI browser login.
- Keep authentication data in macOS Keychain rather than in the project or profile metadata file.
- Automatically refresh usage information every five minutes.
- Use a fully native dark-mode macOS interface built with SwiftUI.

## Add an account

![Add a Codex account](docs/screenshots/add-account.png)

You can import the account currently active in Codex or open the official browser login flow for a different account. The app never asks for or stores your OpenAI password.

## Technology

- Swift 6
- SwiftUI
- macOS Security framework / Keychain Services
- Swift Package Manager
- Codex app-server protocol for rate-limit data

## Security model

- Authentication payloads are stored as Keychain generic-password items with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
- Profile metadata contains names, labels, colors, timestamps, and the active profile ID only. It is written with `0600` permissions.
- Temporary isolated `CODEX_HOME` directories used for login and usage checks are created with private permissions and removed after use.
- The active Codex authentication file remains in the standard `~/.codex/auth.json` location expected by Codex.
- Build output, environment files, authentication files, credentials, keys, and signing artifacts are excluded by `.gitignore`.

Read [SECURITY.md](SECURITY.md) before reporting a vulnerability or sharing diagnostic files.

## Requirements

- macOS 14 or later
- Xcode 16+ or a Swift 6 toolchain
- ChatGPT/Codex installed in `/Applications`, or the Codex executable available at `~/.local/bin/codex`
- At least one Codex account for live usage data

## Build from source

```bash
git clone https://github.com/JamalJavadov/codex-switcher.git
cd codex-switcher
swift test
./Scripts/build_app.sh
open "build/Codex Account Switcher.app"
```

The build script creates an ad-hoc signed application bundle locally. It does not produce a notarized distribution build.

## How account switching works

1. The selected profile's authentication payload is loaded from Keychain.
2. If Codex is running, the app asks it to quit before changing the active authentication file.
3. The current account is preserved in Keychain, and the selected account becomes the active `~/.codex/auth.json`.
4. Codex is reopened with the selected account.

Save any in-progress work before switching accounts.

## Project structure

```text
.
├── Package.swift
├── Resources/
│   └── Info.plist
├── Scripts/
│   ├── build_app.sh
│   └── make_icon.swift
├── Sources/CodexAccountSwitcher/
├── Tests/CodexAccountSwitcherTests/
└── docs/screenshots/
```

## Development

Run the test suite:

```bash
swift test
```

Launch the safe preview dataset used for screenshots:

```bash
CODEX_SWITCHER_PREVIEW_DATA=1 swift run CodexAccountSwitcher
```

Preview mode uses fictional `example.com` labels and never reads real account credentials.

## Contributing

Contributions and focused bug reports are welcome. Please never attach `auth.json`, Keychain exports, login URLs, tokens, or other credentials to an issue.

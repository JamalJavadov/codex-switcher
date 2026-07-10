# Security Policy

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting feature for this repository when available. If private reporting is unavailable, open a minimal issue asking for a private contact channel without including exploit details or sensitive data.

Never include any of the following in an issue, screenshot, log, or pull request:

- `~/.codex/auth.json`
- access, refresh, or ID tokens
- browser login URLs or temporary login codes
- Keychain exports
- `.env` files, private keys, or signing certificates
- real account email addresses unless they are intentionally public

## Local data handling

Codex Account Switcher stores authentication payloads in macOS Keychain. The local profile state contains metadata only. Temporary authentication copies used for login and rate-limit checks are permission-restricted and removed after the operation.

## Before committing

Review the staged file list and run a secret scanner before every public push:

```bash
git diff --cached --name-only
git diff --cached
```

If a credential was ever committed, removing the file from the latest commit is not enough. Revoke or rotate the credential first, then purge it from the repository history before publishing.

# Security Policy

## Reporting a vulnerability

Please use [GitHub's private vulnerability reporting](https://github.com/JamalJavadov/codex-switcher/security/advisories/new) to contact GöyAlma about a suspected vulnerability. Include the affected version and steps using fictional data.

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
gitleaks git --staged --redact
```

If a credential was ever committed, removing the file from the latest commit is not enough. Revoke or rotate the credential first, then purge it from the repository history before publishing.

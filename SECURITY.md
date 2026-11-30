# Security Policy

## Supported Versions

Only the latest released version of **Atlas** is actively supported with bug fixes and security updates.

| Version | Supported |
| ------- | --------- |
| 2.x     | ✅ Yes    |
| < 2.0   | ❌ No     |

## Reporting a Vulnerability

If you discover a security issue or privacy concern in Atlas, please report it responsibly instead of opening a public issue:

1. Use **GitHub Private Vulnerability Reporting** under the **Security → Advisories** tab of this repository:
   https://github.com/MargeLenders/Atlas/security/advisories/new
2. Include a clear description of the issue, steps to reproduce, and your macOS version.

You can expect an initial response within a few days. Once confirmed, a fix will be released and credited if you wish.

## Security & Privacy Model

- **100% offline:** Atlas makes no network requests and collects zero telemetry, analytics, or personal data.
- **Local storage only:** Automations and backups are stored locally in `~/Library/Application Support/Atlas/`.
- **Accessibility permission:** Required solely to read live menu items from running apps, listen for configured global shortcuts (`CGEventTap`), and send synthetic keystrokes locally.
- **No external dependencies:** Built exclusively with Apple's native frameworks.

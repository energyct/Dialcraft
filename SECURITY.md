# Security Policy

## Supported Versions

| Version | Supported |
| ------- | --------- |
| 1.2.x   | Yes       |
| < 1.2.0 | No        |

## Security & Privacy Architecture

Band11Face is engineered to minimize attack surface and keep all personal data strictly on-device:

- **Keychain-only secret storage**: Your 16-byte Xiaomi BLE Auth Key is stored exclusively in the iOS Keychain using `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` (no custom `kSecAttrAccessGroup`, never backed up to iCloud/iTunes). It is never written to `UserDefaults`, logs, crash reports, or git.
- **100% offline**: Zero third-party servers, zero cloud accounts, zero analytics, zero ads, and zero external Swift packages.
- **No firmware or OTA commands**: `MassDataType` intentionally includes only `watchface = 16`. Firmware flashing and OTA commands are omitted by design.
- **Metadata-stripped local photos**: Background images saved inside the local design library are resized to `212×520` and re-encoded as JPEG without EXIF/GPS metadata, with `isExcludedFromBackup = true` and iOS file protection enabled.
- **Sanitized diagnostics**: The copyable diagnostic report intentionally omits your Auth Key and device serial number.

## Reporting a Vulnerability

If you discover a security vulnerability in Band11Face:

1. **Do NOT open a public GitHub issue.**
2. Use **GitHub Private Vulnerability Reporting** under the repository's **Security** tab (`Security → Report a vulnerability`).
3. Include clear reproduction steps, affected version/commit, and expected vs. actual behavior.

## What Never to Post Publicly

When filing bugs or asking for help in issues or discussions, **never include**:
- Your 32-character hexadecimal BLE Auth Key
- Your Xiaomi account email or password
- Device serial numbers or full MAC addresses
- Unredacted screenshots containing personal information

If you accidentally paste your Auth Key or Xiaomi password anywhere public, change your Xiaomi password immediately and re-pair your band to rotate the Auth Key.

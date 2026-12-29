# Contributing to Dialcraft

Thank you for your interest in contributing to **Dialcraft** (watchface studio for Xiaomi Smart Band 11)! Please read these guidelines carefully before opening an issue or pull request.

## Core Rules (Non-Negotiable)

1. **Clean-room engineering only**
   - Never decompile, disassemble, or copy code or graphic assets from closed-source apps.
   - Never invent BLE UUIDs, protobuf fields, binary offsets, or watchface data source codes. Every protocol change must cite verified open-source references (`Gadgetbridge`, `Aem2512/Facet`, `AstroBox-NG`, `vela-band-facekit`, `xiaomi-band-ios-export`) or your own hardware Bluetooth captures.
2. **Never add firmware or OTA capabilities**
   - `MassDataType` in `BandKit/Sources/BandKit/Protocol/MassFraming.swift` must remain strictly limited to `watchface = 16`. PRs adding firmware/OTA commands will not be accepted.
3. **Zero sensitive data leakage**
   - Auth Keys and session keys must stay exclusively in memory or the iOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, no custom `kSecAttrAccessGroup`).
   - Do not introduce `UserDefaults`, analytics, third-party servers, ads, or external Swift package dependencies.
4. **Compatibility**
   - Maintain **iOS 16.0+** and **Swift 5.9** compatibility (avoid iOS 17+ APIs such as `@Observable`, `ContentUnavailableView`, or two-parameter `.onChange`).
   - Keep source files focused and under 800 lines.

## Local Development & Testing

`BandKit` (protocol, crypto, framing, session, and `5A A5 34 12` watchface compiler) is a standalone Swift package that runs unit tests on macOS without a physical device:

```bash
swift test --package-path BandKit
```

To generate the full iOS Xcode project (requires [XcodeGen](https://github.com/yonaskolb/XcodeGen)):

```bash
xcodegen generate
open Dialcraft.xcodeproj
```

## Pull Request Process

1. Fork the repository and create a feature branch from `main`.
2. Write unit tests in `BandKit/Tests/BandKitTests/` for protocol or compiler changes (Arrange-Act-Assert style).
3. Ensure `swift test --package-path BandKit` passes and the GitHub Actions workflow **Build & Test iOS** is green.
4. Use [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`).
5. Fill out the pull request checklist completely.

By contributing to Dialcraft, you agree that your contributions will be licensed under the **GNU Affero General Public License v3.0 (AGPL-3.0)** (see [LICENSE](LICENSE)).

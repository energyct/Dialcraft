# Changelog

All notable changes to **Dialcraft** (watchface studio for Xiaomi Smart Band 11) will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.4.1] - 2026-12-29

### Fixed
- **Security & parser hardening**:
  - Pinned `actions/checkout` to an immutable commit SHA with `persist-credentials: false`, passed release tags strictly via `env:` with regex validation in `release.yml`, and added `--enable-code-coverage` plus string-aware Swift comment scanning in `build-ios.yml`.
  - Hardened `MiFitnessManifestReader` (`0700` + `FileProtectionType.complete` temp dir, symlink rejection via `validateRegularFile` and `SQLITE_OPEN_NOFOLLOW`, `64 MB` file cap, `8 MB` SQLite blob limit, `SQLITE_BLOB` type check, enumeration cap, explicit error differentiation).
  - Hardened `MiFitnessRegisterListParser` (exact `bplist00` header, `tableStart` bounds, `8 MB` size cap, `memo` + cycle detection + step cap, strict ASCII/UTF-16BE decoding, overflow-safe UID/ref parsing, indirect `NSDictionary` UID resolution, `NSMutableString` unwrapping, redacted descriptions, non-key-prefix IDs).
  - Mechanically scrubbed 32+ character hex strings in `SanitizedLogEntry`, omitted connected device name from diagnostic reports, and added strict path validation and backup deduplication in `DesignIndexStore` (throwing `.unreadableIndex` when backup creation fails).
- **BLE & session lifecycle**:
  - Split `XiaomiSession` transport logic into `XiaomiSession+Transport.swift`, enforced `l2.opcode == .writeEnc` on post-auth `.pb` packets, guarded `handleSessionConfig` against unsolicited `opcode=2` bursts, handled `opcode=3` stop requests, canceled background tasks in `deinit`, rolled back `inFlight` entries on write failure, and tracked real `highestSentMassPart`.
  - Hardened `CoreBluetoothManager` with waiter tokens, stored timeout tasks, `MainActor.assumeIsolated`, peripheral/characteristic identity guards, and `ContinuousClock` write deadlines.
  - Updated `KeychainStore` to prefer `SecItemUpdate`, purge the legacy service after save, and avoid loading secret bytes in `hasAuthKey()`.
- **Accessibility, contrast & localization**:
  - Added Light/Dark adaptive `AccentColor` (`>= 4.5:1` with white) and `SemanticTone` palette for Light Mode contrast.
  - Added VoiceOver labels/values/traits, `44×44` tap targets, `accessibilityReduceMotion`, `dynamicTypeSize` hero stacking, `VoiceOverAnnouncer` feedback, and dark environment scoping on preview surfaces.
  - Standardized runtime error/log strings and localized all remaining `BandKitL10n` and `App` strings (EN/IT), fixing `ID: %@ · v%llu`.
  - Added `site/_headers` (strict CSP) and accessibility improvements across `site/index.html` and `site/styles.css`.
- **Reliability & tests**:
  - Fixed `WatchfaceRenderer` EXIF orientation/downscale blur order, added preview `NSCache`, enforced `preferredRange = .standard` and `toRawImage` bounds, and moved Mi Fitness import off the main actor.
  - Expanded `BandKitTests` covering `NSDictionary`, UTF-16BE, cycles, overflow UIDs, unsolicited `opcode=2`, `opcode=3`, plaintext post-auth rejection, `L1StreamParser` caps, `SanitizedLogEntry` redaction, backup failures, BGRA/RLE4 edges, and `.list` widgets.

## [1.4.0] - 2026-12-26

### Added
- **Direct 100% offline Auth Key import from Mi Fitness (`manifest.sqlite`)**: pick `On My iPhone → Mi Fitness → MHWCahe → ... → VirtualDevice_registerList → manifest.sqlite` (or its folder) in **Settings → Import from Mi Fitness (no password)** to extract the 32-hex BLE Auth Key directly into the iOS Keychain without a computer or Xiaomi password.
- Pure-Swift, bounds-checked `MiFitnessRegisterListParser` (safe `bplist00` + `NSKeyedArchiver` reader — zero `NSKeyedUnarchiver` class instantiation) in `BandKit`, with full unit tests in `MiFitnessRegisterListParserTests`.
- Read-only system `SQLite3` wrapper (`MiFitnessManifestReader`) that cleans up its isolated temporary copy immediately in `defer` and never logs sensitive values.
- Multi-device picker sheet when more than one paired device is found (displays name & model only, never prints the raw Auth Key).
- Updated **Auth Key Guide** (Method 1: Mi Fitness import; Method 2: manual) and EN/IT String Catalog entries.

## [1.3.0] - 2026-12-26

### Added
- **Safe design index storage (`DesignIndexStore`)**: prevents silent data loss if `designs.json` becomes unreadable or corrupted — preserves a timestamped backup (`designs.backup-YYYYMMDD-HHmmss.json`) and blocks overwrites until resolved, surfacing a clear warning banner in Home and Settings.
- **In-app Auth Key setup guide (`AuthKeyGuideSheet`)**: 4-step walkthrough with links to community documentation (`Gadgetbridge`, `huami-token`) and live inline hex validation (`X/32` counter + specific error explanations for invalid prefix, length, non-hex characters, or whitespace/formatting).
- **English + Italian localization via Xcode String Catalogs**: `App/Localizable.xcstrings`, `App/InfoPlist.xcstrings`, and `BandKit/Sources/BandKit/Resources/Localizable.xcstrings` (`defaultLocalization: "en"`, full Italian `it` translations).
- **Visual README showcase banner** (`docs/images/showcase.png`).
- **Firmware Compatibility Report** GitHub Issue template (`.github/ISSUE_TEMPLATE/compatibility_report.yml`) and explicit AGPL-3.0 / App Store licensing note in `README.md`.
- Unit tests in `DesignIndexStoreTests` and expanded `AuthKeyValidation` tests in `XiaomiCryptoTests`.

### Changed
- **Permanent Bundle ID**: migrated from `com.personal.band11face` to `io.github.energyct.dialcraft` (Keychain service `io.github.energyct.dialcraft.authkey`, with legacy service read fallback).
- Primary local design storage folder updated to `Application Support/Dialcraft` with one-time copy migration from `Band11Face`.

## [1.2.0] - 2026-12-26

### Added
- **Home dashboard** as the default landing tab with a midnight-navy hero card, live Band status, battery progress bar, model/firmware badges, and contextual CTA.
- **Direct `.bin` / `.face` installer card** on Home with header inspection (ID, size, short MD5), live transfer progress, and one-tap install.
- **2×2 Quick Actions grid** (`Create`, `Import .bin`, `My Designs`, `My Band`).
- **Saved Designs carousel** on Home with one-tap **Edit** (opens directly in the studio editor) and **Install**.
- **Featured presets strip** and compact **Overview & Tips** section.
- Shared editor state in `BandViewModel` (`editorDesign`, `editorPhoto`) for seamless Home-to-Editor navigation.

## [1.1.0] - 2026-12-26

### Added
- **Full seconds support across all 4 clock layouts**:
  - Horizontal (`HH:MM:SS`): **Compact** (`10:09₄₂`) and **Inline** (`10:09:42`) styles with automatic width fitting for `212 px`.
  - Stacked: 3-row (`HH / MM / SS`) layout.
  - Analog & Hybrid: ticking (`1000 ms`) or smooth (`30 ms`) second hand (`src = "1811"`).
  - Dedicated customizable **seconds color** with backward-compatible JSON decoding for previously saved designs.
- Commercial UI component suite (`AppChrome.swift`): realistic metallic capsule bezel preview, live rendered preset thumbnails, visual 2×2 metric slot picker, status pills, toast banners, empty states, and native haptic feedback (iOS 16+).
- Pinned frosted bottom action bar in the editor (`Save`, `Export .bin`, `Install on Band`).
- **Open-Source Licenses & Legal Notices** sheet in Settings.
- Dynamic version display read from `Bundle.main`.

## [1.0.0] - 2026-12-25

### Added
- Custom `1024×1024` RGB App Icon (no alpha channel) and `AccentColor` asset catalog.
- Apple Privacy Manifest (`App/PrivacyInfo.xcprivacy`) declaring zero tracking and zero collected data.
- Multi-screen **Always-On Display (OLED)** compilation (`"norm"` + `"night"`) in `WatchfaceContainerBuilder`.
- Analog and Hybrid watchface layouts with rotating hour/minute/second `.hand` widgets (`0x30`) and blinking separator `.animation` records (`kind = 4`).
- 10 health, activity, system, and weather metrics (Steps, Heart Rate, Battery, Calories, SpO2, Stress, Sleep Score, Standing, Temperature, Weather `3031`) with Number, Ring, and Bar display styles.
- Original CoreGraphics vector icon set (metrics, status icons, and 10 Xiaomi weather condition icons).
- Background modes: solid, gradient (vertical/diagonal/radial), and photo with zoom, vertical offset, Gaussian blur, and dim overlay.
- Local non-sensitive design library (`DesignLibraryStore`) with metadata-stripped `212×520` JPEGs excluded from iCloud backup.
- 3-page onboarding flow and tabbed navigation (`Create`, `My Band`, `Settings`).

### Security
- Upgraded Keychain accessibility to `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
- Removed device serial number from the copyable diagnostic report.
- Cleaned up stale exported `band11_*.bin` temporary files on app launch.
- Switched `UIRequiredDeviceCapabilities` to `arm64`.

## [0.3.0] - 2026-12-25

### Added
- Native pure-Swift watchface compiler in `BandKit` (`RLE4Encoder`, `WatchfaceContainerBuilder`, `WatchfaceDesign`) matching the Xiaomi `5A A5 34 12` container (`0x16 = 1`, 160-byte screen header, BGRA RLE4 `0x5AA521E0`).
- CoreGraphics `scale = 1.0` renderer and SwiftUI watchface editor (`212×520`, capsule `R = 106 px`) — **verified on real Xiaomi Smart Band 11 (`M2616B1`, FW `4.200.086`)**.
- Dynamic L1 patience during MASS uploads respecting negotiated `sendTimeoutMs` (10–15 s).

### Fixed
- Suppressed spurious disconnect log during intentional reconnection to the same peripheral UUID.

## [0.2.0] - 2026-12-25

### Added
- Watchface file parser (`5A A5 34 12`), MD5/CRC-32 IEEE checksums, and MASS framing (`data_type = 16` only, zero firmware/OTA).
- Watchface list, activate, remove, and upload with resume support and live progress — **verified on real Xiaomi Smart Band 11 (`M2616B1`, FW `4.200.086`)**.

## [0.1.0] - 2026-12-25

### Added
- CoreBluetooth V2 BLE discovery (including system-connected `FE95` peripherals), GATT inspection (`0050`, `005E`, `005F`).
- Keychain-only 16-byte Auth Key storage (no custom access group, works with free Apple ID sideloading).
- SAR Layer 1 framing, AES-128-CTR / AES-128-CCM / HMAC-SHA256 session crypto, mutual authentication, device info & battery reading — **verified on real Xiaomi Smart Band 11**.

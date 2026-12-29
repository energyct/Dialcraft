<div align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="Dialcraft App Icon" width="120" height="120" />

  <h1>Dialcraft</h1>

  <p>
    <strong>Dialcraft: watchface studio for Xiaomi Smart Band 11</strong> — an open-source, 100% offline iOS app to design, compile, and install custom watchfaces.
  </p>

  <p>
    <a href="https://github.com/energyct/Dialcraft/actions/workflows/build-ios.yml">
      <img src="https://github.com/energyct/Dialcraft/actions/workflows/build-ios.yml/badge.svg" alt="Build iOS" />
    </a>
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/license-AGPL--3.0-blue.svg" alt="License: AGPL-3.0" />
    </a>
    <img src="https://img.shields.io/badge/iOS-16.0%2B-000000.svg?logo=apple" alt="iOS 16.0+" />
    <img src="https://img.shields.io/badge/Swift-5.9-F05138.svg?logo=swift&logoColor=white" alt="Swift 5.9" />
    <img src="https://img.shields.io/badge/privacy-100%25%20offline-10B981.svg" alt="100% Offline" />
  </p>

  <p>
    No third-party servers &bull; No cloud accounts &bull; No analytics &bull; No ads &bull; No firmware/OTA code
  </p>

  <br />
  <img src="docs/images/showcase.png" alt="Dialcraft watchface showcase for Xiaomi Smart Band 11" width="840" />
</div>

---

## Table of Contents

- [Features](#features)
- [Hardware & Compatibility](#hardware--compatibility)
- [Installation](#installation)
- [Getting Started & Auth Key](#getting-started--auth-key)
- [Architecture & Protocol Stack](#architecture--protocol-stack)
- [Privacy & Security](#privacy--security)
- [Building & Running Tests](#building--running-tests)
- [Contributing](#contributing)
- [Acknowledgments](#acknowledgments)
- [License & Disclaimer](#license--disclaimer)

---

## Features

- **Home Dashboard**
  - Live Band status hero card with battery progress bar, model/firmware badges, capsule watch preview, and contextual action button.
  - 2×2 quick actions grid (*Create*, *Import `.bin`*, *My Designs*, *My Band*).
  - **Direct `.bin` / `.face` installer** right on Home — inspect header metadata (ID, size, short MD5) and install with live upload progress.
  - Horizontal carousel of your saved designs with one-tap **Edit** and **Install**, plus curated presets and overview stats.
- **Native Watchface Studio (`212×520`, capsule `R = 106 px`)**
  - Pixel-exact CoreGraphics preview framed in a metallic Band bezel, with toggleable **Normal / Always-On** preview and safe-area capsule guides.
  - **6 ready-to-use presets**: *Ocean Digital*, *Minimal OLED*, *Fitness Pro*, *Classic Analog*, *Weather & Health*, and *Photo Clean*.
  - **Backgrounds**: solid color, gradient (vertical, diagonal, radial), or custom photo (`PhotosPicker`) with zoom, vertical offset, Gaussian blur, and dimming.
  - **4 Clock Layouts & Full Seconds Support**:
    - *Horizontal* (`HH:MM` or `HH:MM:SS` in **Compact** or **Inline** style with automatic width fitting for `212 px`)
    - *Stacked* (`HH / MM` or 3-row `HH / MM / SS`)
    - *Analog* (dial + rotating hour/minute/second `.hand` widgets `0x30`)
    - *Hybrid* (analog dial + compact digital clock)
    - Dedicated seconds color, **ticking (1s)** or **smooth (`30 ms`)** second hand, 5 font styles × 5 weights, 12h/24h with AM/PM, optional blinking separator, independent minute color, and subtle text shadow.
  - **Date & Custom Label**: 6 formats (including weekday, month name, and year) in English and Italian, plus optional custom text label.
  - **4 Complication Slots** (*2×2 Grid*, *Centered*, or *Compact* layout): Steps, Heart Rate, Battery, Calories, SpO2, Stress, Sleep Score, Standing, Temperature, and Weather (`3031`) rendered as **Number + Icon**, **Progress Ring**, or **Progress Bar**.
  - **Always-On Display (OLED)**: dual-screen native compilation (`"norm"` + `"night"`) on pure black with adjustable brightness (seconds automatically hidden on AOD to preserve battery).
  - **Status Icons**: disconnected Bluetooth (`2041`), Do Not Disturb (`1841`), and Lock (`3041`).
- **On-Device Design Library & File Export**
  - Save, reload, and manage designs locally (photos resized to `212×520` JPEG with EXIF/GPS stripped and excluded from iCloud backup).
  - Export compiled `.bin` files via `ShareLink` or import external `.bin` / `.face` watchfaces.
- **BLE Device Management**
  - Discovers `FE95` bands even when already system-connected to iOS.
  - Mutual BLE V2 authentication, encrypted model/firmware/battery readout, watchface list, activate, remove, and resumable MASS upload (`data_type = 16`).

---

## Hardware & Compatibility

| Component | Details |
| :--- | :--- |
| **Verified Watch** | Xiaomi Smart Band 11 (`M2616B1`, firmware **`4.200.086`**) |
| **Other Firmwares / Variants** | *Unverified — help us test!* (see below) |
| **Display Geometry** | `212 × 520 px`, capsule corner radius `R = 106 px` (OLED) |
| **Watchface Container** | Native Xiaomi `5A A5 34 12` (`0x16 = 1`, 160-byte screen header, BGRA RLE4 `0x5AA521E0`) |
| **App Languages** | English & Italian (via Xcode String Catalogs `.xcstrings`) |
| **iOS Requirement** | iOS `16.0+` (no jailbreak required) |
| **Dependencies** | Apple SDK frameworks only — zero external Swift packages |

> **Verified end-to-end on real hardware (`M2616B1`, FW `4.200.086`)**: 1-tap offline Auth Key import from Mi Fitness `manifest.sqlite`, BLE V2 discovery/auth/battery reading, external `.bin` upload with native resume (`resume=85910`, `slice=6144`, auto-activation), and custom watchfaces compiled natively by Dialcraft.
>
> **Tested on another firmware or hardware revision?** Only **`4.200.086`** has been verified so far. Open **Settings → Advanced Diagnostics → Copy sanitized report** (which automatically omits your serial number, connected device name, and Auth Key) and submit a [**Firmware Compatibility Report**](https://github.com/energyct/Dialcraft/issues/new?template=compatibility_report.yml).

---

## Installation

### Option A — Install Prebuilt `.ipa` (No Mac Required)

1. Download the latest **`Dialcraft-*-unsigned.ipa`** from [**Releases**](https://github.com/energyct/Dialcraft/releases).
2. Sideload the `.ipa` onto your iPhone using a standard sideloading tool:
   - [Sideloadly](https://sideloadly.io/) (Windows / macOS)
   - [SideStore](https://sidestore.io/) or [AltStore](https://altstore.io/)
3. On your iPhone, trust the developer certificate under **Settings → General → VPN & Device Management**.
4. *(Free Apple ID note: sideloaded apps need to be refreshed every 7 days; your Auth Key in the iOS Keychain is preserved as long as you keep the same bundle ID.)*

### Option B — Build from Source (macOS + Xcode)

Requires Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/energyct/Dialcraft.git
cd Dialcraft
xcodegen generate
open Dialcraft.xcodeproj
```

Select your signing team in Xcode, choose your iPhone, and run (`Cmd + R`).

---

## Getting Started & Auth Key

1. **Import your Xiaomi BLE Auth Key (16 bytes / 32 hex chars) — zero password required:**
   - **Recommended (100% offline on iPhone):** Open **Dialcraft → Settings → Import from Mi Fitness (no password)** and select `On My iPhone → Mi Fitness → MHWCahe → (folder) → VirtualDevice_registerList → manifest.sqlite` (or its `VirtualDevice_registerList` folder) via the native iOS Files picker. Dialcraft opens a temporary read-only copy, extracts only the 32-hex `encryptKey` into your hardware-backed Keychain, and deletes the temporary copy immediately.
   - **Alternative (manual):** Use community open-source tools/guides such as [Gadgetbridge's Xiaomi pairing documentation](https://gadgetbridge.org/basics/pairing/xiaomi-auth-key/) or [huami-token](https://codeberg.org/argrento/huami-token) locally, then paste the 32-character hex key in **Settings → Auth Key**.
   - Dialcraft **never asks for your Xiaomi password** and never connects to Xiaomi servers.
2. **Force-close the official Mi Fitness app** (swipe up from the app switcher) — iOS does not allow two apps to share the Band's BLE session simultaneously.
3. Go to **My Band → Search for Band → Connect & Authenticate**.
4. Create a watchface in **Create** or import a `.bin` / `.face` file directly from **Home**, then tap **Install on Band**.

---

## Architecture & Protocol Stack

```text
Dialcraft/
├── BandKit/                        # Standalone pure-Swift package (macOS-testable)
│   ├── Sources/BandKit/
│   │   ├── Compiler/               # RLE4Encoder, WatchfaceContainerBuilder, WatchfaceDesign
│   │   ├── Crypto/                 # AES-128-CTR/CCM, HMAC-SHA256, CRC16/32, MD5, MiFitnessRegisterListParser
│   │   ├── Protocol/               # L1 SAR framing, L2 packets, Protobuf wire, MASS framing
│   │   ├── Resources/              # Localizable.xcstrings (EN/IT)
│   │   ├── Session/                # BLETransport, XiaomiSession (+ Transport, + Watchface)
│   │   ├── Storage/                # DesignIndexStore (backup-protected designs.json)
│   │   └── Watchface/              # 5A A5 34 12 header parser & validator
│   └── Tests/BandKitTests/         # Unit tests for crypto, bplist, framing, session, MASS & compiler
├── App/                            # iOS 16+ SwiftUI app
│   ├── Assets.xcassets/            # 1024×1024 RGB AppIcon & adaptive AccentColor
│   ├── Bluetooth/                  # CoreBluetoothManager (FE95 / 0050 / 005E / 005F)
│   ├── Compiler/                   # CoreGraphics renderer, vector icons & part painters
│   ├── Security/                   # KeychainStore & MiFitnessManifestReader (SQLite3)
│   ├── Storage/                    # DesignLibraryStore (metadata-stripped local templates)
│   ├── ViewModels/                 # BandViewModel (shared state & sanitized diagnostics)
│   ├── Views/                      # Home, Studio Editor, Band Dashboard, Settings, Onboarding
│   ├── Info.plist
│   ├── InfoPlist.xcstrings
│   ├── Localizable.xcstrings       # EN/IT String Catalog
│   └── PrivacyInfo.xcprivacy       # Apple Privacy Manifest (zero tracking / zero data collected)
├── site/                           # Static landing page (dialcraft.casaref.stream)
└── .github/workflows/              # CI build/tests & automated tagged releases
```

**BLE Transport & Upload Pipeline:**
`CoreBluetooth (FE95: 005E RX / 005F TX / 0050 probe)` → `SAR Layer 1 (ACK/NAK/windowing)` → `Layer 2 (AES-128-CTR encrypted PB)` → `PREPARE_INSTALL_WATCH_FACE (4,4)` → `MASS PREPARE (22,0, data_type = 16)` → `Chunked MASS upload with resume` → `REPORT_INSTALL_RESULT (4,5)` → `Auto-activate`.

---

## Privacy & Security

| Guarantee | Implementation |
| :--- | :--- |
| **Auth Key protection** | iOS Keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` (no custom `kSecAttrAccessGroup`, never backed up) |
| **No local sensitive storage** | Zero `UserDefaults` usage; serial numbers omitted from diagnostic reports; Auth Key draft cleared on leave |
| **No firmware / OTA access** | `MassDataType` intentionally exposes **only** `watchface = 16` |
| **Zero network / tracking** | No third-party SDKs, no analytics, no ads, verified in [`App/PrivacyInfo.xcprivacy`](App/PrivacyInfo.xcprivacy) |
| **Clean saved photos** | Resized to `212×520` JPEG with EXIF/GPS metadata stripped, excluded from iCloud backup |

See [`SECURITY.md`](SECURITY.md) for vulnerability reporting guidelines.

---

## Building & Running Tests

Run the full `BandKit` unit test suite on macOS (or Linux with Swift 5.9+):

```bash
swift test --package-path BandKit
```

Test coverage includes AES/HMAC/CRC/MD5 known vectors, L1/L2 framing, Protobuf encoding/decoding, full mock-Band authentication and MASS upload (with windowing & failure handling), RLE4 roundtrips, multi-screen AOD containers, analog `.hand` (`0x30`) and `.animation` records, all 34 verified data source codes, and preset JSON compatibility.

---

## Contributing

Contributions are welcome! Please read [`CONTRIBUTING.md`](CONTRIBUTING.md) and our [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) before submitting a pull request. See [`CHANGELOG.md`](CHANGELOG.md) for release history.

---

## Acknowledgments

Dialcraft is an independent clean-room implementation. No code or graphical assets were decompiled or copied from proprietary applications. Protocol and container documentation were studied from the following open-source projects:

- [**Gadgetbridge**](https://codeberg.org/Freeyourgadget/Gadgetbridge) — AGPL-3.0-or-later
- [**Aem2512/Facet**](https://github.com/Aem2512/Facet) — GPL-3.0 / `link` AGPL-3.0-or-later
- [**AstroBox-NG**](https://github.com/AstralSightStudios/AstroBox-NG) — AGPL-3.0 (with attribution)
- [**vela-band-facekit**](https://github.com/aadct/vela-band-facekit) — MIT
- [**xiaomi-band-ios-export**](https://github.com/artyomxx/xiaomi-band-ios-export) — MIT (`VirtualDevice_registerList/manifest.sqlite` schema reference)

---

## License & Disclaimer

Licensed under the **GNU Affero General Public License v3.0 (AGPL-3.0)** — see [`LICENSE`](LICENSE) for the full text.

> **App Store & Licensing Note:** AGPL-3.0 (inherited from upstream open-source references such as Gadgetbridge and AstroBox-NG) is generally **incompatible with Apple App Store distribution terms** due to DRM/re-distribution restrictions. For this reason, Dialcraft is intentionally **not distributed on the App Store** and is instead released as open-source code and unsigned `.ipa` builds on GitHub for personal sideloading. If you plan to distribute a derivative work on the App Store, verify licensing compatibility with every upstream dependency and obtain appropriate permissions first.

*Dialcraft is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Xiaomi Inc. All product names, logos, and brands are property of their respective owners and are used strictly for compatibility identification.*

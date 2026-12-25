## Summary
<!-- Briefly describe what this PR changes and why. -->

## Checklist
- [ ] Code follows clean-room rules (no decompiled code or proprietary assets; protocol changes cite open-source references).
- [ ] Zero firmware/OTA commands added (`MassDataType` remains `watchface = 16` only).
- [ ] Zero secrets, `UserDefaults`, custom `kSecAttrAccessGroup`, analytics, or external dependencies added.
- [ ] Compatible with **iOS 16.0+** and **Swift 5.9** (no iOS 17+ APIs).
- [ ] Unit tests added/updated in `BandKit/Tests/BandKitTests/` where applicable.
- [ ] `swift test --package-path BandKit` passes.

# Contributing to Card Import

Thank you for your interest in contributing to **Card Import**! We welcome bug reports, camera-brand folder layouts, feature ideas, and pull requests.

## Architecture Overview

Card Import is a zero-dependency Swift 6 package targeting macOS 14+ with a strict separation between core logic and the macOS UI shell:

- **`Sources/CardImportCore/`** — Pure, testable domain logic (`CardScanner`, `Selector`, `DuplicateFinder`, `ImportPlanner`, `ImportEngine`, `TimestampWriter`, `EventFolders`, `CardLedger`, `GooglePhotosPickerClient`, `ImportSessionModel`). All business logic belongs here with full unit test coverage.
- **`Sources/CardImport/`** — Thin native macOS SwiftUI + AppKit menu-bar shell (`AppController`, `StatusItemController`, `PanelView`, `ReviewView`, `TimeSheetView`, `SettingsView`, `GoogleAuth`).
- **`Tests/CardImportCoreTests/`** — 105+ Swift Testing unit and regression tests covering selection, scanning, SHA-256 verification, in-place EXIF patching, existing folder merges, and QA regressions.

## Development Setup

### Requirements
- macOS 14.0 (Sonoma) or later
- Xcode 16+ / Swift 6 toolchain

### Build & Test

```bash
# Run the full unit test suite (runs in <1 second)
swift test

# Build the release macOS .app bundle (.build/CardImport.app)
./scripts/make-app.sh

# Launch the built app
open .build/CardImport.app
```

## Adding Support for a New Camera Brand or File Format

1. Add the brand case to `CameraBrand` in `Sources/CardImportCore/Models.swift` (or add file extensions to `MediaClassifier` in `Sources/CardImportCore/Scanner.swift`).
2. Add folder layout detection in `CardScanner.detectBrand(volumeRoot:)` and any non-`DCIM` scan roots in `CardScanner.scan(volumeRoot:)`.
3. Add display name and folder hint in `Fmt.brand(_:)` and `Fmt.brandHint(_:)` in `Sources/CardImport/Support.swift`.
4. Add unit test cases to `Tests/CardImportCoreTests/ScannerTests.swift`.

## Pull Request Checklist

- [ ] Core logic lives in `CardImportCore` and stays zero-dependency (Apple system frameworks only).
- [ ] New or changed behavior includes tests in `Tests/CardImportCoreTests`.
- [ ] `swift test` passes with zero warnings or failures.
- [ ] `./scripts/make-app.sh` succeeds cleanly.
- [ ] Never commit personal OAuth Client IDs or secrets into `App/Info.plist`.

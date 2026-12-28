<div align="center">

# Card Import

**Insert an SD card → get a SHA-256 verified, organized `YYYY-MM-DD <Event>/Photos & Videos` folder in under 30 seconds — right from the macOS menu bar.**

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B%20Sonoma-111317?style=flat-square&logo=apple&logoColor=white)](#installation)
[![Swift 6](https://img.shields.io/badge/Swift-6%20%C2%B7%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white)](#architecture)
[![SHA-256 Verified](https://img.shields.io/badge/Integrity-SHA--256%20Verified-30D158?style=flat-square)](#safety--data-integrity)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-0A84FF?style=flat-square)](#architecture)
[![License: MIT](https://img.shields.io/badge/License-MIT-6E7681?style=flat-square)](LICENSE)

[Features](#key-features) · [How It Works](#how-it-works) · [Comparison](#how-it-compares) · [Supported Cameras](#supported-cameras--formats) · [Installation](#installation)

</div>

<p align="center">
  <img src="assets/hero-banner.jpg" alt="Card Import Split Studio macOS menu-bar popover showing SONY SD card review, Hokkaido Trip event inspector, +17:00 EXIF timezone offset badge, and Import 342 Files action" width="100%" />
</p>

<p align="center">
  <em>Native macOS menu-bar Split Studio popover: auto-detects your card, isolates your latest trip, flags camera clock drift, and verifies every copied byte.</em>
</p>

---

## Why Card Import?

If you shoot with a mirrorless camera, drone, or action cam and edit in **Lightroom Classic**, **Capture One**, **DaVinci Resolve**, or **Final Cut Pro**, importing SD cards on macOS usually forces an annoying compromise:

- **Apple Image Capture & Finder** are free, but give you unverified dumps with no checksums, no Sony `M4ROOT` / sidecar awareness, no trip grouping, and no clock-drift fixes.
- **OffShoot, Photo Mechanic, and ShotPut Pro** are great pro tools, but cost **\$149–\$299** and feel heavy for everyday solo and travel workflows.
- **Apple Photos & Lightroom Import** either lock your media into a proprietary catalog or make you launch a heavyweight app just to get files off a card.

**Card Import** sits quietly in your menu bar with zero Dock clutter. Plug in a card, glance at your thumbnails, type an event name, and hit **Return**.

---

## Key Features

<p align="center">
  <img src="assets/feature-showcase.jpg" alt="Three core capabilities of Card Import: Smart Clustering merging SONY and DJI cards, EXIF Clock Sync with +17:00 offset, and SHA-256 Verified transfer with auto-eject" width="100%" />
</p>

### 1. Smart Selection & Multi-Card Event Merge
- **Zero-Friction Auto-Detection**: Watches removable volumes and identifies **Sony, DJI, GoPro, Insta360, Canon, Nikon, Fujifilm**, or generic `DCIM` cards automatically. Tracks each physical SD card by its **Volume UUID**.
- **4 Selection Modes**:
  - **Since last import** — selects only shots newer than the last verified import from that specific card.
  - **Smart cluster** — walks backward from your newest shot and stops at the first configurable gap (6–168 hours, default 48 h) to isolate a single trip or shoot automatically.
  - **Dates** — pick an inclusive custom capture date range.
  - **All** — select everything on the card.
- **Automatic Duplicate Skipping**: Scans your destination's `Photos/` and `Videos/` folders (matching filename + byte size) and marks already-imported files as deselected by default.
- **Multi-Card Merge (`Add to Existing`)**: Shooting with a Sony camera *and* a DJI drone on the same trip? Card Import surfaces a one-click **`Add to <recent event>`** suggestion chip for folders updated in the last 24 hours so multiple cards merge cleanly into one event folder.

> [!TIP]
> **Multi-camera workflow:** Import your Sony card as `Hokkaido Trip` first. When you plug in your DJI drone card next, click the one-tap **`Add to 2026-11-14 Hokkaido Trip`** chip — Card Import merges new photos, videos, and `.SRT` sidecars into the same folder without overwriting any file.

### 2. Lossless EXIF Clock Repair & Phone Time Anchor
Forgot to switch your camera from PST to JST while traveling — or noticed a 3-minute clock drift against your phone?
- **Timezone Mismatch Detection**: Compares your camera's EXIF UTC offset against your target time zone and offers a one-click offset suggestion (never applied silently).
- **Visual Reference Stepping**: Scrub through selected photos, compare camera time vs. corrected time side-by-side, and nudge in `±1h` / `±1m` steps.
- **Optional Phone Anchor (Google Photos Picker)**: Pick one smartphone photo of the same moment via the read-only Google Photos Picker. Card Import reads only its capture timestamp (`createTime`) — **never downloads or imports your phone photo** — and computes the exact minute-level camera offset.
- **Originals Never Touched**: Time shifts are written **only to copied files** via a custom zero-dependency binary in-place EXIF/TIFF patcher (for JPEG, `ARW`, `DNG`, `CR2`, `NEF`, `ORF`, `RW2`) or non-destructive `.xmp` sidecars (for `HEIC`, `CR3`, `RAF`, etc.).

### 3. Safety & Data Integrity
> [!IMPORTANT]
> **Strict Data Safety Guarantee:** Card Import never overwrites existing files (collisions receive a ` (1)` suffix), never modifies files on your SD card, and never deletes from your card unless you explicitly opt in for that single import — and even then, **only after every copied file passes size + SHA-256 verification**.

- **Pre-Flight Space Check**: Blocks import *before* touching disk if destination free space is below required bytes + a **2% safety margin**, showing exactly how much more space is needed.
- **Per-File SHA-256 Verification**: Every copied file and sidecar is verified via 4 MB chunked `CryptoKit` SHA-256 checksums. Partial or corrupt copies are automatically cleaned up and flagged.
- **Safe Cancellation & Auto-Eject**: Cancelling mid-transfer keeps already-verified copies and deletes nothing from the card. Live progress renders right on your menu-bar icon with an optional auto-eject and macOS **"Show in Finder"** notification upon completion.

---

## How It Works

```mermaid
flowchart LR
    A["1. Insert SD Card<br/>Auto-detect brand & UUID"] --> B["2. Smart Selection<br/>Since last / Smart cluster / Dedup"]
    B --> C["3. Optional EXIF Fix<br/>Timezone guess or Phone anchor"]
    C --> D["4. Copy & Verify<br/>Space check + SHA-256"]
    D --> E["5. Clean Folder & Eject<br/>YYYY-MM-DD Event/"]
```

Every import produces a predictable, editor-friendly folder tree (no proprietary databases):

```text
/Volumes/Photos SSD/
└─ 2026-11-14 Hokkaido Trip/
   ├─ Photos/
   │  ├─ DSC04821.ARW
   │  ├─ DSC04821.JPG
   │  └─ ...
   └─ Videos/
      ├─ C0042.MP4
      ├─ C0042M01.XML      # Sony sidecar paired automatically
      ├─ DJI_0108.MP4
      └─ DJI_0108.SRT      # DJI telemetry sidecar paired automatically
```

---

## How It Compares

| Capability | **Card Import** | Apple Image Capture | OffShoot / ShotPut Pro | Photo Mechanic | Lightroom Classic |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Price** | **Free & MIT** | Free | \$149–\$249 | \$299 (or \$149/yr) | Subscription |
| **Menu-Bar Auto-Detect (Zero Dock Icon)** | ✅ | — | ⚠️ Full window | ⚠️ Full window | — |
| **Smart Trip Clustering (Time-Gap Slider)** | ✅ | — | — | — | — |
| **Per-Card UUID Watermark ("Since Last")** | ✅ | — | — | — | ⚠️ Catalog-bound |
| **Multi-Card Merge into Event Folder** | ✅ 1-click chip | — | ⚠️ Manual path | ⚠️ Manual path | ⚠️ Manual folder |
| **Lossless EXIF Timezone & Phone Anchor** | ✅ Built-in | — | — | ⚠️ Manual only | ⚠️ Post-import |
| **Per-File SHA-256 Checksum Verification** | ✅ | — | ✅ | — | — |
| **Sony `M4ROOT` & Sidecar Pairing** | ✅ | — | ✅ | ⚠️ Partial | ⚠️ Limited video |
| **No Proprietary Catalog Lock-In** | ✅ Plain folders | ✅ Flat dump | ✅ Plain folders | ✅ Plain folders | — Catalog DB |

---

## Supported Cameras & Formats

| Camera Brand | Detected Card Structure | Enabled by Default |
| :--- | :--- | :---: |
| **Sony** | `PRIVATE/M4ROOT/CLIP` · `DCIM/*MSDCF` | ✅ On |
| **DJI** | `DCIM/DJI_*` · `DCIM/*MEDIA` | ✅ On |
| **GoPro** | `DCIM/*GOPRO` | Toggle in Settings |
| **Insta360** | `DCIM/Camera0*` | Toggle in Settings |
| **Canon** | `DCIM/*CANON` | Toggle in Settings |
| **Nikon** | `DCIM/*NIKON` | Toggle in Settings |
| **Fujifilm** | `DCIM/*_FUJI` | Toggle in Settings |
| **Other (Generic)** | Any `DCIM/*` removable volume | Toggle in Settings |

- **Photos**: `JPG`, `JPEG`, `ARW`, `DNG`, `HEIC`, `HEIF`, `HIF`, `CR2`, `CR3`, `NEF`, `NRW`, `RAF`, `ORF`, `RW2`, `INSP`, `GPR`
- **Videos**: `MP4`, `MOV`, `MTS`, `M2TS`, `INSV`, `AVI`
- **Sidecars**: `XML` (including Sony `*M01.XML`), `SRT`, `THM` — plus opt-in `.LRF` / `.LRV` proxy files (DJI `.LRF` proxies also power instant video grid thumbnails even when excluded from copy)

---

## Installation

### Requirements
- **macOS 14.0 (Sonoma)** or later (Apple Silicon & Intel)
- **Xcode 16+ / Swift 6** (for building from source)

### Build & Install `.app` Bundle

```bash
git clone https://github.com/<your-username>/media-importer.git
cd media-importer

# Build the release macOS app bundle (.build/CardImport.app)
./scripts/make-app.sh

# Install into /Applications and launch
cp -R .build/CardImport.app /Applications/
open /Applications/CardImport.app
```

> **First launch tip:** Grant macOS **Removable Volumes** permission when prompted (or in *System Settings → Privacy & Security → Files & Folders*). If you shoot Canon, Nikon, Fujifilm, GoPro, or Insta360, click the menu-bar SD card icon → **Settings** (⚙️) to enable your camera brand.

### Optional: Enable "Match with Google Photos" Time Anchor

Card Import works **100% offline** out of the box (including manual time shifting and automatic EXIF timezone-mismatch suggestions). To enable one-click phone-photo anchoring via the read-only Google Photos Picker API:

1. Create a Google Cloud project and enable the **Google Photos Picker API**.
2. Create an **OAuth 2.0 Client ID** (Desktop/iOS app) with custom redirect URI `dev.cardimport.CardImport:/oauth2redirect`.
3. Add your Client ID to `GooglePhotosClientID` in `App/Info.plist` before running `./scripts/make-app.sh`.
4. Refresh tokens are stored securely in the macOS **Keychain** (`dev.cardimport.google`) and can be disconnected anytime in Settings.

---

## Architecture

<details>
<summary><strong>Zero-dependency Swift 6 Package Architecture (105 unit tests passing in &lt;0.5s)</strong></summary>

Card Import uses **zero third-party packages** — only Swift and Apple system frameworks (`SwiftUI`, `AppKit`, `ImageIO`, `AVFoundation`, `CryptoKit`, `AuthenticationServices`, `ServiceManagement`, `UserNotifications`).

```text
├── Sources/
│   ├── CardImportCore/          # Pure, testable business logic
│   │   ├── Scanner.swift        # Multi-brand card detection, concurrent EXIF scan, sidecar pairing
│   │   ├── Selection.swift      # Since-last, Smart cluster, Date range, duplicate finder
│   │   ├── Planning.swift       # Event folder naming, space check (+2% margin), tree preview
│   │   ├── EventFolders.swift   # Existing dated event discovery & 24h merge suggestion
│   │   ├── ImportEngine.swift   # Streaming copy, SHA-256 verify, safe cancel & opt-in delete
│   │   ├── Timestamps.swift     # In-place binary JPEG/TIFF EXIF patcher & XMP sidecar writer
│   │   ├── GooglePhotos.swift   # OAuth 2.0 PKCE + read-only Photos Picker client
│   │   ├── Persistence.swift    # Preferences & per-card Volume UUID ledger
│   │   ├── AppFlow.swift        # Volume mount gating & post-import action planning
│   │   └── ImportSessionModel.swift
│   └── CardImport/              # Native macOS menu-bar SwiftUI + AppKit shell
│       ├── PanelView.swift      # Compact Readiness Hub (idle), Copying & Done views
│       ├── ReviewView.swift     # Split Studio (680×580) media canvas & action inspector
│       ├── TimeSheetView.swift  # Reference photo time-shift & phone-anchor modal
│       ├── SettingsView.swift   # Camera brands, cluster gap, destination & behavior
│       ├── StatusItemController.swift # Menu-bar icon, badge dot & live progress ring
│       └── AppController.swift  # Lifecycle, NSWorkspace mount watchers & popover sizing
├── Tests/CardImportCoreTests/   # 105 Swift Testing unit & regression tests (11 suites)
└── scripts/make-app.sh          # Release build + ad-hoc signed CardImport.app bundler
```

Run the full test suite locally:

```bash
swift test
```

</details>

---

## Contributing & License

Contributions, camera folder-layout additions, and bug reports are very welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) to get started.

Released under the [MIT License](LICENSE).

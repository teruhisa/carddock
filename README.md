<div align="center">

# CardDock

**Plug in your camera card. Start a verified, editor-ready offload in seconds — right from your Mac menu bar.**

**[⬇ Download CardDock for macOS (.dmg)](https://github.com/teruhisa/carddock/releases/latest)** · macOS 14+ (Apple Silicon & Intel) · Free & Open Source

[![Download](https://img.shields.io/github/v/release/teruhisa/carddock?style=flat-square&label=Release&color=0A84FF)](https://github.com/teruhisa/carddock/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B%20Sonoma-30363D?style=flat-square&logo=apple&logoColor=white)](#installation)
[![CI](https://img.shields.io/github/actions/workflow/status/teruhisa/carddock/ci.yml?style=flat-square&label=CI)](https://github.com/teruhisa/carddock/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-6E7681?style=flat-square)](LICENSE)

</div>

<p align="center">
  <img src="assets/hero-banner.jpg" alt="CardDock macOS menu-bar popover showing a SONY camera card review grid, Hokkaido Trip event sidebar, +17:00 timezone offset badge, and Import 342 Files button" width="100%" />
</p>

<p align="center">
  <em>Skip digging through buried <code>DCIM</code> and <code>M4ROOT</code> folders. CardDock opens in your menu bar when you insert a card and copies verified photos, videos, and metadata straight into standard folders for Lightroom Classic, Capture One, DaVinci Resolve, or Final Cut Pro — with zero catalog lock-in.</em>
</p>

---

## Key Features

### Smart Shoot Selection & Multi-Card Merging

- **Choose Your Kit Once**: Pick the cameras and drones you shoot with on first launch so unrelated drives stay out of the way. CardDock opens automatically from the menu bar whenever you insert a matching card.
- **Auto-Select Your Latest Shoot**: Choose **Since last** (only files newer than your previous import from that card — tracked locally on your Mac without writing hidden files to your card), **Smart cluster** (automatically isolates your most recent trip or shoot with an adjustable 6–168 hour break slider, defaulting to 48 hours), **Dates**, or **All**.
- **Skip Duplicates Automatically**: Scans your destination folder and deselects photos and clips you have already copied.
- **Merge Multiple Cards Into One Event**: Shooting with a mirrorless camera and a drone or B-cam? Import your first card, insert the second card, and click **`Add to <recent event>`** (shown for events updated in the last 24 hours, or pick any older folder under **Existing**) to combine everything into one event folder.

### Fix Camera Clocks & Travel Time Zones

- **Automatic Time-Zone Alert**: When a camera records time-zone metadata that differs from your target time zone (defaulting to your Mac's current zone), CardDock flags the mismatch with a one-click hour fix.
- **Drop Any Phone Photo to Sync**: Click **Adjust…** under **Camera Clock** in the import sidebar, pick a reference shot, and drag in a phone photo of the same moment (from AirDrop, Finder, or Apple Photos). CardDock calculates the exact offset to the minute — completely offline, with no accounts needed.
- **Photos & Videos Supported**: Updates photo capture dates (EXIF metadata) in place for JPEG and TIFF-based RAWs, or writes standard `.xmp` companion files for formats like HEIC, HEIF, HIF, CR3, and RAF. Toggle **"Also adjust capture dates on selected videos"** to update container dates + file dates on MP4/MOV/INSV clips (and file dates on MTS/M2TS/AVI). **Original files on your camera card are never modified.**

### Editor-Ready Folders

Pick your preferred folder layout in **Settings** (`YYYY-MM-DD Event / Photos, Videos` by default, `YYYY / YYYY-MM-DD Event`, or split `Photos/RAW` + `Photos/JPG`):

```text
Photos SSD/
└─ 2026-11-14 Hokkaido Trip/
   ├─ Photos/              # Or Photos/RAW + Photos/JPG in Settings
   │  ├─ DSC04821.ARW
   │  ├─ DSC04821.JPG
   │  └─ ...
   └─ Videos/
      ├─ C0042.MP4
      ├─ C0042M01.XML      # Sony camera metadata paired automatically
      ├─ DJI_0108.MP4
      └─ DJI_0108.SRT      # DJI flight subtitle paired automatically
```

Companion metadata files (sidecars like Sony `XML`, DJI `SRT`, and `THM` thumbnails) copy automatically with their matching video clips. Low-resolution proxy files (`LRF`, `LRV`) are skipped by default (toggleable in Settings), while DJI `LRF` files still power instant video thumbnails in the preview grid.

### Verified Offloads & Dual-Drive Backup

- **Pre-Flight Space & Checksum Verification**: Checks free space (+2% safety margin) on every target drive before copying starts, and verifies every copied file with a SHA-256 checksum so corrupt transfers are caught and cleaned up automatically.
- **Dual-Drive Backup**: Optionally pick a second external drive or network drive (NAS) in the import sidebar or Settings to copy and verify to two destinations in a single pass.
- **Live Menu-Bar Progress & Safe Cancel**: Watch transfer progress right on your menu-bar icon, cancel safely without losing already-copied files, and receive a **"Show in Finder"** notification once your card auto-ejects.

> [!IMPORTANT]
> CardDock never overwrites existing files (conflicts are saved with a ` (1)` suffix) and **never deletes files from your camera card** unless you explicitly check **"Delete from card after import"** for that single import — and only after every copy passes checksum verification.

## Installation

**Requirements:** macOS 14.0 (Sonoma) or later — works on both Apple Silicon (M-series) and Intel Macs.

1. Open **[GitHub Releases](https://github.com/teruhisa/carddock/releases/latest)**, scroll to **Assets**, and download `CardDock-<version>-macos.dmg`.
2. Open the `.dmg` and drag **CardDock** into your **Applications** folder.
3. Launch **CardDock** — it runs quietly in the **top-right menu bar** (no Dock icon), enables Launch at Login and automatic update checks by default, and walks you through selecting your cameras and destination folder. Click the menu-bar SD card icon → gear icon anytime to change **Settings** or check for updates.
4. When macOS asks to allow access to **Removable Volumes**, click **Allow** so CardDock can read your memory cards (changeable anytime in *System Settings → Privacy & Security → Files & Folders*).

> [!NOTE]
> **First time opening CardDock?** Because CardDock is a free indie app not distributed through the Mac App Store, macOS may warn that it cannot verify the developer. Click **Done** (or **OK**), open **System Settings → Privacy & Security**, scroll to **Security**, and click **Open Anyway** next to CardDock.

## Supported Cameras & Formats

Works with **SD, microSD, CFexpress, and XQD** cards in any Mac card reader:

- **Cameras & Drones**: **Sony**, **DJI**, **Canon**, **Nikon**, **Fujifilm**, **GoPro**, **Insta360**, and **Other (DCIM)** *(covers Panasonic Lumix, Leica, OM System/Olympus, Ricoh, and any standard `DCIM` camera card; enabling `Other (DCIM)` accepts all camera brands)*.
- **Photos**: `JPG`, `JPEG`, `HEIC`, `HEIF`, `HIF`, `INSP`, plus RAW (`ARW`, `CR2`, `CR3`, `NEF`, `NRW`, `RAF`, `DNG`, `ORF`, `RW2`, `GPR`).
- **Videos**: `MP4`, `MOV`, `MTS`, `M2TS`, `INSV`, `AVI`.
- **Companion Files & Proxies**: `XML` (including Sony `*M01.XML`), `SRT`, `THM`; optional `LRF` and `LRV` proxies.

<details>
<summary><strong>Detected Card Folder Layouts</strong></summary>

| Camera / Drone | Card Folder Detected |
| :--- | :--- |
| **Sony** | `PRIVATE/M4ROOT/CLIP` · `DCIM/*MSDCF` |
| **DJI** | `DCIM/DJI_*` · `DCIM/*MEDIA` |
| **Canon** | `DCIM/*CANON` |
| **Nikon** | `DCIM/*NIKON` |
| **Fujifilm** | `DCIM/*_FUJI` |
| **GoPro** | `DCIM/*GOPRO` |
| **Insta360** | `DCIM/Camera0*` |
| **Other (DCIM)** | Any standard `DCIM/*` removable card |

</details>

## Build From Source & Developer Notes

<details>
<summary><strong>Build locally, run tests, or configure optional Google Photos Picker</strong></summary>

CardDock is a zero-dependency Swift package (Swift 6 toolchain, Swift 5 language mode) split into `CardImportCore` (domain logic + 120 unit tests) and `CardImport` (macOS SwiftUI + AppKit shell producing `CardDock.app`).

```bash
git clone https://github.com/teruhisa/carddock.git
cd carddock

# Run the unit test suite
swift test

# Build CardDock.app (set UNIVERSAL=1 for arm64 + x86_64; or run ./scripts/make-dmg.sh)
./scripts/make-app.sh

# Replace any prior copy in /Applications and launch
rm -rf /Applications/CardDock.app && cp -R .build/CardDock.app /Applications/
open /Applications/CardDock.app
```

- **CI & Releases**: `.github/workflows/ci.yml` runs tests and builds a universal `.dmg` artifact on pushes and PRs to `main`. `.github/workflows/release.yml` builds a universal `.dmg`, optionally signs and notarizes when Apple Developer secrets are configured, attaches a `carddock.rb` Homebrew Cask asset, and publishes a GitHub Release on `v*` tags or manual `workflow_dispatch`.
- **Optional Google Photos Picker (Source Builds Only)**: Drag-and-drop phone photo sync works offline in pre-built `.dmg` releases with zero setup. To also enable Google Photos Picker in a custom build:
  1. Enable the **Google Photos Picker API** in Google Cloud Console and create an **iOS** OAuth 2.0 Client ID (secretless PKCE).
  2. Set `GooglePhotosClientID` in `App/Info.plist`, and update both `GooglePhotosRedirectURI` and `CFBundleURLSchemes` to your reversed client ID (`com.googleusercontent.apps.<CLIENT_ID_PREFIX>:/oauth2redirect`).
  3. Rebuild with `./scripts/make-app.sh`.

See [CONTRIBUTING.md](CONTRIBUTING.md) for architecture details and contribution guidelines.

</details>

## Contributing & License

Bug reports, camera card layouts, and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

Released under the [MIT License](LICENSE).

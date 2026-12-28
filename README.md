<div align="center">

# CardDock

**Plug in your SD card. Get a verified, editor-ready event folder in under 30 seconds — right from your Mac menu bar.**

[![CI](https://github.com/teruhisa/carddock/actions/workflows/ci.yml/badge.svg)](https://github.com/teruhisa/carddock/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/teruhisa/carddock?style=flat-square&label=Download&color=0A84FF)](https://github.com/teruhisa/carddock/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B%20Sonoma-111317?style=flat-square&logo=apple&logoColor=white)](#installation)
[![Verified Copies](https://img.shields.io/badge/Transfer-Verified%20Copies-30D158?style=flat-square)](#safe-verified-offloads--backup-drive)
[![Free & Open Source](https://img.shields.io/badge/Price-Free%20%26%20MIT-6E7681?style=flat-square)](LICENSE)

[Features](#key-features) · [How It Works](#how-it-works) · [Supported Cameras](#supported-cameras--formats) · [Installation](#installation)

</div>

<p align="center">
  <img src="assets/hero-banner.jpg" alt="CardDock macOS menu-bar popover showing a SONY SD card review grid, Hokkaido Trip event sidebar, +17:00 timezone sync badge, and Import 342 Files button" width="100%" />
</p>

<p align="center">
  <em>Lives quietly in your menu bar until you insert a card. Review your shots by day, name your event, fix clock drift if needed, and import straight into clean folders for Lightroom, Capture One, DaVinci Resolve, or Final Cut Pro.</em>
</p>

---

## Why CardDock?

Getting footage off SD cards shouldn't slow down your edit. Most shooters end up digging through buried camera folders (`DCIM`, `M4ROOT/CLIP`), manually splitting photos from video clips, sorting out old shots left on the card, and realizing halfway through culling that their camera clock was still in another time zone.

**CardDock** replaces that repetitive routine with a fast, visual menu-bar workflow — keeping your media in clean, standard folders on your Mac or external SSD with zero catalog lock-in.

---

## Key Features

<p align="center">
  <img src="assets/feature-showcase.jpg" alt="CardDock highlights: Smart Clustering merging SONY and DJI cards, EXIF Clock Sync with +17:00 offset, and verified copies with auto-eject" width="100%" />
</p>

### Built Around Your Kit (From First Launch)
- **Quick First-Time Setup**: Pick the cameras and drones you shoot with on first launch — no clutter from drives or brands you don't own.
- **Opens Automatically on Insert**: Plug in a matching SD card and CardDock pops open from the menu bar, ready to review in seconds.
- **Remembers Every Card**: Recognizes each SD card you've imported before so you never waste time scrolling past last month's shoot.

### Smart Shoot Selection & Multi-Card Merging
- **Finds Your Latest Shoot Automatically**: Choose **Since last import** for daily offloads, **Smart cluster** to automatically grab just your most recent trip or shoot (adjust the time gap with a simple slider), **Dates** for a custom range, or **All**.
- **Skips Already-Imported Files**: Automatically checks your destination folder and deselects photos and clips you've already copied.
- **Combine Multiple Cameras Into One Event**: Shooting with a mirrorless body *and* a drone or action cam? Import your first card, then plug in the second card and click the one-tap **`Add to <recent event>`** button to merge everything into the same folder without overwriting a single file.

> [!TIP]
> **Multi-camera shoots made effortless:** Import your Sony card into `2026-11-14 Hokkaido Trip` first. When you plug in your DJI drone card right after, click **`Add to 2026-11-14 Hokkaido Trip`** — your drone clips and `.SRT` telemetry files land neatly alongside your camera footage.

### Fix Camera Clocks & Travel Time Zones Before Editing
Forgot to change your camera's time zone on a trip — or noticed your camera drifted a few minutes behind your phone? Fix it during import so your timelines stay in exact chronological order inside Lightroom, Apple Photos, or DaVinci Resolve:
- **Automatic Time-Zone Heads-Up**: Alerts you when your camera's clock doesn't match the time zone you shot in, with a one-click fix.
- **Drag & Drop Any Phone Photo to Sync**: Phones always keep exact local time. Just drag any phone photo of the same moment (from AirDrop, Finder, or Apple Photos) onto the clock sheet — **no accounts or setup required** — and CardDock calculates the exact offset down to the minute. *(Optional Google Photos Picker is also supported.)*
- **Photos & Videos Supported**: Shifts photo EXIF dates cleanly in place (or via standard `.xmp` sidecars for HEIC/CR3/RAF) and can optionally update video clip capture dates too. **Your original files on the SD card are never touched.**

### Clean, Editor-Ready Folder Layouts
Pick the folder structure that fits your editing workflow in Settings:
- **Standard Event** *(default)*: `YYYY-MM-DD Event / Photos` & `Videos`
- **Organized by Year**: `YYYY / YYYY-MM-DD Event / Photos` & `Videos`
- **Split RAW & JPG**: `YYYY-MM-DD Event / Photos/RAW`, `Photos/JPG`, & `Videos`

Sidecar files (like Sony `.XML` and DJI `.SRT`) always travel automatically with their matching video clips, and you can choose whether to include or skip drone/action-cam proxy files (`.LRF`, `.LRV`).

### Safe, Verified Offloads & Backup Drive
> [!IMPORTANT]
> **Your footage always comes first:** CardDock checks available disk space *before* copying starts, verifies every copied file byte-for-byte (SHA-256) so nothing arrives corrupted, never overwrites existing files, and **never deletes anything from your card** unless you explicitly turn it on for that single import — and only after verification succeeds.

- **Simultaneous Second Backup Drive**: Optionally attach a second external drive or NAS folder to copy and verify your shoot to two drives in a single pass.
- **Safe Cancel & Auto-Eject**: Watch live transfer progress right on your menu-bar icon, cancel safely at any time without losing already-copied files, and get a macOS **"Show in Finder"** notification once your card is safely ejected.

---

## How It Works

```mermaid
flowchart LR
    A["1. Insert SD Card<br/>Opens in menu bar"] --> B["2. Review Shoot<br/>Auto-groups trip & skips dupes"]
    B --> C["3. Optional Clock Sync<br/>Drop a phone photo to match"]
    C --> D["4. Verified Copy<br/>Checks space + mirrors backup"]
    D --> E["5. Ready to Edit<br/>Clean folders + auto-eject"]
```

Example output folder ready to drag straight into **Lightroom Classic**, **Capture One**, or **DaVinci Resolve**:

```text
/Volumes/Photos SSD/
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

---

## Supported Cameras & Formats

When you first launch **CardDock**, onboarding lets you select the exact cameras and drones in your kit (and you can turn brands on or off anytime in **Settings**).

| Camera / Drone | Card Folder Detected |
| :--- | :--- |
| **Sony** | `PRIVATE/M4ROOT/CLIP` · `DCIM/*MSDCF` |
| **DJI** | `DCIM/DJI_*` · `DCIM/*MEDIA` |
| **Canon** | `DCIM/*CANON` |
| **Nikon** | `DCIM/*NIKON` |
| **Fujifilm** | `DCIM/*_FUJI` |
| **GoPro** | `DCIM/*GOPRO` |
| **Insta360** | `DCIM/Camera0*` |
| **Other Cameras** | Any standard `DCIM/*` SD card |

- **Photos**: `JPG`, `JPEG`, `HEIC`, `HEIF`, `HIF`, plus RAW (`ARW`, `CR2`, `CR3`, `NEF`, `NRW`, `RAF`, `DNG`, `ORF`, `RW2`, `INSP`, `GPR`)
- **Videos**: `MP4`, `MOV`, `MTS`, `M2TS`, `INSV`, `AVI`
- **Sidecars & Proxies**: `XML` (including Sony `*M01.XML`), `SRT`, `THM` copied automatically with their clips; `.LRF` / `.LRV` proxy files optional (DJI `.LRF` files still generate instant video thumbnails in the preview grid even when skipped)

---

## Installation

### Requirements
- **macOS 14.0 (Sonoma)** or later (Apple Silicon & Intel)

### Option 1: Download Pre-Built App (`.dmg`)
1. Download the latest `CardDock-<version>-macos.dmg` from **[GitHub Releases](https://github.com/teruhisa/carddock/releases/latest)** *(Universal binary for Apple Silicon & Intel)*.
2. Open the `.dmg` and drag **CardDock** into your **Applications** folder.
3. Launch **CardDock** — it will appear in your menu bar and guide you through choosing your cameras.

> **Note for unsigned builds:** If macOS Gatekeeper warns that the app is from an unidentified developer, right-click **CardDock.app** in Applications → **Open** (or allow it in *System Settings → Privacy & Security*). Development builds are also available as artifacts on [GitHub Actions](https://github.com/teruhisa/carddock/actions/workflows/ci.yml).

### Option 2: Install via Homebrew Cask
Once published to your tap:

```bash
brew install --cask teruhisa/tap/carddock
```

### Option 3: Build From Source (Developers)

```bash
git clone https://github.com/teruhisa/carddock.git
cd carddock

# Build CardDock.app (or run ./scripts/make-dmg.sh to package a .dmg)
./scripts/make-app.sh

cp -R .build/CardDock.app /Applications/
open /Applications/CardDock.app
```

> **First-launch permission:** When macOS asks to allow access to **Removable Volumes**, click **Allow** so CardDock can read your SD cards (configurable anytime in *System Settings → Privacy & Security → Files & Folders*).

<details>
<summary><strong>Optional: Connect Google Photos Picker (Alternative to Drag-and-Drop Phone Sync)</strong></summary>

Drag-and-drop phone photo clock sync works **100% offline with zero setup**. If you also want to browse your Google Photos library directly for a time anchor:

1. Create a Google Cloud project and enable the **Google Photos Picker API**.
2. Create an **OAuth 2.0 Client ID** (Desktop/iOS app) with custom redirect URI `dev.carddock.CardDock:/oauth2redirect`.
3. Paste your Client ID into `GooglePhotosClientID` in `App/Info.plist` before building.

</details>

<details>
<summary><strong>Developer Notes: Zero-Dependency Swift Architecture & CI</strong></summary>

- Pure Swift 6 / SwiftUI + AppKit with **zero external packages** (`CardImportCore` testable library + `CardImport` macOS shell producing `CardDock.app`).
- Run the full automated unit & regression suite locally: `swift test`
- Build a release `.app` bundle: `./scripts/make-app.sh`
- Package a drag-to-Applications `.dmg` + SHA-256 checksum: `./scripts/make-dmg.sh`
- GitHub Actions workflows in `.github/workflows/ci.yml` (tests + DMG build on every push/PR) and `.github/workflows/release.yml` (signed/notarized `.dmg` + Homebrew Cask release automation on `v*` tags).

</details>

---

## Contributing & License

Bug reports, camera card layouts, and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

Released under the [MIT License](LICENSE).

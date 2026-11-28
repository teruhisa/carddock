# Card Import — PRD

Working name: **Card Import**. A macOS menu bar app that notices when a camera card is mounted and gets the right media into a named, dated event folder in under 30 seconds of user effort.

## Problem

Importing from an SD card means clicking through camera-specific folders, picking a date range by hand, dragging files, creating and naming folders, and splitting photos from videos. Camera clocks are often wrong when traveling, so photo timestamps need fixing too. This friction delays editing in Lightroom and DaVinci Resolve. See `01-idea.md`.

## Goals

- G1. Under 30 seconds from card mount to copy started, for a typical import. Transfer time is excluded.
- G2. Select the right set of files automatically. The default modes are "since last import" for backups and "smart cluster" for trips and events.
- G3. Produce a consistent folder layout: `<destination>/<YYYY-MM-DD> <Event name>/Photos` and `/Videos`.
- G4. Never fail mid-copy for lack of space, and never delete card files without explicit opt-in.

## Non-goals

- Opening or importing into Lightroom, DaVinci Resolve or any other app.
- Importing or downloading phone photos from Google Photos. They are used only as a time anchor.
- Cloud upload or sync, NAS-specific features, or a second backup copy (could come later).
- Renaming, transcoding, tagging or rating individual files.
- Fixing timestamps on video files. Photos only in v1.
- Platforms other than macOS. A Dock or main-window app is not planned.

## Users and scenarios

**User:** a single shooter on Sony cameras and DJI drones or action cams, who sometimes uses GoPro, Insta360, Canon, Nikon or Fujifilm.

- **S1. Backup after a shoot day.** User inserts the Sony card. The menu bar icon highlights and a panel shows "142 new since last import (Nov 20)". User keeps the default destination, types "Kyoto Day 3" and clicks Import. Elapsed time is about 10 seconds.
- **S2. Trip import.** User returns from a 6-day trip and inserts the DJI card. Smart cluster finds the burst of media from Nov 14 to Nov 20 and ignores older clips from October. User reviews the thumbnails, deselects two test clips, enters "Hokkaido Trip" and clicks Import.
- **S3. Clock out of sync.** The camera was on home time (PST) and drifted a couple of minutes, while the user shot in Japan (JST). The app suggests +17:00 from the time-zone mismatch. To get it exact, the user opens Adjust photo time, picks a reference shot of a temple gate, clicks "Match with Google Photos" and picks the phone snap of the same gate. The offset becomes +17:02. The copied photos get the corrected times. The originals on the card are untouched.
- **S4. Not enough space.** The selection is 212 GB but the destination has 180 GB free. Before any copying, the app shows "Need 32 GB more on Photos SSD" and lets the user change the destination or reduce the selection.
- **S5. Free up the card.** User turns on "Delete from card after import" for this import only and confirms a second prompt. The app copies, verifies, deletes, then ejects.

## Requirements

**Detection and menu bar**

1. The app runs as a menu bar app only, with no Dock icon, and can launch at login.
2. The app detects newly mounted removable volumes that contain a `DCIM` or a known camera folder, and ignores other drives.
3. On detection, the menu bar icon shows a badge and the import panel opens automatically. A setting can turn the auto-open off.
4. The app identifies the camera brand from the folder layout (Sony, DJI, GoPro, Insta360, Canon, Nikon, Fujifilm, or generic DCIM) and shows it in the panel.
5. Sony and DJI are enabled by default. The user can turn brands on or off in Settings, and the choice persists.
6. The app remembers each card by its volume UUID, including its last import time and the last selection mode used.

**Selection**

7. Selection modes are: Since last import, Smart cluster, Custom date range, and All.
8. Since last import selects files newer than the latest file imported from that card. For a new card, it falls back to Smart cluster.
9. Smart cluster starts at the newest file and walks back in time. It stops at the first gap between consecutive files that is larger than the gap threshold. The default threshold is 48 hours and the user can change it.
10. The panel shows a header for the selected cluster, such as "Nov 14 – Nov 20 · 6 days · 318 photos · 24 videos · 96.4 GB".
11. The review grid shows thumbnails grouped by day, with photo and video badges. Clicking a file selects or deselects it, and each day has a "select day" toggle.
12. The panel has a filter that switches between photos only, videos only, and both.
13. Files already present at the destination, matched by name and size, are marked "already imported" and deselected by default.

**Destination and event folder**

14. The default destination is remembered between launches, and the user can change it from the panel or Settings.
15. The user must enter an event name before importing. The field gets focus automatically and is prefilled with the last name used for that card if it is within 24 hours.
16. The app creates `<destination>/<YYYY-MM-DD> <Event name>/Photos` and `/Videos`. The date is the earliest selected capture date, after any time correction.
17. If the event folder already exists, the app merges into it and never overwrites a file with the same name. Conflicting files get a ` (1)` suffix.
18. RAW and JPEG files, such as `.ARW`, `.DNG`, `.JPG` and `.HEIF`, go to Photos. Videos, such as `.MP4`, `.MOV` and `.MTS`, go to Videos. Sidecar files, such as Sony `.XML`, DJI `.SRT` and `.LRF`, go with their video.

**Timestamp correction (photos)**

19. An optional step, "Adjust photo time", opens a sheet that applies a +/− offset to the selected photos. The offset can be nudged in hours and in minutes.
20. The app suggests an offset when the camera's EXIF time-zone offset differs from the Mac's current time zone. The suggestion is shown, never applied automatically.
21. The sheet shows a large thumbnail of a reference photo, with its camera time and its corrected time. The user can step through the selected photos to pick a recognizable reference shot.
22. Optional phone anchor: "Match with Google Photos" opens the Google Photos Picker, filtered to the days around the reference photo, and the user picks a phone photo of the same moment.
23. When an anchor is picked, the app sets the offset to the phone photo's time minus the camera photo's time, rounded to the minute, and shows both thumbnails side by side. The user can still nudge the result.
24. Google Photos access is read-only and limited to the photos the user picks in the Picker. Connecting is opt-in, the account is remembered, and it can be disconnected in Settings. Phone photos are never downloaded or imported, only their capture time is read.
25. The offset is written to the EXIF dates of the copied files only. Files on the card are never changed.

**Safety and copy**

26. Before copying, the app checks free space at the destination against the selection size plus a 2% margin. If space is short, it blocks the import and shows how much more space is needed.
27. Every copied file is checked by size and checksum before it counts as imported.
28. "Delete from card after import" is off by default, applies only to the current import, needs a second confirmation, and deletes only files whose copy was verified.
29. "Eject card when done" is a checkbox whose last state is remembered. It defaults to on.
30. The import shows progress (files, GB, estimated time left) in the panel and on the menu bar icon, and the user can cancel it. Cancelling leaves the copied files and deletes nothing.
31. When the import finishes, the app sends a notification with a "Show in Finder" action. The app takes no other action.
32. The app performs no file operations beyond creating folders, copying files, writing corrected EXIF dates to copies, and an opt-in delete.

**Performance**

33. The panel is usable, with the selection count shown, within 3 seconds of mount for a card holding up to 2,000 files. Thumbnails can load progressively afterwards.

## Open questions

- Q1. Should video timestamps be corrected too, through file creation dates or metadata, or are photos enough for v1? This draft assumes photos only.
- Q2. Is 48 hours the right default gap for Smart cluster? Should there be quick presets like "Day", "Weekend" and "Trip"?
- Q3. Should the folder date be the earliest capture date (as drafted) or the import date?
- Q4. Should RAW and JPEG pairs share one Photos folder (as drafted) or go in separate `RAW/` and `JPG/` subfolders?
- Q5. Should Sony proxy and low-resolution files, and DJI `.LRF` files, be copied or skipped by default?
- Q6. Is the minimum macOS version 14 (Sonoma) or later? This affects the SwiftUI `MenuBarExtra` APIs available.
- Q7. Should other anchor sources be supported, such as Apple Photos (via PhotoKit) or a phone photo dropped onto the sheet? This draft has Google Photos only.

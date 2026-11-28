# Card Import — Idea

## Problem

Getting footage off an SD card and into an editor is slow and fiddly. You click through camera folders such as `DCIM/100MSDCF` and `PRIVATE/M4ROOT/CLIP`, select files by date range by hand, drag and drop them, and name folders yourself. Photos shot abroad also carry the wrong timestamp because the camera clock is still on home time. All of this delays the start of editing in Lightroom (photo) or DaVinci Resolve (video).

## Users

One person, a hobbyist or prosumer shooter who uses Sony cameras and DJI drones or action cams, and sometimes other brands such as GoPro, Insta360, Canon, Nikon or Fujifilm. They import in two situations:

- **Backup:** copy everything new since the last import.
- **Trip or event:** copy one cluster of shots, such as a week-long trip or a single shoot day.

## Current workaround

Finder or Image Capture: open the card, find the right camera subfolders, sort by date, select a range, drag it to a hand-made folder, and split photos from videos by hand. Timestamps are left wrong or fixed later in Lightroom.

## Success measure

- **Primary:** under **30 seconds** from card mount to copy started, for a typical import. Transfer time does not count.
- **Secondary:** no failed imports from running out of disk space, because space is checked before copying.
- **Secondary:** no files lost or deleted without the user explicitly opting in.

## Out of scope

- Deleting card files without explicit opt-in. Delete after import is off by default.
- Starting any action beyond creating folders and copying files on macOS. That means no opening Lightroom or Resolve, no cloud sync, and no catalog import.
- Editing, renaming or transcoding individual files. The timestamp fix is the only change made to files.
- Platforms other than macOS.

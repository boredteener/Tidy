# Tidy

A free, offline-first iPhone camera roll cleaner. No ads, accounts, subscriptions, or swipe limits.

## Version 0.1

- Native SwiftUI interface with lavender accents, dark mode, and iOS system controls.
- Photos and videos grouped by month, with persistent review progress.
- Swipe left to queue deletion, right to keep, and up to favorite; buttons do the same.
- Undo during the current app session.
- Video playback, deletion review, keep/rescue, activity totals, and optional haptics.
- PhotoKit access, including limited-library access. No photos are uploaded to a Tidy server. iCloud items may need a download from Apple.
- Storage numbers are estimates from image dimensions/video duration, not exact file sizes or immediately reclaimed storage.

## Install on your iPhone

1. Open **Actions** in this repository and choose **Build Tidy IPA**.
2. Open the latest successful run. If no run appears, select **Run workflow** on main (GitHub Actions must be enabled).
3. Download the **Tidy-v0.1** artifact and extract its ZIP to find Tidy-v0.1.ipa.
4. Sign and sideload the unsigned IPA with Sideloadly or AltStore using your own Apple account. No App Store release or jailbreak is needed. Enable Developer Mode if prompted by iOS. A free Apple account typically requires refreshing the app every seven days.
5. Open Tidy and grant Photos access.

## Test on your phone

Start with disposable photos/videos rather than important memories.

- Check month counts and that recently added photos show up.
- Swipe both directions, swipe up to favorite, and use Undo. Verify favorites in Photos.
- Open a video, play it, and close it.
- Force quit and reopen: keep/delete marks and progress should persist.
- Queue a disposable image, rescue it in Review, and verify it's still in Photos.
- Queue another disposable image, cancel the native deletion prompt, and ensure the queue remains intact.
- Confirm deletion on a disposable image and check Photos > Recently Deleted. iCloud deletion also affects synced devices; do not empty that album unless you intend to permanently delete its contents.
- Try dark mode, limited access, haptics, and a large photo library.

## Build locally

Requires macOS, Xcode with the iOS SDK, and XcodeGen. Minimum iOS 17.

```sh
brew install xcodegen
swift scripts/icon.swift
xcodegen generate
open Tidy.xcodeproj
```

Select your own signing team to run on a device. The Actions workflow compiles an unsigned device build and packages it as an IPA.

Phase 2 (duplicates, similar photos, screenshots, large files and additional cleaning tools) is not included yet.

# Tidy

A free, offline-first iPhone camera roll cleaner. No ads, accounts, subscriptions, or swipe limits.

## Version 0.2

- Native SwiftUI interface with lavender accents, dark mode, and iOS system controls.
- Photos and videos grouped by month, with persistent review progress.
- Swipe left to queue deletion, right to keep, and up to favorite; buttons do the same.
- Undo during the current app session.
- Video playback, deletion review, keep/rescue, activity totals, and optional haptics.
- PhotoKit access, including limited-library access. No photos are uploaded to a Tidy server. iCloud items may need a download from Apple.
- Storage numbers are estimates from image dimensions/video duration, not exact file sizes or immediately reclaimed storage.

## Install on your iPhone

1. Open [Releases](https://github.com/boredteener/Tidy/releases).
2. Open **Tidy v0.2** and download **Tidy-v0.2.ipa** directly from Assets.
3. Sign and sideload the unsigned IPA with Sideloadly or AltStore using your own Apple account. No App Store release or jailbreak is needed. Enable Developer Mode if prompted by iOS. A free Apple account typically requires refreshing the app every seven days.
4. Open Tidy and grant Photos access.

If the release is not available yet, check [Actions](https://github.com/boredteener/Tidy/actions). A successful build automatically publishes the IPA to Releases; a failed build does not replace the existing download.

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
python3 -m venv .icon-venv
.icon-venv/bin/pip install Pillow
.icon-venv/bin/python scripts/icons.py
xcodegen generate
open Tidy.xcodeproj
```

Select your own signing team to run on a device. The Actions workflow compiles an unsigned device build and packages it as an IPA.

## New in Phase Two

The Clean tab offers screenshots, On This Day, randomized unreviewed items, user albums, exact original-image duplicate detection (SHA-256), perceptual similarity, low-detail/possible blur suggestions and original-resource sizes for files at least 5 MB. Scans run locally and skip unavailable iCloud originals. Similarity and blur are heuristic suggestions, not definitive matches. Exact duplicate comparison covers primary original still-image data, not edits or Live Photo motion components. No automatic deletion.

Settings includes six accent themes and six selectable app icons. Icons are compact versions of the approved artwork, rescaled for the asset catalog. iOS or the signing tool may limit alternate icons. Existing progress uses the original v0.1 data key; install as an update using the same bundle ID and signing identity, without uninstalling.

v0.1 remains available as a separate release. Try the new categories, cancel a scan, verify duplicate candidates, switch themes and test each icon. The size scan measures a primary original resource, not the complete size of every associated resource. Scan results are session-local.

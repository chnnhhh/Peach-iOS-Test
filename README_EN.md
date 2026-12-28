# Peach iOS Test

[简体中文](./README.md) · **English**

A native iOS client for self-hosted **Peach Media Server** (SwiftUI · iOS 17.0+).

## How to Use

### 1. Install on iPhone
- **From IPA**: Grab `Peach-iOS-Test-unsigned.ipa` (from Codemagic CI or a local build), sign it with your own iOS signing tool, and install it on your device.
- **Build from Source**:
  ```bash
  pod install
  open PeachTest.xcworkspace
  ```
  Select your signing team in Xcode to run on a device. You can also run `bash scripts/build-unsigned-ipa.sh` to package an unsigned IPA under `artifacts/`, or `swift test` to run core unit tests.

### 2. Connect to Your Server
1. Open **Peach Test** and enter your Peach server URL (supports public HTTPS domains like `peach.example.com` or LAN HTTP addresses like `http://192.168.x.x:8900`) and access password.
2. Your password is saved to the device Keychain for automatic session renewal and cleared when you sign out under **Account**.

### 3. Playback Gestures & Quick Tips
- **Double-tap Left / Center / Right**: Rewind / Play-Pause / Fast-forward (consecutive taps accumulate seconds).
- **Swipe Left / Right**: Scrub playback progress (forward & backward sensitivities can be tuned separately in *Account → Playback Gestures*).
- **Long-press**: Hold for `2×` speed; release to return to `1×`.
- **Swipe Up / Down**: Left side adjusts brightness, right side adjusts volume, and swiping down from the center in portrait closes the player.
- **SFW Blur Mode**: Tap the eye icon on Home/Library (or toggle in *Account*) to blur covers, avatars, and previews at once.

---

## Core Features

- **Home Highlights**: Quick access to cross-device *Continue Watching*, *Recently Added*, and **Mix** continuous queues of similar works.
- **Library & Filtering**: Search by code, title, performer, or tag; combine and save custom filters; switch between Large Cards (tap for muted video preview) and Dense Grid layouts.
- **Category Index**: Browse and favorite performers, studios, tags, series, and creators.
- **Multiple Viewing Modes**:
  - **Direct Original Playback**: Dual `AVPlayer` + `VLCKit` engine streams MP4 / MKV original files directly, with Picture-in-Picture (PiP), portrait/landscape rotation, and playback queues.
  - **Immersive Feed**: Fullscreen vertical swipe paging over a randomized queue matching your active filters.
  - **Video Wall**: 2D pan-and-zoom cover/thumbnail canvas with tap-to-focus playback.
- **Personal Records & Offline Cache**: Ratings, climax counter (with undo), Like / Dislike, Watch Later, playlists, and in-app tag editing, plus optional local caching for preview frames and timeline thumbnails.
- **Read-Only Server Safety**: View server tasks and configuration status safely—destructive or server-mutating actions (media deletion, full-library scans/scrapes, or server config edits) are intentionally omitted.

---

## Notes

- **Requirements**: iPhone running iOS 17.0+ (with adaptive side-rail layout on wide screens and iPhone Duo) and Peach Server `0.52.0+`.
- **More Docs**: See [FEATURE-MATRIX.md](./FEATURE-MATRIX.md), [ACCEPTANCE.md](./ACCEPTANCE.md), and [HANDOVER.md](./HANDOVER.md) for detailed parity and build notes (in Chinese).

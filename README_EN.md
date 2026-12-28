# Peach iOS Test

[简体中文](./README.md) · **English**

![Platform](https://img.shields.io/badge/Platform-iOS%2017.0%2B-coral)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138)
![UI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)
![Playback](https://img.shields.io/badge/Playback-AVPlayer%20%2B%20VLCKit%204.0-5E5CE6)

A standalone native SwiftUI iPhone client for self-hosted **Peach Media Server** instances. Supports both LAN HTTP and public HTTPS endpoints, featuring a personalized home feed with cross-device resume, multi-facet library filtering, performer/tag entity indexes, dual-engine original-file playback (`AVPlayer` + `VLCKit`), TikTok-style immersive random queues, an interactive 2D video wall, and personal watch records.

| Overview | Details |
| --- | --- |
| Display Name | `Peach Test` (target `PeachTest`) |
| Bundle ID | `com.axcz1.peachios.test` |
| Platform & Arch | iOS 17.0+ · iPhone ARM64 (with iOS 26+ Liquid Glass and wide-screen / iPhone Duo adaptations) |
| Server Compatibility | Peach `0.52.0+` (auto-detects server version to progressively unlock `0.59`–`0.65+` features) |
| Build Artifact | Unsigned `Peach-iOS-Test-unsigned.ipa` (fully isolated from `NAS-ios`) |

---

## Key Features

### 1. Four-Tab Architecture & Adaptive Chrome
- **Home · Library · Index · Account**: Uses a frosted bottom tab bar on compact iPhones and automatically switches to a floating right-side glass navigation rail (native Liquid Glass on iOS 26+ with frosted material fallback) plus an occlusion-aware upper-right back button on wide displays and iPhone Duo.
- **Dedicated Home Feed (`Highlights`)**: Independently loads **Continue Watching** (with cross-device server history), **Recently Added** horizontal strips, and a two-tier **Mix Continuous Queue Card** for similar works (start from the seed item or jump straight into any queued track, with one-tap Mix cycling).
- **SFW Soft-Blur Mode**: Instantly blurs cover artwork, performer avatars, and preview strips across Home, Library, and Account, with an explicit confirmation prompt before launching playback from Home while SFW is active.

### 2. Catalog Search, Advanced Filtering & Previews
- **Dual-Density Adaptive Grid**: Toggle between **Large Cards** (1–2 column 3:4 poster layout with muted original-video snippet previews that continue smoothly while ≥65% visible) and **Dense Grid** (2–4 adaptive columns).
- **Full-Text Search & Combined Filters**: Search across codes, titles, performers, and tags with server-synced search history. Filter by media library, watch state, performer, studio, included/excluded tags (AND / OR matching), release year, region, aspect orientation, and rating / resolution / file-size / duration / count ranges.
- **Saved Filters**: Save complex filter combinations locally or sync them to the Peach server, and launch them directly as dynamic playback queues.
- **Entity Index & Scoped Filtering**: Browse performer, studio, tag, series, and creator directories with entity favorites. Selecting tags inside an entity profile filters works in place while preserving the entity scope and scroll position on back navigation.

### 3. Dual-Engine Original Playback & Multi-Mode Viewing
- **Direct Original-Stream Playback (`AVPlayer` + `VLCKit`)**: Streams original files over HTTP Range without falling back to server-side HLS transcoding. Uses native `AVPlayer` hardware decoding when supported and seamlessly switches to `VLCKit 4.0` for MKV or unsupported codecs/containers (with software-decoding fallback, `:clock-master=input` instant rate switching, and `VLCAVSampleAudioSyncBridge` audio clock compensation).
- **Three Viewing Modes**:
  - **Standard Player**: Dynamic source-continuation and similar-works Mix queue panel, live network read-rate & clock HUD, codec/resolution/decoder badge, timeline climax markers & cached seek thumbnails, portrait/landscape rotation, and system Picture-in-Picture (PiP).
  - **Immersive Mode (Random Queue)**: Pulls a seeded paginated random queue matching active filters for full-screen vertical swipe paging, sharing unified fullscreen controls and PiP handoff.
  - **2D Video Wall**: Recreates 4 sets of 12-tile geometric wall templates with 2D pan/zoom camera navigation, focus-and-reflow inspection, cover/thumbnail toggle, audio toggle, and infinite exploration.
- **Precision Touch Gestures**:
  - Left / Center / Right zone double-tap (rewind / play-pause / fast-forward, with a 700ms single-tap continuation window that accumulates seek offsets).
  - Horizontal screen scrubbing with live preview (independent forward and backward swipe sensitivities adjustable from `1–100` under *Account → Playback Gestures*).
  - `250ms` press-and-hold for instant `2×` speed boost; release to restore `1×`.
  - Vertical edge swipes for brightness and volume adjustment; downward swipe in portrait to dismiss.

### 4. Item Details, Personal Records & Dual-Track Caching
- **Personal Interactions & Tag Editor**: 5-star ratings (`0–100` scale, tap active star to clear to `NULL`), **Climax Counter** (live count, single-use idempotent undo, and timestamped markers), Like / Dislike / Seen toggles, Watch Later bookmarks, playlist creation & resume, in-place tag search/editing (with long-press removal and undo), and Similar Works recommendations.
- **30-Frame Filmstrip & Full-Resolution Frame Decode**: Inspect a 30-frame timeline strip on the detail page and tap any slot to decode, zoom, and cache the full-resolution PNG frame directly from the source timestamp.
- **Independent Dual-Track Offline Cache**:
  - **Full-Resolution Detail Previews (PNG)**: Background whole-library scan with pause/resume and disk-usage tracking.
  - **Timeline Seek Thumbnails (WebP)**: Bounded rolling-concurrency sync from Media Browser that continues across tabs in the app lifecycle.
- **Keychain Auth & Redacted Diagnostics**: Stores server passwords in the iOS Keychain for automatic session renewal and clears them on sign-out. Includes a rolling 1-hour local runtime log (`ios-runtime.jsonl`) with automatic sensitive-data redaction (`PeachLogRedactor`) and resilient background batch upload.

---

## Peach Server Version Matrix

On sign-in, the app probes `PeachVersion` and progressively enables capabilities supported by your server:

| Peach Version | Unlocked Capabilities |
| --- | --- |
| `0.52.0+` | Catalog browsing, full-text search, base filters & sorting, entity indexes, item details & tag editing, original-stream playback, immersive queue, video wall, ratings/climax/like/watch-later, read-only tasks & config |
| `0.59.0+` | Excluded tags, rating, and resolution column filters (`supportsColumns`) |
| `0.60.0+` | File size, duration, and play/climax count range filters (`supportsRanges`) |
| `0.63.0+` | Server-synced saved filters and saved-filter playback queues (`supportsFilterQueues`) |
| `0.64.0+` | Server playback history and cross-device resume positions (`supportsPlayerHistory`) |
| `0.65.0+` | Dedicated personal lists and state filters (*Liked*, *Disliked*, *Seen* via `supportsPersonalLists`) |

---

## Project Structure

```text
Peach-iOS-Test/
├── PeachTest/
│   ├── App/                 # App entry point (PeachTestApp) & session router (RootView)
│   ├── Core/                # UI-decoupled domain logic (also exposed as SwiftPM PeachTestCore)
│   │   ├── PeachAPI.swift           # REST client, cookie session auth, and API models
│   │   ├── PlaybackController.swift # Playback state machine, resume memory, telemetry, and PiP
│   │   ├── VLCOriginalPlayer.swift  # VLCKit decoding, frame-confirmed seek, and audio sync bridge
│   │   ├── PlaybackQueue.swift      # Paginated source continuation and Mix queue engine
│   │   ├── CatalogFilters.swift     # Server version capabilities and multi-facet filter models
│   │   ├── NavigationRailLayout.swift # Wide-screen / Duo side rail and occlusion back-button math
│   │   └── ...                      # Disk caches, seek-thumbnail sync, gestures, and log redaction
│   ├── Features/
│   │   ├── Auth/            # Sign-in screen and Keychain password persistence
│   │   ├── Library/         # Home Highlights feed, catalog grid, filter sheet, and saved filters
│   │   ├── Browse/          # Performer/studio/tag/series/creator index and entity profiles
│   │   ├── Detail/          # Item details, tag editor, and similar-works strip
│   │   ├── Player/          # Standard player, shared fullscreen chrome, queue panel, and live HUD
│   │   ├── Immersive/       # Vertical-paging random queue player
│   │   ├── Wall/            # 2D geometric video wall and focus inspection view
│   │   └── Account/         # Account hub, personal lists, stats, gesture tuning, caches, read-only admin & logs
│   ├── Shared/              # Liquid Glass chrome, gesture overlay, filmstrip, and remote artwork views
│   └── Resources/           # AppIcon and accent color assets
├── PeachTestTests/          # 24 unit test suites with media & HTTP test fixtures
├── Configuration/           # Info.plist configuration
├── scripts/                 # Unsigned IPA build script (build-unsigned-ipa.sh) & validator (verify-ipa.py)
├── Package.swift            # SwiftPM manifest for fast host-side core testing (PeachTestCore)
├── Podfile                  # CocoaPods dependencies (VLCKit 4.0.0a25)
├── PeachTest.xcconfig       # Build settings, Bundle ID, and Swift strict concurrency flags
└── codemagic.yaml           # Codemagic CI workflow for unsigned ARM64 Release IPAs
```

---

## Testing & Building

### Prerequisites
- macOS 14.0+ with Xcode (iOS 17+ SDK)
- Swift 6.0+ toolchain
- CocoaPods (for `VLCKit`)
- Python 3 (for IPA verification)

### 1. Run Core Unit Tests (No Simulator Required)
Networking, filter logic, playback state machines, queues, layout geometry, caching, and log redaction live in the `PeachTestCore` SwiftPM target and run directly on the host toolchain:

```bash
swift test
swift test --configuration release
```

### 2. Open in Xcode
Install CocoaPods dependencies first, then open the generated `.xcworkspace`:

```bash
pod install
open PeachTest.xcworkspace
```

### 3. Build & Validate Unsigned Release IPA
Run the reproducible packaging pipeline (executes Debug & Release SwiftPM tests, `pod install`, unsigned ARM64 Release `xcodebuild`, Payload packaging, `verify-ipa.py` structural checks, and SHA256 generation):

```bash
BUILD_NUMBER=1 bash scripts/build-unsigned-ipa.sh
```

Generated outputs in `artifacts/`:
- `artifacts/Peach-iOS-Test-unsigned.ipa` — Unsigned iPhone ARM64 app package (ready for your signing tool of choice)
- `artifacts/Peach-iOS-Test-unsigned.ipa.sha256` — SHA256 checksum
- `artifacts/ipa-validation.json` — Validation report (Bundle ID, Mach-O slice, minimum OS, Info.plist)
- `artifacts/build-summary.txt` — Build metadata summary

---

## Safety & Scope Boundaries

- **Standalone Isolation**: Uses a dedicated Bundle ID (`com.axcz1.peachios.test`) and Codemagic workflow (`ios-unsigned-ipa`). It never modifies or overwrites `NAS-ios` builds.
- **Production Library Safety (Read-Only Admin)**: *Task Center* and *Data Management & Configuration* are strictly read-only. Destructive or server-mutating operations—such as deleting media, emptying trash, triggering full-library scans/scrapes, submitting downloads, or changing server auth/tunnel settings—are intentionally excluded.
- **Credential & Log Hygiene**: No server addresses, passwords, or API tokens are committed to the repository. Credentials reside strictly on-device, and runtime logs pass through `PeachLogRedactor` prior to storage or upload.

---

## Related Documentation

- [FEATURE-MATRIX.md](./FEATURE-MATRIX.md) — Feature-by-feature and API parity table against Peach Web (in Chinese)
- [ACCEPTANCE.md](./ACCEPTANCE.md) — Historical build records and on-device acceptance checklists (in Chinese)
- [HANDOVER.md](./HANDOVER.md) — Build evolution, VLC audio/clock tuning baselines, and engineering handover notes (in Chinese)

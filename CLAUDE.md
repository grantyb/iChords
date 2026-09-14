# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Setup & Build

This project uses **XcodeGen** to generate the `.xcodeproj` from `project.yml`.

```bash
./setup.sh          # First-time setup: installs XcodeGen, generates project, opens Xcode
xcodegen generate   # Regenerate Xcode project after editing project.yml
```

Build and run via Xcode (iOS Simulator or device). The project targets **iOS 26.0+**, requires **Xcode 26+**, and uses **Swift 6.0** with strict concurrency enabled (`SWIFT_STRICT_CONCURRENCY: targeted`).

To run the project, use applescript to tell XCode to use the Run command from the Project menu

## Architecture Overview

**iChords** is a SwiftUI iPhone app for learning guitar chords. Users search Songsterr for songs, save them to a local library, and play along with synchronized chord display.

### Core Data Flow

1. **Search**: `SearchView` → `SongsterrService` → Songsterr API (two-step: metadata then ChordPro file) + iTunes API (artwork) → creates `Song` in SwiftData
2. **Library**: `LibraryView` queries SwiftData for all non-deleted `Song` records
3. **Playback**: `PlayView` renders the song's raw ChordPro source via `SongSheetView` inside an `AutoScrollView` that scrolls at a user-set points-per-second rate. There is no timing model: the user nudges the sheet by dragging if it drifts.

### Key Layers

- **`AppState`** (`@Observable`, UserDefaults-backed) — singleton for cross-view state: active song, sort preference, scroll offset. Persists itself as one Codable value; properties write back on change, so views never call `save()`
- **`AutoScrollController` / `AutoScrollView`** — play/pause state, points-per-second speed, and a display-link-driven `ScrollView` that pauses while the user drags and resumes where they let go
- **`RawChordPro`** — classifies raw source lines (blank, tab group, directive, section, text) and styles inline `[chord]` markers; the sheet shows source as written, only tab lines get a custom renderer (`TabLineView`)
- **`Chord` / `ChordQuality` / `GuitarVoicings`** (`iChords/Chords/`) — chord symbol parsing, interval table, and guitar shapes behind the tap-a-chord detail sheet (`ChordDetailSheet`, `ChordDiagramViews`)
- **`SongFileSync` / `LinkedFile`** (`iChords/Sync/`) — mirrors a song to an external .chordpro file chosen with the document picker (security-scoped bookmark on `Song`); imports on change via `NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope` and on app activation, writes back after in-app edits. No iCloud entitlement (personal team can't have one), so the file lives wherever the user picks, typically iCloud Drive.
- **`ChordProParser`** — regex-based parser used for title/artist and the unique-chord palette in the hero header
- **`SongsterrService`** — async API client; fetches song list then resolves ChordPro URL via revision ID
- **SwiftData models**: `Song` (core entity with soft-delete, play tracking, per-song `scrollSpeed`), `ChordVersion` (edit history), `RecentSearch` (search cache)

### Interface conventions

The UI is built on iOS 26 Liquid Glass and adapts to light and dark. Reach for the
system first: `.navigationTitle`/`.navigationSubtitle` and toolbar content rather
than hand-drawn headers, `.searchable` rather than a text field and a Search button,
`ContentUnavailableView` for empty states, `.safeAreaBar` and `.glassEffect` rather
than painted strips, swipe actions rather than buttons inside rows. `Theme` holds
only the three colours that are the app's own — accent, section heading, favourite —
and everything else comes from semantic system colours, so glass can tint itself
against what is behind it. Don't set `.preferredColorScheme` or paint opaque
toolbar backgrounds.

### Deliberately removed

Microphone chord detection, lyric speech tracking, and the per-beat timing/recording system were dead ends and have been deleted. Don't reintroduce timing-based "smart" scrolling; the design is a constant-rate scroll the player corrects by hand. `Song.linesData` remains in the schema but is unused.

### Data Persistence

- **SwiftData** for all models — schema versioning defined in `SchemaVersions.swift`; all stages are lightweight. V5 was removed from the plan because its model was identical to V4, which breaks staged-migration checksums.
- Songs use **soft deletes** (`deletedAt` timestamp) rather than hard deletion
- `AppState` persists lightweight UI state to **UserDefaults**

### Networking

Songsterr endpoints:
- Search: `GET https://www.songsterr.com/api/songs?pattern={query}`
- Metadata: `GET https://www.songsterr.com/api/chords/{songId}`
- ChordPro file: `GET https://chordpro2.songsterr.com/{songId}/{revisionId}/{chordpro}.chordpro`

All requests use `User-Agent: iChords/1.0`.

## Project Configuration

Add new source files to `project.yml` under the `sources` key — the project will not compile them otherwise. After editing `project.yml`, run `xcodegen generate`.

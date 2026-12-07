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

**iChords** is a SwiftUI iPhone app for learning guitar chords. Users search Ultimate Guitar for songs, save them to a local library, and play along with synchronized chord display.

### Core Data Flow

1. **Search**: `SearchView` → `SongSearch` (pages loaded as the list scrolls) → `UltimateGuitarService`; opening a hit runs `SearchResultImporter`, which fetches the tab, converts it to ChordPro (`UltimateGuitarConverter`), adds iTunes artwork and hands `PlayView` an unsaved `Song` to look over; the song only enters SwiftData when the user taps Add to library
2. **Library**: `LibraryView` queries SwiftData for all non-deleted `Song` records
3. **Playback**: `PlayView` renders the song's raw ChordPro source via `SongSheetView` inside an `AutoScrollView` that scrolls at a user-set points-per-second rate. There is no timing model: the user nudges the sheet by dragging if it drifts.

### Key Layers

- **`AppState`** (`@Observable`, UserDefaults-backed) — singleton for cross-view state: active song, sort preference, scroll offset. Persists itself as one Codable value; properties write back on change, so views never call `save()`
- **`AutoScrollController` / `AutoScrollView`** — play/pause state, points-per-second speed, and a display-link-driven `ScrollView` that pauses while the user drags and resumes where they let go
- **`RawChordPro`** — classifies raw source lines (blank, tab group, directive, section, text) and styles inline `[chord]` markers; the sheet shows source as written, only tab lines get a custom renderer (`TabLineView`)
- **`Chord` / `ChordQuality` / `GuitarVoicings`** (`iChords/Chords/`) — chord symbol parsing, interval table, and guitar shapes behind the tap-a-chord detail sheet (`ChordDetailSheet`, `ChordDiagramViews`)
- **`SongFileSync` / `LinkedFile`** (`iChords/Sync/`) — mirrors a song to an external .chordpro file chosen with the document picker (security-scoped bookmark on `Song`); imports on change via `NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope` and on app activation, writes back after in-app edits. No iCloud entitlement (personal team can't have one), so the file lives wherever the user picks, typically iCloud Drive.
- **`ChordProParser`** — regex-based parser used for title/artist and the unique-chord palette in the hero header
- **`UltimateGuitarService`** — scrapes Ultimate Guitar's web pages (there is no API): paged chords search, matching artists' catalogues, and the tab page itself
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

Ultimate Guitar pages, each read from the JSON in its `js-store` element:
- Search: `GET https://www.ultimate-guitar.com/search.php?search_type=title&type=300&value={query}&page={n}` (`type=300` is chords; `pagination.total` gives the page count)
- Artists: the same with `search_type=bands`, then each artist's page with `?filter=chords`
- Tab: the hit's `tab_url`

Requests send a desktop browser user agent, because the mobile site omits the data. Scraping is against Ultimate Guitar's terms of service, which is why this stays a personal app and is not distributed.

Songsterr support was removed: most of its catalogue is tablature without a chord sheet. Songs imported from it earlier keep `source == "songsterr"` and still play.

## Project Configuration

Add new source files to `project.yml` under the `sources` key — the project will not compile them otherwise. After editing `project.yml`, run `xcodegen generate`.

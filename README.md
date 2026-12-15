# Flow

A small, fast, keyboard-first Mac player for your Apple Music library.

Flow doesn't play audio itself. Most library tracks are Apple Music subscription
tracks, so Flow drives **Music.app** (kept hidden in the background) with Apple
Events and gives it a faster UI.

## Build & run

```sh
scripts/build-app.sh          # release build → build/Flow.app
open build/Flow.app
swift test                    # unit tests (search, settings)
```

The first launch asks for permission to control Music. The build script signs
with your *Apple Development* certificate, so macOS remembers that permission
across rebuilds. Ad-hoc signing (`SIGN_IDENTITY=-`) makes macOS ask again after every build.

## How it stays fast

- **Bulk reads.** `Music/LibraryReader.swift` reads every track's properties
  with one Apple Event per property (JXA `tracks.name()` etc.) plus one call per
  playlist. The whole library loads in under a second.
- **Cache first.** The last snapshot is saved to `~/Library/Caches/Flow/library.json`
  and shown at launch. Flow refreshes in the background when it launches, when you
  bring it to the front (if the snapshot is over 2 minutes old) and on ⌘R. Folder
  moves that iCloud reverts show up as they really are on the next refresh.
- **Commands** run in-process through a cached, pre-compiled `NSAppleScript`
  (`Music/ScriptRunner.swift`). Each takes a few milliseconds.
- **Player state** updates on Music's `com.apple.Music.playerInfo` notification,
  plus a light 5-second poll for volume and shuffle. The progress bar moves
  between updates by counting forward locally.
- Artwork is fetched only for the playing song and cached per album in
  `~/Library/Caches/Flow/artwork`.

## Shortcuts

Each action has an **In Flow** shortcut and an optional **Anywhere** (system-wide)
shortcut. Rebind both in Settings (⌘,). Click a shortcut, press keys; Delete clears it, Esc cancels.
They are saved to `~/Library/Application Support/Flow/settings.json`.

| Action | In Flow | Anywhere |
|---|---|---|
| Play / Pause | Space | ⌃⌥Space |
| Next / Previous | ⌘→ / ⌘← | ⌃⌥→ / ⌃⌥← |
| Skip ±10 s | ⌥→ / ⌥← | |
| Volume up / down | ⌘↑ / ⌘↓ | ⌃⌥↑ / ⌃⌥↓ |
| Shuffle “All Songs” | ⇧⌘S | ⌃⌥S |
| Toggle shuffle / Cycle repeat | ⌥⌘S / ⌥⌘R | |
| Favourite current song | ⌘L | ⌃⌥L |
| Add current song to Gym / Work | ⇧⌘G / ⇧⌘W | ⌃⌥G / ⌃⌥W |
| Quick search (whole library) | ⌘K | |
| Filter current list | ⌘F | |
| Jump to current song | ⌘J | |
| Library / All Songs / Favourite Songs | ⌘1 / ⌘2 / ⌘3 | |
| Play selection (or selected playlist in sidebar) | Return | |
| Refresh library | ⌘R | |
| Toggle sidebar | ⌃⌘S | |
| Show Flow window | | ⌃⌥M |

Shortcuts without ⌘/⌥/⌃ (such as Space) are ignored while you type in a text field.
The playlists behind “Shuffle”, “Favourites” and the two quick-add actions
are chosen by name in Settings → General.

## Code map

```
Sources/Flow/
  App/        FlowApp (scenes, menus), AppModel (state + every action), Log
  Music/      ScriptRunner (NSAppleScript), MusicController (commands), LibraryReader (JXA bulk read)
  Library/    Models, SearchIndex (fuzzy search), LibraryCache, ArtworkCache
  Shortcuts/  KeyCombo, ShortcutAction (+ defaults), AppSettings, KeyboardRouter, GlobalHotKeys
  Views/      Content, Sidebar, TrackList, NowPlayingBar, QuickSearch, MiniPlayer, Settings
```

## Music.app quirks handled

- The favourite property is `favorited` (`loved` throws an error).
- Favouriting sets `favorited` false → true so the *Favourite Songs* smart playlist refreshes.
- Playlists are always addressed by persistent ID, never by `user playlist "name"`, which can match a folder.
- Adding to a playlist goes through `library playlist 1`. It is skipped if the song is already in the playlist.
- In AppleScript, `st` and `before` are reserved, so the scripts avoid them as variable names.

Logs: `log stream --predicate 'subsystem == "com.adamdamou.flow"' --level debug`

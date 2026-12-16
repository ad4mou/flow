# Flow

A small, fast, keyboard-first Mac player for your Apple Music library.

Flow doesn't play audio itself. Most library tracks are Apple Music subscription
tracks, so Flow drives **Music.app** (kept hidden in the background) with Apple
Events and gives it a faster UI.

## Install

Needs macOS 15 or later and the Music app with your library in it.

```sh
xcode-select --install            # once, if you don't have the Swift tools
git clone https://github.com/ad4mou/flow.git && cd flow
scripts/build-app.sh && open build/Flow.app
```

Flow reads your own library and playlists. Set your shuffle, favourites and two
quick-add playlists in Settings → General.

## Build & run

```sh
scripts/build-app.sh          # release build → build/Flow.app
open build/Flow.app
swift test                    # unit tests (search, settings, queue)
```

The first launch asks for permission to control Music. The build script signs
with your *Apple Development* certificate, so macOS remembers that permission
across rebuilds. Ad-hoc signing (`SIGN_IDENTITY=-`) makes macOS ask again after every build.

## Use it without opening it

- **Search from anywhere: ⌥K.** A Spotlight-style search bar appears over whatever
  you're doing. Type, press ↩, and the song plays. Esc or clicking elsewhere closes it.
  Inside Flow, ⌘K (or just start typing) opens the same bar.
- **The queue: Tab** in the search bar (or ⌃⌥Q / ⌘U) shows what's coming up. Typing
  filters it, and ↩ jumps to a song.
- **Skip without looking.** With the search field empty, ← and → skip back and forward,
  and Space plays/pauses. ⌃⌥← / ⌃⌥→ / ⌃⌥Space work from any app.
- **Mini player: ⌃A.** A quick pop-up with the cover, controls and progress. While it's
  up it has the keyboard, so every Flow shortcut works: ⌘→ / ⌘← skip, Space pauses,
  ⌘L favourites, ⇧⌘G adds to Gym, and typing a letter starts a search. It goes away
  on ⌃A again, Esc, a click elsewhere or switching app (e.g. your ⌥Z for Zed).
  Drag it where you like; it remembers.
- **Raycast / Alfred / Shortcuts** can open these URLs:

  | URL | Does |
  |---|---|
  | `flow://search?q=lesley` | Search bar with text typed in |
  | `flow://queue` | Search bar showing the queue |
  | `flow://action/nextTrack` | Any shortcut action by name: `playPause`, `previousTrack`, `toggleFavourite`, `shuffleMainPlaylist`, `toggleFloatingPlayer`… (see `Shortcuts/ShortcutAction.swift`) |
  | `flow://artist?name=Dave` | Flow window on an artist's page |

## Search

Results show a **Top Result** (the artist if your text starts their name, otherwise
the best song), then **Songs**, **Artists** and **Playlists**. With nothing typed,
the bar shows the song that's playing (with controls), Up Next and recently added songs.

Keys: ↑↓ move, ↩ plays a song or opens an artist/playlist, ⇧↩ shuffles an
artist/playlist or plays a song next, → opens the song's artist, Tab switches to the
queue, Esc closes. All in-app shortcuts (⌘L, ⇧⌘G…) work too.

Matching (`Library/SearchIndex.swift`) forgives typos ("leslie" finds *Lesley*,
"neighborhood" finds *The Neighbourhood*) and ignores case and accents. It splits
collaborations, so *Lesley* by "Dave & Ruelle" is on Dave's page, and "(feat. X)"
songs are on X's page. A query takes well under 1 ms on the full library.

Click any artist name (in song lists, the player bar or Now Playing) to open their page.

## Look & feel

- **Colour that follows the music.** Soft colour blobs drift behind the window. The
  default **Album** theme takes its colours from the playing song's cover. There are 10
  more themes, any accent colour, a calm↔vivid slider, dark or light, 4 font styles and 3
  row densities (Settings → Appearance).
- **Playlist covers.** Each playlist has its own artwork, saved in
  `~/Library/Application Support/Flow/covers/<playlist id>.jpg`. Right-click a playlist →
  **Customise Cover…** to choose your own image, an album mosaic, or a symbol/emoji on a gradient.
- **Artist photos** come from Apple Music. Flow finds the artist through the iTunes Search
  API and checks it against the album names in your library, so two artists called "Dave"
  don't get mixed up. They're cached in `~/Library/Caches/Flow/artists`.
- **Fits any window size.** Below ~1000 pt wide the sidebar shows covers only, and below
  ~820 pt it hides. The song list drops the date column, then the album column. In a really
  small window (about a quarter of the screen) Flow shows just the song, the controls and the
  queue. ⌘B (or the button next to the window buttons) hides the sidebar.
- **Now Playing (⌘P):** large artwork, controls and Up Next.

The background moves with Core Animation (it runs in the window server, not in Flow), and costs under 1% CPU.

## Why Flow has its own queue

When a script starts a specific song, Music queues *only that song*: "next track"
does nothing and playback stops when it ends. So whenever you play a playlist, an
artist or a song from a list, Flow keeps the list itself (`App/PlaybackQueue.swift`),
including its own shuffle order. It starts the next song itself just before the current
one ends, so there's no gap, and also on Next.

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
- Artwork is fetched per album (~15 ms each, on-screen albums first, the rest
  prefetched in the background), downscaled to 160 px JPEG thumbnails and cached in
  `~/Library/Caches/Flow/artwork` (about 8 MB for the whole library).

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
| Search bar | ⌘K | ⌥K |
| Queue (in the search bar) | ⌘U | ⌃⌥Q |
| Mini player | ⌥⌘P | ⌃A |
| Filter current list | ⌘F | |
| Jump to current song | ⌘J | |
| Now Playing (full window) | ⌘P | |
| Home / Songs / All Songs / Favourite Songs | ⌘0 / ⌘1 / ⌘2 / ⌘3 | |
| Move selection / play it | ↑ ↓ / Return | |
| Refresh library | ⌘R | |
| Show / hide sidebar | ⌘B | |
| Show Flow window | | ⌃⌥M |

Shortcuts without ⌘/⌥/⌃ (such as Space) are ignored while you type in a text field.
The playlists behind “Shuffle”, “Favourites” and the two quick-add actions
are chosen by name in Settings → General.

## Code map

```
Sources/Flow/
  App/        FlowApp (scenes, menus, flow:// URLs), AppModel (state + every action),
              PlaybackQueue, Panels (search bar + mini player windows), Log
  Music/      ScriptRunner (NSAppleScript), MusicController (commands), LibraryReader (JXA bulk read)
  Library/    Models, SearchIndex (fuzzy search), LibraryCache, ArtworkStore (lazy art + colours),
              ArtistImageStore (Apple Music artist photos)
  Theme/      RGB, ColorExtractor (palette from artwork), Theme (presets, settings),
              PlaylistStyle (+ CoverImages)
  Shortcuts/  KeyCombo, ShortcutAction (+ defaults), AppSettings, KeyboardRouter, GlobalHotKeys
  Views/      Root, Background, Sidebar, Home, TrackList, NowPlayingBar, NowPlaying,
              (+ CompactPlayer), QuickSearch, FloatingPlayer, PlaylistStyleEditor,
              MiniPlayer (menu bar), Settings, Components
```

## Music.app quirks handled

- The favourite property is `favorited` (`loved` throws an error).
- Favouriting sets `favorited` false → true so the *Favourite Songs* smart playlist refreshes.
- Playlists are always addressed by persistent ID, never by `user playlist "name"`, which can match a folder.
- Adding to a playlist goes through `library playlist 1`. It is skipped if the song is already in the playlist.
- In AppleScript, `st` and `before` are reserved, so the scripts avoid them as variable names.

Logs: `log stream --predicate 'subsystem == "com.adamdamou.flow"' --level debug`


<img width="3024" height="1964" alt="CleanShot 2026-12-16 at 17 17 39@2x" src="https://github.com/user-attachments/assets/14614d4f-2e01-42bf-a0ca-a8671b7787f0" />
<img width="3024" height="1964" alt="CleanShot 2026-12-16 at 17 19 03@2x" src="https://github.com/user-attachments/assets/459a7ac0-38ad-402b-a3c3-689ca247dcb0" />
<img width="3024" height="1964" alt="CleanShot 2026-12-16 at 17 19 17@2x" src="https://github.com/user-attachments/assets/cb8fedd2-29c3-4339-879d-7941846f7fef" />






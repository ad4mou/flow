# Flow

A faster way to play your Apple Music library on a Mac. Press **⌥K** (Option-K) in any app, type a
song, artist or playlist, hit Return, and it plays.

Flow works with the Music app you already have: Music plays the sound in the background, and Flow
gives you a quicker window, search bar and mini player. Free and open source.

<img width="100%" alt="Flow’s home screen" src="https://github.com/user-attachments/assets/14614d4f-2e01-42bf-a0ca-a8671b7787f0" />
<img width="49%" alt="Search from anywhere (⌥K)" src="https://github.com/user-attachments/assets/459a7ac0-38ad-402b-a3c3-689ca247dcb0" />
<img width="49%" alt="Mini player (⌃A)" src="https://github.com/user-attachments/assets/cb8fedd2-29c3-4339-879d-7941846f7fef" />

## Install

There's no ready-made download yet, so your Mac builds Flow from this code. You don't need to
know how to code: once Xcode is installed, you paste three lines and wait a minute or two.

**You need**
- macOS 15 or later
- Songs or playlists saved in your library in the Music app
- [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later, Apple's free developer app. It's a
  large download. Open it once and let it finish setting up. (The command line tools alone,
  `xcode-select --install`, aren't enough.)

**Then** open the Terminal app (press ⌘Space and type "Terminal"), paste this and press Return:

```sh
cd ~ && git clone https://github.com/ad4mou/flow.git && cd flow
scripts/build-app.sh install     # builds, signs and copies Flow to /Applications
open -a Flow
```

If it stops with something about `xcodebuild`, missing macros or "Could not initialize build system", run
`sudo xcode-select -s /Applications/Xcode.app` (it asks for your Mac password), then
`cd ~/flow` and the last two lines again.

On first launch, macOS asks whether Flow may control Music. Click **Allow**: that's how
Flow reads your library and plays songs. If you said no, turn it on in System Settings →
Privacy & Security → Automation.

Flow has no Dock icon. Open it again (Spotlight, Raycast…) to bring its window back, and
quit it with ⌘Q or in Settings.

Optional: in Settings (⌘,) → General, choose which playlist the Shuffle button plays (the
whole library by default) and up to two playlists to add songs to with one shortcut.

**To update** later, paste this and open Flow again:

```sh
cd ~/flow && git pull && scripts/build-app.sh install
```

**To uninstall**, quit Flow and delete `/Applications/Flow.app`,
`~/Library/Application Support/Flow`, `~/Library/Caches/Flow` and the `flow` folder in your home folder.

## Getting started

| Press | To |
|---|---|
| **⌥K** | Search and play from any app |
| **⌃A** | Show or hide the mini player from any app |
| **Space**, **⌘→**, **⌘←** | Play/pause, next, previous (in Flow or the mini player) |
| **⌘U** | See what's coming up |
| **⌘,** | Settings: change any shortcut, theme or playlist |

⌃A normally jumps to the start of a line in text fields. If you use that, change Flow's shortcut
in Settings.

## Privacy

No account, analytics or tracking. Your library stays on your Mac. The only thing Flow looks
up online is artist photos: it sends artist names to Apple.

## Use it without opening it

- **Search from anywhere: ⌥K.** A Spotlight-style search bar appears over whatever
  you're doing. Type, press ↩, and the song plays. Esc or clicking elsewhere closes it.
  Inside Flow, ⌘K (or just start typing) opens the same bar.
- **The queue: Tab** in the search bar (or ⌘U in Flow) shows what's coming up. Typing
  filters it, and ↩ jumps to a song.
- **Skip without looking.** With the search field empty, ← and → skip back and forward,
  and Space plays/pauses. You can add global
  shortcuts for other actions in Settings.
- **Mini player: ⌃A.** A quick pop-up with the cover, controls and progress. While it's
  up it has the keyboard, so every Flow shortcut works: ⌘→ / ⌘← skip, Space pauses,
  ⌘L favourites, ⇧⌘G adds to your quick-add playlist, and typing a letter starts a
  search. It goes away on ⌃A again, Esc, a click elsewhere or switching app. Drag it where you like; it remembers.
- **Raycast / Alfred / Shortcuts** can open these URLs:

  | URL | Does |
  |---|---|
  | `flow://search?q=lesley` | Search bar with text typed in |
  | `flow://queue` | Search bar showing the queue |
  | `flow://action/nextTrack` | Any shortcut action by name: `playPause`, `previousTrack`, `toggleFavourite`, `shuffleMainPlaylist`, `toggleFloatingPlayer`… (see `Shortcuts/ShortcutAction.swift`) |
  | `flow://artist?name=Dave` | Flow window on an artist's page |

## Search

Results show a **Top Result** (a playlist or artist if your text starts its name, otherwise
the best song), then **Playlists**, **Artists** and **Songs**. With nothing typed,
the bar shows the song that's playing (with controls), Up Next and recently added songs.

Keys: ↑↓ move, ↩ plays a song, shuffles a playlist or opens an artist, ⇧↩ plays a
song next, opens a playlist or shuffles an artist, → opens the artist or playlist, Tab switches to the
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

## Shortcuts

Each action has an **In Flow** shortcut and an optional **Anywhere** (system-wide)
shortcut. Rebind both in Settings (⌘,). Click a shortcut, press keys; Delete clears it, Esc cancels.
They are saved to `~/Library/Application Support/Flow/settings.json`.

| Action | In Flow | Anywhere |
|---|---|---|
| Play / Pause | Space | |
| Next / Previous | ⌘→ / ⌘← | |
| Skip ±10 s | ⌥→ / ⌥← | |
| Volume up / down | ⌘↑ / ⌘↓ | |
| Shuffle your main playlist | ⇧⌘S | |
| Toggle shuffle / Cycle repeat | ⌥⌘S / ⌥⌘R | |
| Favourite current song | ⌘L | |
| Add current song to quick-add playlist 1 / 2 | ⇧⌘G / ⇧⌘W | |
| Search bar | ⌘K | ⌥K |
| Queue | ⌘U | |
| Mini player | ⌥⌘P | ⌃A |
| Filter current list | ⌘F | |
| Jump to current song | ⌘J | |
| Now Playing (full window) | ⌘P | |
| Home / Songs / main playlist / favourites | ⌘0 / ⌘1 / ⌘2 / ⌘3 | |
| Move selection / play it | ↑ ↓ / Return | |
| Refresh library | ⌘R | |
| Show / hide sidebar | ⌘B | |
| Show / hide Flow (not set) | | |

Shortcuts without ⌘/⌥/⌃ (such as Space) are ignored while you type in a text field.
The playlists behind “Shuffle”, “Favourites” and the two quick-add actions
are chosen by name in Settings → General.

# For developers

Flow is a SwiftUI app that drives Music.app with Apple Events, because most library tracks are
subscription tracks that only Music can play.

## Build & run

```sh
scripts/build-app.sh          # release build → build/Flow.app
scripts/build-app.sh install  # …and install it in /Applications (Raycast, Spotlight)
open build/Flow.app
swift test                    # unit tests (search, settings, queue)
```

The build script signs with your *Apple Development* certificate if you have one, so macOS
remembers the Music permission across rebuilds. Without one it signs ad hoc, which works
too, but macOS may ask for the permission again after each rebuild.

## Why Flow has its own queue

When a script starts a specific song, Music queues *only that song*: "next track"
does nothing and playback stops when it ends. So whenever you play a playlist, an
artist or a song from a list, Flow keeps the list itself (`App/PlaybackQueue.swift`),
including its own shuffle order. It starts the next song itself just before the current
one ends, so there's no gap, and also on Next. If Music's Autoplay (∞) starts a suggestion
anyway, Flow goes back to your queue (`App/QueueGuard.swift`).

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

## Code map

```
Sources/Flow/
  App/        FlowApp (scenes, menus, flow:// URLs), AppModel (state + every action),
              PlaybackQueue, QueueGuard, Panels (search bar + mini player windows), Log
  Music/      ScriptRunner (NSAppleScript), MusicController (commands), LibraryReader (JXA bulk read)
  Library/    Models, SearchIndex (fuzzy search), LibraryCache, ArtworkStore (lazy art + colours),
              ArtistImageStore (Apple Music artist photos)
  Theme/      RGB, ColorExtractor (palette from artwork), Theme (presets, settings),
              PlaylistStyle (+ CoverImages)
  Shortcuts/  KeyCombo, ShortcutAction (+ defaults), AppSettings, KeyboardRouter, GlobalHotKeys
  Views/      Root, Background, Sidebar, Home, TrackList, NowPlayingBar, NowPlaying,
              (+ CompactPlayer), QuickSearch, FloatingPlayer, PlaylistStyleEditor,
              MiniPlayer (optional menu bar player), Settings, Components
```

## Music.app quirks handled

- The favourite property is `favorited` (`loved` throws an error).
- Favouriting sets `favorited` false → true so the *Favourite Songs* smart playlist refreshes.
- Playlists are always addressed by persistent ID, never by `user playlist "name"`, which can match a folder.
- Adding to a playlist goes through `library playlist 1`. It is skipped if the song is already in the playlist.
- In AppleScript, `st` and `before` are reserved, so the scripts avoid them as variable names.

Logs: `log stream --predicate 'subsystem == "com.adamdamou.flow"' --level debug`

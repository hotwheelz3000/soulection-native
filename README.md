# Soulection (soulection-native)

The native Soulection Radio: every screen is SwiftUI, and the site is used only for its data and SoundCloud's player. Unofficial; not affiliated with Soulection.

- **Home:** Continue listening and every show, newest first; dice for a random show, shuffle for Mixtape.
- **Show page:** cover, Play or Resume, the tracklist with times and hearts; tap a song to play from it.
- **Player:** glass mini player above the tabs, big player with previous/next song, like, sleep timer and the show's songs. Colors follow the show's cover.
- **Likes and History:** filter, play from a song, swipe to remove.
- **Songs:** search every tracklist the app has read.
- **Settings:** import Soulection Radio's backup file, export a backup, the Log.

## How it works

- `SiteBridge.swift`: a hidden web view opens radio.soulection.com and reads its data the way a browser does (the database address, the show list, show pages).
- `Player.swift`: SoundCloud's official widget in a hidden 1×1 web view, controlled by the app; lock-screen details, History, Continue listening, Mixtape, sleep timer, show colors.
- `Catalog.swift` (shows and show pages, saved on the phone), `Library.swift` (Likes, History, Continue listening in Soulection Radio's backup format; Songs search), `Theme.swift` (colors, show colors).
- `rust/`: the Rust core from Soulection Radio (cover colors, search).
- Built with xtool on GitHub Actions; every push builds, `main` publishes the unsigned IPA.

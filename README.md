# Soulection Test (soulection-native)

Phase 1 of the native Soulection Radio: a test app that proves playback before anything else is built. Unofficial; not affiliated with Soulection.

- A plain list of shows, read from the same read-only data the website uses.
- Tap a show to play it through SoundCloud's official widget, running in a hidden 1×1 web view.
- Play/Pause, a jump-to-time slider and the time; audio keeps playing with the screen locked.
- **Log** (top right) shows what loaded or failed; **Copy** puts it on the clipboard for a bug report.

## Phase 1 test

1. A show plays for 10 minutes with the screen locked.
2. Playback survives a phone call.
3. Jumping to a time lands there.

## How it's built

- `Sources/SoulectionNative/`: `ShowStore.swift` (show data), `HiddenPlayer.swift` (the hidden SoundCloud player), `ContentView.swift` (the test screen), `TestLog.swift` (the Log).
- Built with xtool on GitHub Actions from the my-ios-app-template template; every push builds, `main` publishes the unsigned IPA to the `latest` release.

# Encore

Spotify in the macOS menu bar: what's playing, and the controls, without leaving what you're doing.

- **Pill:** the song's cover and title, with previous, play and next right in the menu bar. Four styles: cover and controls, progress fill, both, or album glow.
- **Panel:** hover the pill and it opens: cover, scrubber, shuffle, repeat and volume. Its accent colour comes from the album cover.
- **Liquid Glass** (macOS 26), optional, with three transparency levels. Right-click the pill for styles and settings.

## Install

1. Download `Encore-1.0.dmg` from [Releases](../../releases/latest) and drag Encore to Applications.
2. Open it. The app isn't signed by Apple, so the first time macOS blocks it: go to **System Settings → Privacy & Security → Open Anyway**.
3. The first time you use a control, allow Encore to control Spotify.

Needs macOS 13 or later and the Spotify desktop app.

## How it works

Encore talks to the Spotify app with AppleScript, so no account or API key is needed. It never opens Spotify by itself.

## Build from source

```bash
./build.sh        # universal app in build/Encore.app (Command Line Tools are enough, no Xcode)
./make-dmg.sh     # build/Encore-1.0.dmg
```

## Notes

Personal, unofficial project. Not affiliated with or endorsed by Spotify. "Spotify" is a trademark of Spotify AB.

MIT licensed.

# Video Player for macOS

🇬🇧 English · [🇮🇩 Bahasa Indonesia](README.id.md)

A lightweight, VLC-style video player for the Mac with a native **Liquid Glass** interface.
Hold <kbd>Space</kbd> for 2× speed, seek with the arrow keys, hover the seek bar for a live thumbnail preview, press <kbd>F</kbd> for full screen — all in a tiny native app (~1.7 MB DMG, ~110 MB RAM while playing 1080p).

![Player](docs/screenshots/02-player-controls.png)

## Features

- **VLC-style keyboard control** — `←` `→` seek 5 s, `⌥←` `⌥→` seek 10 s, `⇧` 1 s, `⌃` 60 s
- **Hold Space = 2× speed**, release to go back (tap = play / pause) — just like YouTube
- **Live thumbnail preview** on the seek bar, updating while you drag
- **Liquid Glass UI** that auto-hides while you watch, plus on-screen feedback (HUD) for every action
- **Full screen** with `F` (and double-click), `Esc` to leave
- Plays **mkv, avi, webm, flv, wmv, ts …** — remuxed on the fly with ffmpeg (no re-encode when possible)
- **Subtitles**: auto-loads a sidecar `.srt` / `.vtt`, embedded tracks, delay control (`G` / `H`)
- **Playlist** — drop several files or a folder, auto-play next, resume where you left off
- **Playback speed** 0.25×–4× (`[` `]`), **frame step** (`,` `.`), **A-B loop** (`L`), **screenshot** (`S`)
- Audio track picker, Picture-in-Picture, always-on-top, media keys & Now Playing, Open Recent
- **Light on resources**: GPU video decoding, nothing redraws while the controls are hidden

## Screenshots

| | |
|---|---|
| ![Empty state](docs/screenshots/01-empty-state.png) **Drop a video or press ⌘O** | ![Thumbnail preview](docs/screenshots/03-seekbar-thumbnail-preview.png) **Live seek-bar preview** |
| ![Playlist](docs/screenshots/04-playlist.png) **Playlist** | ![A-B loop](docs/screenshots/05-loop-a-b.png) **A-B loop markers** |
| ![2x speed](docs/screenshots/06-hold-space-2x.png) **Hold Space → 2×** | ![Seek HUD](docs/screenshots/07-seek-hud.png) **Seek feedback** |
| ![Speed](docs/screenshots/08-playback-speed.png) **Playback speed** | ![Full screen](docs/screenshots/09-fullscreen.png) **Full screen** |

## Install

1. Download **`VideoPlayer-1.0.dmg`** from the [Releases](../../releases) page.
2. Open it and drag **Video Player** into **Applications**.
3. The app is ad-hoc signed, not notarized by Apple. On first launch, **right-click → Open → Open**.
   If macOS still refuses, run once:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/VideoPlayer.app"
   ```
4. *Optional but recommended* — for mkv / avi / webm and friends:
   ```bash
   brew install ffmpeg
   ```

**Requirements:** macOS 26 (Tahoe) or later — the Liquid Glass look needs it. Universal binary (Apple Silicon + Intel).

## Keyboard shortcuts

| Key | Action |
|---|---|
| `Space` (tap) | Play / pause |
| `Space` (hold) | 2× speed while held |
| `←` `→` | Seek ∓5 s (`⌥` 10 s · `⇧` 1 s · `⌃` 60 s) |
| `↑` `↓` / `M` | Volume / mute |
| `F` / `Esc` | Full screen / exit (also double-click) |
| `[` `]` / `\` | Slower / faster / normal speed |
| `,` `.` | Previous / next frame |
| `L` | A-B loop (press: set A → set B → clear) |
| `S` | Screenshot → Pictures + clipboard |
| `C` / `G` `H` | Cycle subtitles / delay −0.1 s +0.1 s |
| `N` `B` | Next / previous in playlist |
| `P` / `I` / `T` | Playlist / Picture-in-Picture / always on top |
| `0`–`9` | Jump to 0 %–90 % |
| `⌘O` / `⌘⇧O` | Open / add to playlist |
| `⌘/` | Show the shortcut list |

## Build from source

Needs only the Xcode Command Line Tools (no full Xcode).

```bash
git clone https://github.com/haidarobot/macos-video-player.git && cd macos-video-player
./build.sh                  # → build/VideoPlayer.app (universal)
./scripts/make_dmg.sh       # → build/VideoPlayer-1.0.dmg
```

## How it stays light

- Video is drawn straight from the hardware decoder by an `AVPlayerLayer` — no SwiftUI in the video path.
- The playback clock lives in its own object, so only the seek bar redraws on each tick — and nothing does while the controls are hidden.
- Seek-bar thumbnails are generated on demand, small (320×180), latest-request-wins, with a capped cache.
- ffmpeg only runs for containers AVFoundation can't open, at low priority, and prefers a lossless remux (`-c copy`); other codecs use the hardware VideoToolbox H.264 encoder.

## Status & limits

- Tested with synthetic 1080p H.264 videos: seeking, hold-to-2×, loop, full screen, playlist, screenshots, subtitles and mkv conversion.
- Implemented but less tested: drag-and-drop, Picture-in-Picture, audio-track switching, bitmap subtitle formats (skipped on conversion).
- Not notarized (no paid Apple developer account), so Gatekeeper shows a warning on first launch.
- Codecs AVFoundation can't decode and ffmpeg must re-encode (VP9, AV1, …) are converted before playback, which takes a moment on long files.

## License

[MIT](LICENSE)

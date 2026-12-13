# Video Player untuk macOS

[🇬🇧 English](README.md) · 🇮🇩 Bahasa Indonesia

Video player ringan ala VLC untuk Mac, dengan tampilan **Liquid Glass** native.
Tahan <kbd>Space</kbd> untuk kecepatan 2×, seek pakai tombol panah, arahkan mouse ke seek bar untuk preview thumbnail langsung, tekan <kbd>F</kbd> untuk fullscreen — semuanya di aplikasi native yang kecil (DMG ~1,7 MB, ~110 MB RAM saat memutar 1080p).

![Player](docs/screenshots/02-player-controls.png)

## Fitur

- **Kontrol keyboard ala VLC** — `←` `→` seek 5 dtk, `⌥←` `⌥→` 10 dtk, `⇧` 1 dtk, `⌃` 60 dtk
- **Tahan Space = 2×**, lepas kembali normal (ketuk = play / pause), seperti YouTube
- **Preview thumbnail langsung** di seek bar, ikut berubah saat digeser
- **UI Liquid Glass** yang menghilang sendiri saat nonton, plus umpan balik di layar (HUD) untuk setiap aksi
- **Fullscreen** dengan `F` (atau double-click), `Esc` untuk keluar
- Memutar **mkv, avi, webm, flv, wmv, ts …** — dikonversi langsung lewat ffmpeg (tanpa re-encode bila bisa)
- **Subtitle**: otomatis memuat `.srt` / `.vtt` dengan nama sama, track bawaan video, atur delay (`G` / `H`)
- **Playlist** — drop beberapa file atau folder, putar otomatis berikutnya, lanjut dari posisi terakhir
- **Kecepatan** 0,25×–4× (`[` `]`), **frame per frame** (`,` `.`), **loop A-B** (`L`), **screenshot** (`S`)
- Pilih audio track, Picture-in-Picture, selalu di atas, media keys & Now Playing, Open Recent
- **Hemat resource**: decode video lewat GPU, tidak ada yang digambar ulang saat kontrol tersembunyi

## Screenshot

| | |
|---|---|
| ![Tampilan awal](docs/screenshots/01-empty-state.png) **Drop video atau tekan ⌘O** | ![Preview thumbnail](docs/screenshots/03-seekbar-thumbnail-preview.png) **Preview seek bar langsung** |
| ![Playlist](docs/screenshots/04-playlist.png) **Playlist** | ![Loop A-B](docs/screenshots/05-loop-a-b.png) **Penanda loop A-B** |
| ![2x](docs/screenshots/06-hold-space-2x.png) **Tahan Space → 2×** | ![HUD seek](docs/screenshots/07-seek-hud.png) **Umpan balik seek** |
| ![Kecepatan](docs/screenshots/08-playback-speed.png) **Kecepatan putar** | ![Fullscreen](docs/screenshots/09-fullscreen.png) **Fullscreen** |

## Instalasi

1. Unduh **`VideoPlayer-1.0.dmg`** dari halaman [Releases](../../releases).
2. Buka, lalu seret **Video Player** ke folder **Applications**.
3. Aplikasi ini hanya ditandatangani ad-hoc, belum di-notarize Apple. Saat pertama dibuka: **klik kanan → Open → Open**.
   Kalau macOS masih menolak, jalankan sekali:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/VideoPlayer.app"
   ```
4. *Opsional tapi disarankan* — untuk mkv / avi / webm dan sejenisnya:
   ```bash
   brew install ffmpeg
   ```

**Syarat:** macOS 26 (Tahoe) atau lebih baru — tampilan Liquid Glass membutuhkannya. Universal binary (Apple Silicon + Intel).

## Shortcut keyboard

| Tombol | Aksi |
|---|---|
| `Space` (ketuk) | Play / pause |
| `Space` (tahan) | 2× selama ditahan |
| `←` `→` | Seek ∓5 dtk (`⌥` 10 · `⇧` 1 · `⌃` 60 dtk) |
| `↑` `↓` / `M` | Volume / mute |
| `F` / `Esc` | Fullscreen / keluar (atau double-click) |
| `[` `]` / `\` | Lebih lambat / cepat / normal |
| `,` `.` | Frame sebelumnya / berikutnya |
| `L` | Loop A-B (tekan: set A → set B → hapus) |
| `S` | Screenshot → Pictures + clipboard |
| `C` / `G` `H` | Ganti subtitle / delay −0,1 dtk +0,1 dtk |
| `N` `B` | Berikutnya / sebelumnya di playlist |
| `P` / `I` / `T` | Playlist / Picture-in-Picture / selalu di atas |
| `0`–`9` | Loncat ke 0 %–90 % |
| `⌘O` / `⌘⇧O` | Buka / tambah ke playlist |
| `⌘/` | Tampilkan daftar shortcut |

## Build dari source

Cukup Xcode Command Line Tools (tanpa Xcode penuh).

```bash
git clone https://github.com/haidarobot/macos-video-player.git && cd macos-video-player
./build.sh                  # → build/VideoPlayer.app (universal)
./scripts/make_dmg.sh       # → build/VideoPlayer-1.0.dmg
```

## Kenapa ringan

- Video digambar langsung dari decoder hardware lewat `AVPlayerLayer` — tanpa SwiftUI di jalur video.
- Waktu putar disimpan di objek terpisah, jadi hanya seek bar yang digambar ulang tiap tick — dan tidak ada sama sekali saat kontrol tersembunyi.
- Thumbnail seek bar dibuat sesuai kebutuhan, kecil (320×180), permintaan terbaru yang menang, cache dibatasi.
- ffmpeg hanya jalan untuk container yang tidak bisa dibuka AVFoundation, dengan prioritas rendah, dan mengutamakan remux tanpa kompresi ulang (`-c copy`); codec lain memakai encoder H.264 hardware VideoToolbox.

## Status & batasan

- Sudah dites dengan video 1080p H.264 sintetis: seek, tahan 2×, loop, fullscreen, playlist, screenshot, subtitle, dan konversi mkv.
- Sudah dikodekan tapi kurang dites: drag & drop, Picture-in-Picture, ganti audio track, subtitle format bitmap (dilewati saat konversi).
- Belum di-notarize (tanpa akun developer Apple berbayar), jadi Gatekeeper menampilkan peringatan saat pertama dibuka.
- Codec yang tidak bisa didecode AVFoundation dan harus di-encode ulang ffmpeg (VP9, AV1, …) dikonversi dulu sebelum diputar, butuh waktu untuk file panjang.

## Lisensi

[MIT](LICENSE)

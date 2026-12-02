<p align="center">
  <img src="docs/icon-1024.png" width="128" alt="Lumigrab icon">
</p>

<h1 align="center">Lumigrab</h1>

<p align="center">
  A native macOS app for downloading video and audio from YouTube — up to 8K, with full HDR support.<br>
  macOS 14+ · Apple Silicon and Intel · SwiftUI · 37 languages
</p>

---

## Features

**Video**
- Video + audio, video only, audio only, or exact formats picked from a table of every available format.
- Up to 8K and 60 fps; AV1, VP9, H.264; MKV, MP4, WebM.
- Each quality gets its own file (`Video [id] [720p H.264].mp4`, `Video [id] [2160p60 HDR10 VP9].mkv`); nothing is overwritten.
- Videos dubbed into several languages: every audio language is listed and can be chosen.

**HDR**
- Detects HDR10, HDR10+, HLG and Dolby Vision; HDR options appear only for videos that have HDR.
- Keeps HDR metadata (BT.2020, 10-bit, mastering display, MaxCLL/MaxFALL).
- Converts to **Apple HDR** (HEVC 10-bit, plays as HDR in QuickTime, Photos and on iPhone) or tone-maps to SDR, with VideoToolbox hardware acceleration.
- Checks the finished file itself and warns if HDR was expected but lost.

**Audio**
- MP3, M4A, AAC, Opus, Vorbis, FLAC, ALAC, WAV, AIFF, AC-3, E-AC-3, WMA, M4R (iPhone ringtone) or the original stream.
- Shows codec, channels (mono … 7.1), Dolby Atmos (only when the codec or metadata says so), language, bitrate and sample rate — before download and for every downloaded file.

**Converter**
- 11 containers: MP4, MKV, MOV, WebM, AVI, M4V, TS, FLV, 3GP, WMV, GIF.
- Video codecs: H.264, H.265/HEVC, AV1, VP9, VP8, H.266/VVC, Apple ProRes (Proxy … 4444), DNxHR, MPEG-4, MPEG-2, MJPEG, WMV — plus matching audio codecs, quality, resolution and hardware acceleration.

**Subtitles**
- Shows whether a video has subtitles and in how many languages; pick one, including automatic captions.
- Embedded as a separate track (switch on/off in the player, also in QuickTime for MP4) or saved as `.srt`.

**Reliable downloading**
- Pause and resume from the same byte; the queue is kept between launches and quitting pauses running downloads.
- When the internet drops, a download waits and continues from the same byte (HTTP Range); servers without resume support are detected and the file is downloaded again safely.
- Every finished file is checked with ffprobe (streams, real last packet, expected length); a damaged file is downloaded again.
- Playlists and channels, cover art, metadata, chapters, SponsorBlock, browser cookies.

**Fast and light**
- Idle: 0 % CPU, about 50 MB of memory.
- Launch: component facts are remembered, so the window is ready immediately.
- A download starts about 0.4 s after clicking — the analysis is reused instead of fetching the page again.

## Requirements

- macOS 14 Sonoma or later, Apple Silicon or Intel.
- Internet connection. On first launch the app downloads its components (~150 MB, ~350 MB on disk) into `~/Library/Application Support/Lumigrab/`.

## Installing a release build

The app is not notarized by Apple, so macOS blocks it on first launch:

1. Move `Lumigrab.app` to **Applications**.
2. Open it, then go to **System Settings → Privacy & Security** and click **Open Anyway**.

Or in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Lumigrab.app
```

## Building from source

Requires Xcode 26 or later (for Swift 5.10 and the Icon Composer icon).

```bash
./scripts/build.sh
```

The result is `build/Lumigrab.app`, a universal app (arm64 + x86_64), ad-hoc signed.

## Project layout

| Path | What it is |
|---|---|
| `Sources/Lumigrab/App.swift` | App entry, menu commands, quit handling |
| `Sources/Lumigrab/AppModel.swift` | App state: tools, analysis, starting downloads |
| `Sources/Lumigrab/Downloads.swift` | Download queue: pause/resume, network loss, integrity check, conversion steps, saved queue |
| `Sources/Lumigrab/YTDLP.swift` | Download engine command lines, error messages, format prediction |
| `Sources/Lumigrab/Encoder.swift` | Converter: containers, codecs, ffmpeg command lines |
| `Sources/Lumigrab/HDR.swift` | HDR probing and Apple HDR / SDR conversion |
| `Sources/Lumigrab/Media.swift` | Audio tracks, file inspection (HDR metadata, channels, Atmos), names |
| `Sources/Lumigrab/Models.swift` | Options, formats and video info |
| `Sources/Lumigrab/Tools.swift` | Finding, checking and installing components |
| `Sources/Lumigrab/Process.swift` | Running external programs |
| `Sources/Lumigrab/Localization.swift` | Interface texts (37 languages) |
| `Sources/Lumigrab/AppIcon.swift` | App icon that follows the system icon style |
| `Sources/Lumigrab/MenuCleaner.swift` | Keeps the menu bar to the app's own menus |
| `Sources/Lumigrab/Views/` | SwiftUI views |
| `Resources/AppIcon.icon` | Icon Composer icon (Default, Dark, Clear, Tinted) |
| `Resources/Localization/` | `<language>.json` text files (`en.json` is the source) |
| `scripts/` | Build, translation check and test scripts |
| `tests/` | Engine, converter and screenshot tests |

## Languages

The app follows the Mac's language; it can be changed in **Settings → App → Language**.
To change a text, edit `Resources/Localization/<code>.json` and run:

```bash
python3 scripts/check_l10n.py
```

It checks that English and Uzbek have every key, that translations keep the same `%@` placeholders, and lists languages that are missing texts (those fall back to English).

## Tests

```bash
./scripts/selftest.sh /tmp/lumigrab-test all "https://www.youtube.com/watch?v=FcEVbVrNIyg"
```

Runs the engine without UI: component check, analysis, MP4 / MP3 / manual downloads, HDR → Apple HDR and HDR → SDR. Other steps: `convert`, `pause <url>`, `net <range-url> <no-range-url> <file>` (network outage against a local test server), `dup`, `media <url>`, `subs [url]`, `inspect <files…>`.

```bash
./scripts/encodetest.sh /tmp/lumigrab-enc <any video file>
```

Encodes test clips (SDR and synthetic HDR10) into every container / codec combination and checks each result with ffprobe and AVFoundation.

```bash
./scripts/snapshot.sh /tmp/lumigrab-shots "https://www.youtube.com/watch?v=FcEVbVrNIyg" uz
```

Renders the main screens offscreen to PNG files.

## Acknowledgements

Lumigrab downloads these open-source components separately on first launch; they are not part of this repository:
[yt-dlp](https://github.com/yt-dlp/yt-dlp) (The Unlicense), [FFmpeg](https://ffmpeg.org) (GPL v3 / LGPL, builds by [Martin Riedl](https://ffmpeg.martin-riedl.de)), [Deno](https://deno.com) (MIT).

## Disclaimer

Only download videos you own or have permission to download, and respect YouTube's Terms of Service and copyright.

## License

Lumigrab is free software under the [GNU General Public License v3.0](LICENSE).

## Author

[kdsaidov](https://t.me/kdsaidov)

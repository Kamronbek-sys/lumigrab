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

**One window**
- Type a name to search YouTube, or paste a link: a video, a playlist, a whole channel, several links at once.
- What is found goes on while it is scrolled, as on YouTube itself, and so does every other list: what is new in the channels (all of them as one list, newest first), a channel's videos, the other videos beside a link, the channels that are found by name and the list below the player. Every page is asked for only when it is needed, and once.
- Suggestions while typing, as on YouTube: words, singers and films with a picture, and channels. Arrow keys, Return and Escape work. Only words are sent, never links; it can be switched off in Settings.
- One click for a device: Computer (best quality), iPhone (1080p MP4), Telegram (720p MP4), Music (MP3), or your own saved settings. The size is shown before the click.
- Everything else is one tab away: quality, HDR, format, conversion, subtitles, an exact stream, a part of the video on a strip of its frames.
- Topics for when there is nothing to search for: news, life, science, sport, music, film, games, each with a dozen parts. They bring videos in any language, not only in the one of the app, the newest on top, and go on to the oldest. News have a part for the country of the app's language.
- The names below a video open its channel: picture, subscribers, follow, go to the channel. A video by two channels shows both.
- Follow channels: their new videos wait on the first page, and can download by themselves while the app is open. When one is added, the channels appear while its name is being typed.
- A library of everything saved: play, share, drag out, or convert for another device.
- Light, dark, or as the Mac is; from 680×600 up, the settings of a video fit without scrolling from 860×700.

**Video**
- Video + audio, video only, audio only, or exact formats picked from a table of every available format.
- Up to 8K and 60 fps; AV1, VP9, H.264; MKV, MP4, WebM.
- Each quality gets its own file (`Video [id] [720p H.264].mp4`, `Video [id] [2160p60 HDR10 VP9].mkv`); nothing is overwritten.
- Only a part of a video: drag two handles, type the times or pick a chapter. Nothing is re-encoded, so HDR stays; the part begins at the nearest clean frame, up to a few seconds early.
- Videos dubbed into several languages are played and downloaded in the language of the Mac; a video that hasn't got it comes in its original one. Another language, or always the original, is one click away and is used for the next dubbed videos too.
- A pasted link is analyzed at once; several links are downloaded one after another with the same settings.
- Drag a finished file from the list into Finder or another app.

**Watching**
- Watch a video before downloading it: the sign on its picture opens the player inside the window; on other pages the video goes on in the corner.
- The quality follows the internet and the size of the picture by itself, up to 4K60 HDR, or stays at the size you choose. Changing it doesn't interrupt the video.
- A video opens with the sound and the subtitles in the Mac's language when it has them: written ones first, then what a machine has heard, then a translation. Another choice, or none, is kept for the next videos until **Automatic** is picked again.
- The names of videos that their makers have translated are shown in the Mac's language in lists, in the panel and in the player. Once a video turns out to have only one sound, it keeps its own name.
- Audio language for dubbed videos (also when YouTube, asked with an account, puts the languages inside the picture), subtitles (also automatic and translated ones), speed, sleep timer, chapters, little pictures and the parts watched most on the time line, the next video of the list.
- A small window of its own over all other apps and on every desktop; the app's window can be closed meanwhile.
- A video goes on from where it was left, also tomorrow, and a line on its picture shows how much has been seen. This stays on the Mac.
- The part to download can be marked while watching: `[` begins it, `]` ends it.
- Hold the picture for double speed; `,` and `.` go picture by picture; the right mouse button repeats the video, saves the picture as PNG or copies the link to the moment.
- Even loudness and clearer voices, worked out on the Mac itself.
- YouTube's keys: Space or K, J and L, arrows, 0–9, M, C, T, F, I, − and =, Shift+N and Shift+P, Shift+< and Shift+>; `?` shows them all. The Mac's media keys work too.
- Downloaded files play in the same player one after another, with their chapters and the subtitles inside or beside them, MKV and WebM too: for that they are put into an MP4 without encoding anything, 1.7 GB in about 3 s, and it is deleted afterwards. Kinds macOS can't show open in another app. Some sites have nothing that can be watched before the download, and the player says so.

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
- Speed limit; one to five downloads at once; any of them can go first or start right away.
- Saved videos open in the player the Mac has for such files, or in Lumigrab's own one; Settings has the choice.
- Notifications: downloaded (with buttons Play and Show in Finder), not downloaded (Try Again), sign-in needed, no internet and back again, the whole list finished, new videos in followed channels. Everything, only problems, or off.
- The Dock icon shows how many videos have come since you last looked, and a line for the progress of the queue.
- Download at night (the queue starts at 2:00), and put the Mac to sleep or quit when everything is done, with a minute to say no.
- The Mac doesn't go to sleep by itself while something is downloading or converting (the screen may still turn off).
- Cover art, metadata, chapters, SponsorBlock.
- Sign in to YouTube inside the app for “confirm you're not a bot”, age-restricted and members-only videos (only YouTube's cookies are kept, in a file nobody else on the Mac can read), or use a browser's cookies. A single video is asked for without the account first, and with it only where YouTube insists: with an account YouTube offers fewer sizes and languages.
- When signed in, the account's subscriptions, new videos, Watch later, liked videos, history, playlists and recommendations are in the app. They are only read; nothing is changed on YouTube. Signing out removes them from this Mac.

**Playlists and channels**
- Tick the videos to download, search the list, or take whole sections of a channel (Videos, Live, Shorts).
- Videos already saved in the chosen quality are marked and left out, so a second run brings only what is new. The same video in another quality still counts as new.

**Fast and light**
- Launch: component facts are remembered, so the window is ready immediately.
- A download starts about 0.4 s after clicking — the analysis is reused instead of fetching the page again.

**Private**
- Lumigrab collects nothing and has no server of its own. It talks to the sites you search and download from, to the places its components come from and, if you switch it on, to SponsorBlock.
- Covers, lists and everything else that came from the internet lie in one folder, which is deleted when the app quits.
- What stays on the Mac: your settings, the queue and the history of downloads, the channels you follow, where you stopped watching, and YouTube's cookies if you signed in.

## Requirements

- macOS 14 Sonoma or later, Apple Silicon or Intel.
- Internet connection. On first launch the app downloads its components (~150 MB, ~350 MB on disk) into `~/Library/Application Support/Lumigrab/`.

## Installing

Download `Lumigrab-<version>.dmg`, open it and run **Install Lumigrab**:

1. The installer opens in the Mac's language (or, when updating, in the language Lumigrab already uses); any of the 37 languages can be picked instead.
2. **Install** copies Lumigrab into Applications (`~/Applications` on accounts that can't write to `/Applications`), replacing an older version only once the new copy is complete. A running Lumigrab is asked to quit first, which pauses its downloads.
3. Lumigrab opens in the chosen language.

The app is not notarized by Apple, so macOS blocks the installer on first launch: open it, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or, before opening the disk image:

```bash
xattr -d com.apple.quarantine ~/Downloads/Lumigrab-*.dmg
```

## Building from source

Requires Xcode 26 or later (for Swift 5.10 and the Icon Composer icon).

```bash
./scripts/build.sh
```

The result is `build/Lumigrab.app`, a universal app (arm64 + x86_64), ad-hoc signed.

`./scripts/build.sh --first-launch` makes a copy for trying out the first launch: it asks for its components every time and deletes them when it quits. They lie in a folder of their own, so the installed app keeps its own. `make_dmg.sh` refuses such a copy.

```bash
./scripts/make_dmg.sh
```

Builds the app, the installer and `dist/Lumigrab-<version>.dmg`. The disk image window (background, icon position) is laid out by Finder, so macOS may ask once whether the terminal may control Finder; without it the disk image still works, in a plain window. `--skip-app` reuses the existing `build/Lumigrab.app`.

## Project layout

| Path | What it is |
|---|---|
| `Sources/Lumigrab/App.swift` | App entry, menu commands, quit handling |
| `Sources/Lumigrab/AppModel.swift` | App state: tools, analysis, starting downloads |
| `Sources/Lumigrab/Downloads.swift` | Download queue: pause/resume, network loss, integrity check, conversion steps, saved queue |
| `Sources/Lumigrab/YTDLP.swift` | Download engine command lines, error messages, format prediction |
| `Sources/Lumigrab/Search.swift`, `YouTubeLine.swift` | Looking for videos and channels: through the engine, and the quicker way with small questions of the app's own |
| `Sources/Lumigrab/Suggestions.swift` | What is offered while words are being typed |
| `Sources/Lumigrab/Topics.swift`, `TopicFeed.swift`, `TopicWords.swift` | Topics in all languages, and the news of a country |
| `Sources/Lumigrab/Channels.swift`, `Makers.swift` | Followed channels and what is new in them; who a video is by |
| `Sources/Lumigrab/Account.swift`, `Subscriptions.swift` | The YouTube sign-in and what the account has of its own |
| `Sources/Lumigrab/Library.swift` | Everything the app has saved |
| `Sources/Lumigrab/Destinations.swift` | One click for a device |
| `Sources/Lumigrab/Notices.swift`, `DockIcon.swift` | Notifications and the number on the Dock icon |
| `Sources/Lumigrab/Traces.swift`, `KeptLists.swift` | The folder for everything temporary, emptied when the app quits |
| `Sources/Lumigrab/Playlist.swift` | Which videos of a playlist to download |
| `Sources/Lumigrab/Clip.swift` | A part of a video: its times and the clean frame it starts at |
| `Sources/Lumigrab/History.swift` | Which video is already saved in which quality |
| `Sources/Lumigrab/KeepAwake.swift` | Keeps the Mac awake during downloads |
| `Sources/Lumigrab/Encoder.swift` | Converter: containers, codecs, ffmpeg command lines |
| `Sources/Lumigrab/HDR.swift` | HDR probing and Apple HDR / SDR conversion |
| `Sources/Lumigrab/Media.swift` | Audio tracks, file inspection (HDR metadata, channels, Atmos), names |
| `Sources/Lumigrab/Watch.swift` | The player: opening, quality, languages, subtitles, keys, the next video |
| `Sources/Lumigrab/Titles.swift` | Names of videos in the language of the Mac |
| `Sources/Lumigrab/LongList.swift` | Lists that go on while they are scrolled, read from the engine page by page |
| `Sources/Lumigrab/Stream.swift` | What can be watched of a video: sizes, languages, subtitles |
| `Sources/Lumigrab/Repack.swift` | MKV and WebM made playable for watching, without encoding |
| `Sources/Lumigrab/Places.swift` | Where each video was left; little pictures, subtitles and order of files |
| `Sources/Lumigrab/Views/SmallWindow.swift` | The player's small window over other apps |
| `Sources/Lumigrab/Sound.swift` | Even loudness and clearer voices, in step with the picture |
| `Sources/Lumigrab/Models.swift` | Options, formats and video info |
| `Sources/Lumigrab/Tools.swift` | Finding, checking and installing components |
| `Sources/Lumigrab/Process.swift` | Running external programs |
| `Sources/Lumigrab/Localization.swift` | Interface texts (37 languages) |
| `Sources/Lumigrab/AppIcon.swift` | App icon that follows the system icon style |
| `Sources/Lumigrab/MenuCleaner.swift` | Keeps the menu bar to the app's own menus |
| `Sources/Lumigrab/Views/` | SwiftUI views |
| `Installer/` | The installer app: language choice, copying into Applications, first launch |
| `Installer/Localization/` | Installer texts (37 languages) |
| `Resources/AppIcon.icon` | Icon Composer icon (Default, Dark, Clear, Tinted) |
| `Resources/engine-plugins/` | What the app adds to its download engine |
| `Resources/Localization/` | `<language>.json` text files (`en.json` is the source) |
| `scripts/` | Build, disk image, background, translation check and test scripts |
| `tests/` | Engine, converter and screenshot tests |

## Languages

The app follows the Mac's language; it can be changed in **Settings → App → Language**.
To change a text, edit `Resources/Localization/<code>.json` and run:

```bash
python3 scripts/check_l10n.py
```

It checks that English and Uzbek have every key, that translations keep the same `%@` placeholders, and lists languages that are missing texts (those fall back to English).
`scripts/make_dmg.sh` runs it with `--release`: then every language must have every text.

## Tests

```bash
./scripts/selftest.sh /tmp/lumigrab-test all "https://www.youtube.com/watch?v=FcEVbVrNIyg"
```

Runs the engine without UI: component check, analysis, MP4 / MP3 / manual downloads, HDR → Apple HDR and HDR → SDR. Other steps: `convert`, `pause <url>`, `net <range-url> <no-range-url> <file>` (network outage against a local test server), `dup`, `media <url>`, `subs [url]`, `inspect <files…>`, `logic` (offline checks of the playlist choice, history, speed limit, parts of videos, links, and the player's lists and subtitles), `new` (device presets, library, channels, order of the queue, night, what happens when all is done), `search` (a real search, a channel, one click for a device), `pages` (a real search, a real channel, the news of two channels and a search for channels that go on when more is asked for), `names` (translated names of 20 real videos), `heard` (a video in two languages downloaded from this Mac: which sound the file got), `cookies` (the sign-in, with made-up cookies: when the account is used and when not), `offers` (suggestions from YouTube, channels), `notices` (what notifications say, the number on the Dock icon), `clip <server> <folder>` (saves parts of videos from a local test server), `peek <url> <language>` (compares the predicted formats with the engine's choice without saving anything), `cookies` (the YouTube sign-in with made-up cookies; a retry uses the browser chosen after the failure), `playlist`, `nested <channel analysis .json>`, `limit <url>`.

```bash
./scripts/encodetest.sh /tmp/lumigrab-enc <any video file>
```

Encodes test clips (SDR with subtitles and chapters, and synthetic HDR10) into every container / codec combination and checks each result with ffprobe and AVFoundation.

```bash
./scripts/clicktest.sh
```

Clicks through the app's real window, outside the screen: the sidebar, choosing and ticking videos with Shift and Command, the small panels of the settings, typed times and pasted links; and checks that pages fit without scrolling and never push the window wider. Groups: `list`, `videos`, `fit`, `settings`, `paste`, `offers` (the suggestions below the search field), `channel` (the window where a channel is added), `endless` (searches and channels that go on while they are scrolled, with `tests/fakeengine.py` in place of the engine), `titles` (names in the language of the Mac), `news` (what is new in several channels, down to their first videos), `links`, `topics`, `makers`, `account`, `about`, `others` (the videos beside a link, the channels found by name), and with a video given `player`, `extras`, `stopped`, `first` and `online` (the player).

Two groups can run in any language, to see that its words fit: `fit`, and `words` (no word of the app is cut or pressed too small):

```bash
CLICK_LANG=de build/lumigrab-clicktest words
```

```bash
# A small video site on this Mac for the player's tests; it runs until it is stopped, in a terminal of its own
./scripts/teststream.py <folder>
./scripts/watchtest.sh <folder>
```

Plays real videos off the screen and without a sound: how fast they begin, automatic and chosen quality, languages (`mac`: the ones a video opens with, `mixed`: inside the picture), subtitles, the worked-on sound against the picture.

```bash
./scripts/snapshot.sh /tmp/lumigrab-shots "https://www.youtube.com/watch?v=FcEVbVrNIyg" uz
```

Renders the main screens offscreen to PNG files. With a playlist or channel link it renders the screens where its videos are chosen.

```bash
./scripts/installer_snapshot.sh /tmp/lumigrab-installer uz ru ar
```

Renders the installer's screens in the given languages.

```bash
./scripts/installertest.sh
```

Checks the installer in a temporary folder and in a window nobody sees: copying, replacing an older version, the chosen language, every step. Nothing is installed.

```bash
bash scripts/setuptest.sh [out-dir]
```

The first launch, with a home folder of its own and a small site on this Mac that breaks off in the middle of a file: the download goes on from there, a component that fails does not hold up the others, and the window fits at its smallest in all 37 languages.

```bash
./scripts/showcase.sh dist/screenshots ru
```

Feature screenshots for release pages: real videos analysed by the app (HDR, a dubbed video with many audio languages, subtitles, music) with a queue of downloads in different stages. `pages` shows every page of the app once; the finished downloads and the library are the files in a folder:

```bash
SHOW_FOLDER=<folder with files saved by Lumigrab> ./scripts/showcase.sh dist/screenshots ru pages
```

## Acknowledgements

Lumigrab downloads these open-source components separately on first launch; they are not part of this repository:
[yt-dlp](https://github.com/yt-dlp/yt-dlp) (The Unlicense), [FFmpeg](https://ffmpeg.org) (GPL v3 / LGPL, builds by [Martin Riedl](https://ffmpeg.martin-riedl.de)), [Deno](https://deno.com) (MIT).

## Disclaimer

Only download videos you own or have permission to download, and respect YouTube's Terms of Service and copyright.

## License

Lumigrab is free software under the [GNU General Public License v3.0](LICENSE).

## Author

[kdsaidov](https://t.me/kdsaidov)

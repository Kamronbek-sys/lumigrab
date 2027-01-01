#!/bin/bash
# Encodes test clips into every output format / codec and checks the results.
# Usage: scripts/encodetest.sh <work-dir> <any video with audio> [name filter]
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="${1:?work dir}"; SRCVID="${2:?source video}"; FILTER="${3:-}"
BIN="$HOME/Library/Application Support/Lumigrab/bin"
mkdir -p build "$WORK/media"
SRC=Sources/Lumigrab
swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos14.0 \
  $SRC/Process.swift $SRC/Tools.swift $SRC/Models.swift $SRC/Clip.swift $SRC/YTDLP.swift $SRC/HDR.swift $SRC/Encoder.swift $SRC/Media.swift \
  $SRC/Downloads.swift $SRC/KeepAwake.swift $SRC/Playlist.swift $SRC/History.swift $SRC/Account.swift $SRC/Search.swift $SRC/LongList.swift $SRC/YouTubeLine.swift $SRC/KeptLists.swift $SRC/Traces.swift $SRC/Makers.swift $SRC/Topics.swift $SRC/TopicWords.swift $SRC/TopicFeed.swift $SRC/Subscriptions.swift $SRC/Titles.swift $SRC/Channels.swift $SRC/Destinations.swift $SRC/Library.swift $SRC/Suggestions.swift $SRC/Notices.swift $SRC/Sound.swift $SRC/Stream.swift $SRC/Repack.swift $SRC/Places.swift $SRC/Watch.swift $SRC/AppModel.swift $SRC/Localization.swift tests/EncodeTest.swift -o build/lumigrab-encodetest
# 5-second SDR clip with subtitles and two chapters, a synthetic HDR10 clip with the same (and stereo audio), and an audio file.
printf '1\n00:00:01,000 --> 00:00:02,000\nHello\n' > "$WORK/media/words.srt"
printf ';FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1\nSTART=0\nEND=2\ntitle=One\n[CHAPTER]\nTIMEBASE=1/1\nSTART=2\nEND=5\ntitle=Two\n' > "$WORK/media/parts.txt"
"$BIN/ffmpeg" -v error -y -i "$SRCVID" -i "$WORK/media/words.srt" -i "$WORK/media/parts.txt" -map 0:v:0 -map 0:a:0 -map 1 -map_chapters 2 -t 5 -c copy "$WORK/media/sdr.mkv"
"$BIN/ffmpeg" -v error -y -f lavfi -i testsrc2=size=640x360:rate=30 -f lavfi -i sine=frequency=440:sample_rate=48000 \
  -i "$WORK/media/words.srt" -i "$WORK/media/parts.txt" -map 0:v -map 1:a -map 2 -map_chapters 3 \
  -t 3 -vf format=yuv420p10le -c:v libx265 -preset ultrafast \
  -x265-params "colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:log-level=error" \
  -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -c:a aac -ac 2 "$WORK/media/hdr.mkv"
"$BIN/ffmpeg" -v error -y -i "$SRCVID" -t 5 -vn -c:a libopus "$WORK/media/audio.opus"
exec build/lumigrab-encodetest "$WORK/media/sdr.mkv" "$WORK/media/hdr.mkv" "$WORK/media/audio.opus" "$WORK/out" $FILTER

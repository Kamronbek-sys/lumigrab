#!/bin/bash
# Compiles the engine (no UI) with tests/SelfTest.swift and runs it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
SRC=Sources/Lumigrab
swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos14.0 \
  $SRC/Process.swift $SRC/Tools.swift $SRC/Models.swift $SRC/Clip.swift $SRC/YTDLP.swift $SRC/HDR.swift \
  $SRC/Encoder.swift $SRC/Media.swift $SRC/Downloads.swift $SRC/KeepAwake.swift $SRC/Playlist.swift $SRC/History.swift $SRC/Account.swift $SRC/Search.swift $SRC/LongList.swift $SRC/YouTubeLine.swift $SRC/KeptLists.swift $SRC/Traces.swift $SRC/Makers.swift $SRC/Topics.swift $SRC/TopicWords.swift $SRC/TopicFeed.swift $SRC/Subscriptions.swift $SRC/Titles.swift $SRC/Channels.swift $SRC/Destinations.swift $SRC/Library.swift $SRC/Suggestions.swift $SRC/Notices.swift $SRC/Sound.swift $SRC/Stream.swift $SRC/Repack.swift $SRC/Places.swift $SRC/Watch.swift $SRC/AppModel.swift $SRC/Localization.swift tests/SelfTest.swift -o build/lumigrab-selftest
exec build/lumigrab-selftest "$@"

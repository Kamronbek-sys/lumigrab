#!/bin/bash
# Clicks through the app's window outside the screen: the sidebar, choosing and ticking videos, the small panels
# of the settings, typed times, pasted links, and that pages fit without scrolling (no screen access needed).
# Usage: scripts/clicktest.sh
# The player too: scripts/teststream.py <folder> in another terminal (videos from this Mac, nobody's site is asked), then
# WATCH_FILE=<an mp4 of 20 s with sound> WATCH_FOLDER=<folder> scripts/clicktest.sh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
ls Sources/Lumigrab/*.swift Sources/Lumigrab/Views/*.swift | grep -v '/App.swift$' > build/clicktest-sources.txt
echo tests/ClickTest.swift >> build/clicktest-sources.txt
tr '\n' '\0' < build/clicktest-sources.txt | xargs -0 swiftc -Onone -j 6 -parse-as-library -swift-version 5 \
  -target arm64-apple-macos14.0 -o build/lumigrab-clicktest
# macOS loses a made-up click now and then (2 of 720 on a plain button in an empty window),
# so a failed group is repeated once; a real mistake fails both times.
result=0
for group in list videos fit settings paste offers channel endless links titles news topics makers account about others ${WATCH_FILE:+player extras stopped} ${WATCH_FOLDER:+first online}; do
  build/lumigrab-clicktest $group || { echo "==> $group once more…"; build/lumigrab-clicktest $group || result=1; }
done
exit $result

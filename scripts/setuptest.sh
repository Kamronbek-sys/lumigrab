#!/bin/bash
# The first launch with a home folder of its own and a small site on this Mac that breaks off in the middle of a file.
# Nothing is downloaded from the internet and the user's own components are not touched.
# Usage: scripts/setuptest.sh [out-dir]   (the pictures of the window go there)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:-$(mktemp -d)}; mkdir -p build "$OUT/home" "$OUT/site/yt-dlp_macos.dist"; OUT=$(cd "$OUT" && pwd -P)
ls Sources/Lumigrab/*.swift Sources/Lumigrab/Views/*.swift | grep -v '/App.swift$' > build/setuptest-sources.txt
echo tests/SetupTest.swift >> build/setuptest-sources.txt
tr '\n' '\0' < build/setuptest-sources.txt | xargs -0 swiftc -Onone -j 6 -parse-as-library -swift-version 5 \
  -target arm64-apple-macos14.0 -o build/lumigrab-setuptest
printf '#!/bin/sh\necho 1\n' > "$OUT/site/yt-dlp_macos.dist/yt-dlp_macos"; cp "$OUT/site/yt-dlp_macos.dist/yt-dlp_macos" "$OUT/site/deno"
chmod +x "$OUT/site/deno" "$OUT/site/yt-dlp_macos.dist/yt-dlp_macos"
head -c 12000000 /dev/urandom > "$OUT/site/yt-dlp_macos.dist/library"
(cd "$OUT/site" && ditto -c -k --keepParent yt-dlp_macos.dist engine.zip && ditto -c -k --keepParent deno deno.zip)
PORT=$((20000 + RANDOM % 20000))
python3 -I tests/flakysite.py $PORT "$OUT/site" > "$OUT/site.log" 2>/dev/null & SITE=$!
trap 'kill $SITE 2>/dev/null || true' EXIT
for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$PORT/none" && break; sleep 0.1; done
CFFIXED_USER_HOME="$OUT/home" build/lumigrab-setuptest "$OUT" "http://127.0.0.1:$PORT"

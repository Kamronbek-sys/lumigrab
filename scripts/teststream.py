#!/usr/bin/env python3
"""A small video site on this Mac for testing the player: nobody else's server is asked for anything.

Usage: scripts/teststream.py <folder> [port]
Makes videos of coloured bars and tones (once), writes film.mp4, bunny.json, dubbed.json, hdr.json and mixed.json in the shape of
"yt-dlp -J", and serves them on 127.0.0.1 until it is stopped. dubbed has 12 languages, subtitles, chapters and little
pictures; mixed is dubbed with the sound inside the pictures, one stream for each size and language, as YouTube answers
when it is asked with an account; hdr is HLG; bunny is short and plain. Needs ffmpeg (the app's own or one in the PATH).
"""
import base64, http.server, json, math, os, re, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

folder = os.path.abspath(sys.argv[1])
port = int(sys.argv[2]) if len(sys.argv) > 2 else 8791
own = os.path.expanduser("~/Library/Application Support/Lumigrab/bin/ffmpeg")
ffmpeg = own if os.path.exists(own) else shutil.which("ffmpeg")
base = f"http://127.0.0.1:{port}"
SIZES = {144: ("256x144", 30, 120), 360: ("640x360", 30, 500), 480: ("854x480", 30, 900), 720: ("1280x720", 60, 2000), 1080: ("1920x1080", 60, 3500)}
LARGE = {1440: ("2560x1440", 60, 6000)}  # only hdr has it: it is what a very wide window is for
LANGS = ["en", "ar", "de", "es", "fr", "hi", "id", "it", "ja", "pl", "pt", "ru"]
NAMES = dict(zip(LANGS, "English Arabic German Spanish French Hindi Indonesian Italian Japanese Polish Portuguese Russian".split()))
VIDEOS = {"dubbed": (420, LANGS, False), "bunny": (120, ["en"], False), "hdr": (150, ["en"], True)}
MIXED = (["en", "de", "ru"], [360, 720])
BIT = 30  # seconds that are really encoded; the rest repeats them


def run(*args):
    r = subprocess.run([ffmpeg, "-v", "error", "-nostdin", "-y", *map(str, args)], capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stderr[-800:])


def picture(name, size, seconds, hdr):
    to = f"{folder}/{name}/v{size}"
    if os.path.exists(f"{to}/list.m3u8"):
        return
    os.makedirs(to, exist_ok=True)
    wh, fps, kbit = {**SIZES, **LARGE}[size]
    codec = ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p"]
    if hdr:
        codec = ["-c:v", "libx265", "-preset", "ultrafast", "-pix_fmt", "yuv420p10le", "-tag:v", "hvc1",
                 "-x265-params", "log-level=error:colorprim=bt2020:transfer=arib-std-b67:colormatrix=bt2020nc:repeat-headers=0:open-gop=0"]
    run("-f", "lavfi", "-i", f"testsrc2=size={wh}:rate={fps}:duration={BIT}", *codec, "-b:v", f"{kbit}k", "-maxrate", f"{kbit}k", "-bufsize", f"{kbit}k",
        "-g", fps * 2, "-keyint_min", fps * 2, "-sc_threshold", 0, f"{to}/bit.mp4")
    run("-stream_loop", math.ceil(seconds / BIT) - 1, "-i", f"{to}/bit.mp4", "-t", seconds, "-c", "copy", *(["-tag:v", "hvc1"] if hdr else []),
        "-f", "hls", "-hls_time", 4, "-hls_playlist_type", "vod", "-hls_segment_type", "fmp4", "-hls_flags", "single_file", "-hls_segment_filename", f"{to}/v.mp4", f"{to}/list.m3u8")


def sound(name, n, lang, seconds):
    to = f"{folder}/{name}/a-{lang}"
    if os.path.exists(f"{to}/list.m3u8"):
        return
    os.makedirs(to, exist_ok=True)
    # Every language is a tone of its own, with a beep each second.
    run("-f", "lavfi", "-i", f"sine=frequency={220 + n * 55}:beep_factor=4:sample_rate=44100:duration={seconds}", "-ac", 2, "-c:a", "aac", "-b:a", "96k",
        "-movflags", "+frag_keyframe+empty_moov+default_base_moof+global_sidx", "-frag_duration", 10_000_000, f"{to}/sound.m4a")
    run("-i", f"{to}/sound.m4a", "-c", "copy", "-f", "hls", "-hls_time", 4, "-hls_playlist_type", "vod", "-hls_segment_type", "fmp4", "-hls_flags", "single_file",
        "-hls_segment_filename", f"{to}/a.mp4", f"{to}/list.m3u8")


def together(size, lang):
    """The picture and one sound of dubbed in one stream."""
    to = f"{folder}/mixed/{lang}-{size}"
    if os.path.exists(f"{to}/list.m3u8"):
        return
    os.makedirs(to, exist_ok=True)
    run("-i", f"{folder}/dubbed/v{size}/v.mp4", "-i", f"{folder}/dubbed/a-{lang}/sound.m4a", "-map", "0:v", "-map", "1:a", "-c", "copy",
        "-f", "hls", "-hls_time", 4, "-hls_playlist_type", "vod", "-hls_segment_filename", f"{to}/%03d.ts", f"{to}/list.m3u8")


def describe_mixed():
    langs, sizes = MIXED
    info = json.load(open(f"{folder}/dubbed.json"))
    master = ["#EXTM3U", "#EXT-X-INDEPENDENT-SEGMENTS"]
    for s in sizes:
        wh, fps, kbit = SIZES[s]
        # First without a language, then with each of them; the marks are YouTube's own.
        for l in ["", *sorted(langs)]:
            kind = "original" if l == "en" else "dubbed"
            mark = base64.urlsafe_b64encode(b"\n\x05acont\x12" + kind.encode() + b"\n\x04lang\x12" + l.encode()).decode().rstrip("=")
            own = f'YT-EXT-XTAGS="{mark}",YT-EXT-AUDIO-CONTENT-ID="{l}.{4 if l == "en" else 3}",' if l else ""
            master += [f'#EXT-X-STREAM-INF:BANDWIDTH={(kbit + 110) * 1100},CODECS="mp4a.40.2,avc1.64002A",RESOLUTION={wh},FRAME-RATE={fps},{own}VIDEO-RANGE=SDR,CLOSED-CAPTIONS=NONE',
                       f"{l or 'en'}-{s}/list.m3u8"]
    open(f"{folder}/mixed/hls_variant.m3u8", "w").write("\n".join(master) + "\n")
    here = f"{base}/mixed"
    info["id"], info["title"], info["webpage_url"] = "mixed", "Film mixed", f"{here}/"
    info["formats"] = [f for f in info["formats"] if not f["protocol"].startswith("m3u8")] + [
        {"format_id": f"{s}-{l}", "protocol": "m3u8_native", "ext": "mp4", "vcodec": "avc1.64002A", "acodec": "mp4a.40.2", "language": l, "width": int(SIZES[s][0].split("x")[0]), "height": s,
         "fps": SIZES[s][1], "tbr": SIZES[s][2], "url": f"{here}/{l}-{s}/list.m3u8", "manifest_url": f"{here}/hls_variant.m3u8", "dynamic_range": "SDR"} for s in sizes for l in langs]
    json.dump(info, open(f"{folder}/mixed.json", "w"))


def words(name, lang, seconds, note=""):
    def at(s): return "%02d:%02d:%02d,000" % (s // 3600, s // 60 % 60, s % 60)
    with open(f"{folder}/{name}/{lang}{note}.srt", "w", encoding="utf8") as f:
        for i, s in enumerate(range(0, seconds - 4, 5)):
            f.write(f"{i + 1}\n{at(s)} --> {at(s + 4)}\n{NAMES.get(lang, lang)}{note} {s}\n\n")
    return [{"ext": "srt", "url": f"{base}/{name}/{lang}{note}.srt"}]


def describe(name, seconds, langs, hdr):
    here = f"{base}/{name}"
    master = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-INDEPENDENT-SEGMENTS"]
    for i, l in enumerate(langs):
        title = NAMES[l] + (", original" if i == 0 and len(langs) > 1 else "")
        master.append(f'#EXT-X-MEDIA:URI="a-{l}/list.m3u8",TYPE=AUDIO,GROUP-ID="a",NAME="{title}",DEFAULT={"YES" if i == 0 else "NO"},AUTOSELECT=YES,LANGUAGE="{l}"')
    formats = []
    for size, (wh, fps, kbit) in {**SIZES, **(LARGE if hdr else {})}.items():
        codec, kind = (f"hvc1.2.4.L{150 if size in LARGE else 123}.B0", "HLG") if hdr else ("avc1.64002A", "SDR")
        master += [f'#EXT-X-STREAM-INF:BANDWIDTH={(kbit + 110) * 1100},CODECS="{codec},mp4a.40.2",RESOLUTION={wh},FRAME-RATE={fps},VIDEO-RANGE={kind},AUDIO="a"', f"v{size}/list.m3u8"]
        formats.append({"format_id": str(size), "protocol": "m3u8_native", "ext": "mp4", "vcodec": codec, "acodec": "none", "width": int(wh.split("x")[0]), "height": size, "fps": fps,
                        "tbr": kbit, "url": f"{here}/v{size}/list.m3u8", "manifest_url": f"{here}/hls_variant.m3u8", "dynamic_range": "HLG" if hdr else "SDR"})
    open(f"{folder}/{name}/hls_variant.m3u8", "w").write("\n".join(master) + "\n")
    for i, l in enumerate(langs):
        formats.append({"format_id": f"140-{i}", "protocol": "https", "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "audio_channels": 2, "container": "m4a_dash", "tbr": 96,
                        "language": l, "language_preference": 10 if i == 0 else -1, "url": f"{here}/a-{l}/sound.m4a"})
    sheet = f"{folder}/{name}/sheet.jpg"
    if not os.path.exists(sheet):
        run("-i", f"{folder}/{name}/v360/bit.mp4", "-vf", "fps=25/30,scale=160:90,tile=5x5", "-frames:v", 1, sheet)
    formats.append({"format_id": "sb0", "format_note": "storyboard", "ext": "mhtml", "protocol": "mhtml", "vcodec": "none", "acodec": "none", "width": 160, "height": 90, "fps": 25 / seconds,
                    "rows": 5, "columns": 5, "url": f"{here}/sheet.jpg", "fragments": [{"url": f"{here}/sheet.jpg", "duration": seconds}]})
    info = {"_type": "video", "id": name, "title": f"Film {name}", "uploader": "Somebody", "duration": seconds, "extractor_key": "Youtube", "extractor": "youtube", "language": "en",
            "webpage_url": f"{here}/", "formats": formats,
            "heatmap": [{"start_time": seconds * i / 100, "end_time": seconds * (i + 1) / 100, "value": round(0.15 + 0.85 * math.exp(-((i - 38) / 9) ** 2) + 0.4 * math.exp(-((i - 74) / 5) ** 2), 3)} for i in range(100)]}
    if len(langs) > 1:
        info["chapters"] = [{"start_time": seconds * i / 6, "end_time": seconds * (i + 1) / 6, "title": f"Chapter {i + 1}"} for i in range(6)]
        info["subtitles"] = {l: words(name, l, seconds) for l in ["en", "ru", "de", "es", "fr", "ja"]}
        info["automatic_captions"] = {"en-orig": words(name, "en", seconds, " heard"), **{l: words(name, l, seconds, " translated") for l in ["uz", "tr", "it", "pl"]}}
    json.dump(info, open(f"{folder}/{name}.json", "w"))


class Site(http.server.SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def __init__(self, *a): super().__init__(*a, directory=folder)
    def log_message(self, *a): pass

    def do_GET(self):
        path = self.translate_path(self.path.split("?")[0])
        if not os.path.isfile(path):
            return self.send_error(404)
        size, part = os.path.getsize(path), re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range") or "")
        a, b = (int(part[1]), min(int(part[2] or size - 1), size - 1)) if part else (0, size - 1)
        self.send_response(206 if part else 200)
        kinds = {".m3u8": "application/vnd.apple.mpegurl", ".mp4": "video/mp4", ".ts": "video/mp2t", ".m4a": "audio/mp4", ".jpg": "image/jpeg", ".json": "application/json", ".srt": "text/plain"}
        self.send_header("Content-Type", kinds.get(os.path.splitext(path)[1], "application/octet-stream"))
        self.send_header("Accept-Ranges", "bytes")
        if part:
            self.send_header("Content-Range", f"bytes {a}-{b}/{size}")
        self.send_header("Content-Length", str(b - a + 1))
        self.end_headers()
        try:
            with open(path, "rb") as f:
                f.seek(a)
                left = b - a + 1
                while left > 0:
                    bit = f.read(min(left, 1 << 18))
                    self.wfile.write(bit)
                    left -= len(bit)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True


if not ffmpeg:
    sys.exit("ffmpeg is missing")
with ThreadPoolExecutor(3) as pool:
    jobs = [pool.submit(picture, n, s, t, h) for n, (t, _, h) in VIDEOS.items() for s in [*SIZES, *(LARGE if h else [])]]
    jobs += [pool.submit(sound, n, i, l, t) for n, (t, langs, _) in VIDEOS.items() for i, l in enumerate(langs)]
    for j in jobs:
        j.result()
for n, (t, langs, h) in VIDEOS.items():
    describe(n, t, langs, h)
with ThreadPoolExecutor(3) as pool:
    list(pool.map(lambda x: together(*x), [(s, l) for s in MIXED[1] for l in MIXED[0]]))
describe_mixed()
if not os.path.exists(f"{folder}/film.mp4"):  # 20 seconds: the clicks on the player count on it
    run("-i", f"{folder}/bunny/v720/v.mp4", "-i", f"{folder}/bunny/a-en/sound.m4a", "-map", "0:v", "-map", "1:a", "-t", 20, "-c", "copy", f"{folder}/film.mp4")
print(f"ready: WATCH_FOLDER={folder}", flush=True)
if port:
    http.server.ThreadingHTTPServer(("127.0.0.1", port), Site).serve_forever()

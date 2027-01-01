#!/usr/bin/env python3
"""Stands in for the engine in the click test: lists of made-up videos, 20 in a page, as YouTube sends them.

What is searched for decides what happens: "many 130" has 130 videos, "broken 45" breaks off behind 45 of them,
".../dated/3/50" is a channel with 50 videos, one every third day, whose dates are as rough as YouTube's.
Pages of a YouTube account want cookies. Without them, or with a file "expired" beside this one, they are what YouTube really
sends to somebody it doesn't know: nothing at all, or that there is no such list.
A topic is searched for in many languages by one engine, page after page. Each language has 70 videos, 5 of today and the last ones years old,
in the order YouTube gives them: any. With a file "onebad" beside this one a language can't be read, with "allbad" none of them.
Every page that is asked for is written down in pages.txt beside this file, every question in asked.txt. Nobody's site is asked for anything.
"""
import json, os, re, sys, time, zlib
from urllib.parse import parse_qs, urlparse

here = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[1:]
what = args[-1]
if "--playlist-items" in args:
    first, last = (int(n) for n in args[args.index("--playlist-items") + 1].split(":"))
    days = {"EgQIAhAB": 1, "EgQIAxAB": 7.5, "EgQIBBAB": 31.5, "EgQIBRAB": 366}
    status = 0
    for page in args[args.index("--") + 1:]:
        with open(os.path.join(here, "asked.txt"), "a") as f:
            f.write(("cookies " if "--cookies" in args else "nothing ") + f"{first} {page}\n")
        q = parse_qs(urlparse(page).query)
        words, mark = q["search_query"][0], q["sp"][0]
        if os.path.exists(os.path.join(here, "allbad")) or os.path.exists(os.path.join(here, "onebad")) and words.startswith("space"):
            print("ERROR: [youtube:search_url] Unable to download API page: HTTP Error 503: Service Unavailable", file=sys.stderr)
            status = 1
            continue
        age = lambda n: n * 4 / 24 if n <= 5 else n - 5 if n <= 12 else n if n <= 30 else (n - 29) * 17 if n <= 50 else (n - 49) * 366
        found = sorted((n for n in range(1, 71) if age(n) < days.get(mark, 1e9)), key=lambda n: n * 37 % 71)
        for place, n in list(enumerate(found, 1))[first - 1:last]:
            # One video is found in every language.
            id = "tshared0005" if n == 5 else f"t{zlib.crc32(words.encode()) % 1000000:06d}{n:04d}"
            print(json.dumps({"_type": "url", "id": id, "ie_key": "Youtube", "url": "https://www.youtube.com/watch?v=" + id, "title": f"{words} {n}", "channel": "Somebody",
                              "duration": 60 + n, "timestamp": int(time.time() - age(n) * 86400) - 60, "playlist": words, "playlist_index": place}), flush=True)
        time.sleep(0.15)
    sys.exit(status)
with open(os.path.join(here, "asked.txt"), "a") as f:
    f.write(("cookies " if "--cookies" in args else "nothing ") + what + "\n")
query = parse_qs(urlparse(what).query) if "/results?" in what else {}
people = query.get("sp") == ["EgIQAg=="]
if query:
    what = query["search_query"][0]
own = {"/feed/subscriptions": 50, "/feed/channels": 30, "/feed/recommended": 30, "/feed/history": 25, "/feed/playlists": 26, "list=WL": 22, "list=LL": 5}
account = next((k for k in own if k in what), None)
if account and ("--cookies" not in args or os.path.exists(os.path.join(here, "expired"))):
    sys.exit(f"ERROR: [youtube:tab] {account[5:]}: YouTube said: The playlist does not exist." if account.startswith("list=") else 0)
a_list = "-j" in args or "--playlist-end" in args
if not a_list:   # one video: a name is enough
    one = {"id": "one", "title": "One", "webpage_url": what, "extractor_key": "Fake", "duration": 60, "formats": []}
    if "youtube.com/watch" in what:
        one.update(id=what[-11:], extractor_key="Youtube", extractor="youtube", channel="Fake", channel_url="https://www.youtube.com/channel/UCfake50")
    print(json.dumps(one))
    sys.exit()

numbers = [int(n) for n in re.findall(r"\d+", what.split(":")[-1])]
count = own[account] if account else numbers[-1] if numbers else 0
step = numbers[-2] if "dated" in what else 0
start = 0 if (what.endswith("/1/70") or account == "/feed/subscriptions") and os.path.exists(os.path.join(here, "new")) else 1
youtube = "youtube.com" in what
today = int(time.time()) // 86400 * 86400


def entry(n):
    if account == "/feed/playlists":
        return {"_type": "url", "id": f"PL{n}", "ie_key": "YoutubeTab", "url": f"https://www.youtube.com/playlist?list=PL{n}", "title": f"List {n}"}
    if people or account == "/feed/channels":
        return {"_type": "url", "id": f"p{n}", "ie_key": "YoutubeTab", "url": f"https://www.youtube.com/channel/UCperson{n}", "title": f"Person {n}",
                "channel_url": f"https://www.youtube.com/channel/UCperson{n}", "channel_follower_count": n * 1000}
    e = {"_type": "url", "id": f"v{count}-{n}", "ie_key": "Fake", "url": f"https://example.com/{count}/{n}", "title": f"Video {n}", "channel": "Somebody",
         "duration": 60 + n, "description": "x" * 1500}
    if step:
        days = n * step
        e.update(id=f"{step}-{count}-{n}", url=f"{what}/{n}", timestamp=today - (days if days < 30 else days // 30 * 30) * 86400)
    if youtube:
        e.update(id=f"vid{n:08d}", ie_key="Youtube", url=f"https://www.youtube.com/watch?v=vid{n:08d}")
    if account == "/feed/subscriptions":
        e.update(id=f"sub{n:08d}", url=f"https://www.youtube.com/watch?v=sub{n:08d}", channel=f"Person {n % 5}", channel_url=f"https://www.youtube.com/channel/UCperson{n % 5}")
        if n % 10 == 7:   # a short: neither a date nor a channel
            e.update(url=f"https://www.youtube.com/shorts/sub{n:08d}", channel=None, channel_url=None)
        else:
            e["timestamp"] = today - n // 4 * 86400
    return e


if "-J" in args:   # the beginning of a list, in one piece
    last = int(args[args.index("--playlist-end") + 1])
    print(json.dumps({"_type": "playlist", "id": "list", "title": "List", "channel": "Somebody", "channel_url": what.removesuffix("/videos"),
                      "entries": [entry(n) for n in range(start, count + 1)][:last]}))
    sys.exit()

first = int(args[args.index("--playlist-start") + 1])
broken = "broken" in what and not os.path.exists(os.path.join(here, "whole"))
for place, n in enumerate(range(start, count + 1), 1):
    if place % 20 == 1:
        with open(os.path.join(here, "pages.txt"), "a") as f:
            f.write(f"{os.getpid()} {place // 20 + 1} {what.replace(' ', '_')}\n")
        time.sleep(0.15)
    if place >= first:
        print(json.dumps(entry(n)), flush=True)
if broken:
    sys.exit("ERROR: [youtube:search] Unable to download API page: HTTP Error 503: Service Unavailable")

#!/usr/bin/env python3
"""Checks the texts of the app and of the installer: every text asked for with L(…) exists in English and Uzbek,
translations keep the placeholders and the format codes, nothing is empty, nothing is left over.
Other languages may be incomplete during development (English is shown instead); with --release they may not."""
import glob, json, os, re, sys
os.chdir(os.path.join(os.path.dirname(__file__), ".."))
release = "--release" in sys.argv
# Not asked for in the code: the Mac shows them itself (scripts/build.sh and scripts/make_dmg.sh).
ELSEWHERE = {"perm.downloads", "ins.bundleName"}


def asked(paths):
    """Every text inside the parentheses of L(…), also in L(a ? "one" : "two")."""
    keys = set()
    for path in paths:
        code = open(path).read()
        for m in re.finditer(r"\bL\(", code):
            depth, i = 1, m.end()
            while depth and i < len(code):
                if code[i] == '"':
                    end = i + 1
                    while code[end] != '"': end += 2 if code[end] == "\\" else 1
                    if re.fullmatch(r"[A-Za-z][A-Za-z0-9_.]*", code[i + 1:end]) and depth == 1: keys.add(code[i + 1:end])
                    i = end
                depth += {"(": 1, ")": -1}.get(code[i], 0)
                # Only the key itself; what comes after the first comma are values.
                if depth == 1 and code[i] == ",": break
                i += 1
    return keys


def check(name, folder, paths, required):
    en = json.load(open(f"{folder}/en.json"))
    used = asked(paths)
    # L("topic." + id): every text that begins like this is used, and there has to be one.
    begun = {k for k in used if k.endswith(".")}
    used = (used - begun) | {next((k for k in en if k.startswith(b)), b) for b in begun}
    used |= {k for k in en if k.startswith(tuple(begun) or ("\0",))} | (ELSEWHERE & en.keys())
    marks = lambda s: sorted(re.findall(r"%(?:\d+\$)?@", s))
    ok, partial = True, []
    if used - en.keys(): ok = False; print(f"{name}: not in en.json", sorted(used - en.keys()))
    if en.keys() - used: ok = ok and not release; print(f"{name}: unused", sorted(en.keys() - used))
    files = sorted(glob.glob(f"{folder}/*.json"))
    for f in files:
        code = os.path.basename(f)[:-5]
        if code == "en": continue
        d = json.load(open(f))
        miss, extra = en.keys() - d.keys(), d.keys() - en.keys()
        bad = [k for k in en if k in d and [m[-1] for m in marks(en[k])] != [m[-1] for m in marks(d[k])]]
        # “50%” in a text with values has to be written %%, or the values come out wrong.
        bad += [k for k in d if "%@" in d[k] and re.search(r"%(?!@|%|\d+\$@)", d[k])]
        empty = [k for k in d if not d[k].strip()]
        if (miss and (code in required or release)) or extra or bad or empty:
            ok = False
            print(f"{name} {code}: missing={len(miss)} {sorted(miss)[:6]} extra={sorted(extra)[:6]} placeholders={bad[:6]} empty={empty[:5]}")
        elif miss:
            partial.append(code)
    if partial: print(f"{name}: {len(partial)} languages are partly translated (English is shown for the rest)")
    print(f"{name}: {len(used)} keys in code, {len(en)} in en.json, {len(files)} language files —", "OK" if ok else "PROBLEMS")
    return ok


app = check("app", "Resources/Localization", glob.glob("Sources/Lumigrab/**/*.swift", recursive=True), {"uz"})
installer = check("installer", "Installer/Localization", glob.glob("Installer/*.swift"), {"uz"})
sys.exit(0 if app and installer else 1)

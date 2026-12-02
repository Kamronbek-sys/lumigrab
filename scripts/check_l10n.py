#!/usr/bin/env python3
"""Checks that every L("key") in the code exists in en.json and uz.json, that translations
keep the same placeholders, and reports unused keys. Other languages may be incomplete:
missing texts fall back to English."""
import glob, json, os, re, sys
os.chdir(os.path.join(os.path.dirname(__file__), ".."))
code = "".join(open(p).read() for p in glob.glob("Sources/Lumigrab/**/*.swift", recursive=True))
used = set(re.findall(r'\bL\("([A-Za-z0-9_.]+)"', code))
en = json.load(open("Resources/Localization/en.json"))
ph = lambda s: sorted(re.findall(r'%(?:\d+\$)?@', s))
ok = True
REQUIRED = {"uz"}
partial = []
missing = used - en.keys()
if missing: ok = False; print("en.json: missing", sorted(missing))
unused = en.keys() - used
if unused: print("en.json: unused (ok, but check)", sorted(unused))
for f in sorted(glob.glob("Resources/Localization/*.json")):
    code_ = os.path.basename(f)[:-5]
    if code_ == "en": continue
    d = json.load(open(f))
    miss = en.keys() - d.keys(); extra = d.keys() - en.keys()
    bad = [k for k in en if k in d and ph(en[k]) != ph(d[k])]
    empty = [k for k in d if not d[k].strip()]
    # Uzbek is the main language and must be complete; the others fall back to English.
    if (miss and code_ in REQUIRED) or extra or bad or empty:
        ok = False
        print(f"{code_}: missing={sorted(miss)[:8]} extra={sorted(extra)[:8]} placeholders={bad[:8]} empty={empty[:5]}")
    elif miss:
        partial.append(code_)
if partial:
    print(f"{len(partial)} languages are partly translated (English is shown for the rest)")
n = len(glob.glob("Resources/Localization/*.json"))
print(f"{len(used)} keys in code, {len(en)} in en.json, {n} language files —", "OK" if ok else "PROBLEMS")
sys.exit(0 if ok else 1)

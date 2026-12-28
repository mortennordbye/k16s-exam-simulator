#!/usr/bin/env python3
"""Check server/frontend/src/lib/guide-ckad.md against the live docs.

Every CKAD task needs a section, every page must answer 200, and every word in
a Ctrl+F row must be in the visible text of the page above it.
"""
import html
import re
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GUIDE = ROOT / "server/frontend/src/lib/guide-ckad.md"


def text_of(url):
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=30) as r:
            if r.geturl().rstrip("/") != url.rstrip("/"):
                return None, f"moved to {r.geturl()}"
            raw = r.read().decode("utf-8", "replace")
    except Exception as e:
        return None, str(e)
    raw = re.sub(r"(?s)<(script|style)\b.*?</\1>", "", raw)
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", raw))), None


errors, checks, sections = [], [], {}
for part in re.split(r"(?m)^### ", GUIDE.read_text())[1:]:
    task, _, body = part.partition("\n")
    task = task.strip()
    if task in sections:
        errors.append(f"{task}: section is in the file twice")
    sections[task] = body
    page = None
    for line in body.splitlines():
        cells = [c.strip() for c in line.replace(r"\|", "\0").split("|")[1:-1]]
        if len(cells) != 2:
            if line.strip():
                errors.append(f"{task}: row needs two cells: {line}")
            continue
        key, value = cells
        if key == "Page":
            page = value
            checks.append((task, page, None))
        elif key == "Ctrl+F":
            # Words in ( ) describe the example, they are not search words.
            words = re.findall(r"`([^`]+)`", re.sub(r"\([^)]*\)", "", value))
            part_words = re.split(r" for ", value)
            if len(part_words) > 1:  # "`x` for `y` and `z`": only x is a search word
                words = re.findall(r"`([^`]+)`(?= for )", value) or words
            checks += [(task, page, w.replace("\0", "|").strip()) for w in words]

tasks = {p.stem for d in ROOT.glob("exams/ckad-real-*") for p in d.glob("*.yaml")}
others = {p.stem for d in ROOT.glob("exams/*") if not d.name.startswith("ckad-real") for p in d.glob("*.yaml")}
errors += [f"{t}: no guide section" for t in sorted(tasks - set(sections))]
errors += [f"{t}: section without a task" for t in sorted(set(sections) - tasks)]
errors += [f"{t}: same id in another exam" for t in sorted(set(sections) & others)]

urls = sorted({u for _, u, _ in checks})
with ThreadPoolExecutor(8) as pool:
    pages = dict(zip(urls, pool.map(text_of, urls)))
for task, url, word in checks:
    text, err = pages[url]
    if word is None and err:
        errors.append(f"{task}: {url}: {err}")
    elif word and text is not None and word.lower() not in text.lower():
        errors.append(f"{task}: '{word}' is not on {url}")

print("\n".join(errors) or "OK", file=sys.stderr if errors else sys.stdout)
print(f"{len(sections)} sections, {len(urls)} pages, {sum(1 for c in checks if c[2])} search words")
sys.exit(bool(errors))

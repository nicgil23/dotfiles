#!/usr/bin/env python3
import hashlib
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

NEGATIVE_TTL_SECONDS = 7 * 86400
_HANGUL_RE = re.compile(r"[\uac00-\ud7a3\u1100-\u11ff\u3130-\u318f]")
_JAPANESE_RE = re.compile(r"[\u3040-\u309F\u30A0-\u30FF\u4E00-\u9FAF]")

# Lazy singletons (avoid ~405 ms pykakasi startup cost on cache hits & non-CJK tracks)
_romanizer_cls = None
_romanizer_checked = False
_kks = None
_kks_checked = False


def transliterate(text: str) -> str:
    global _romanizer_cls, _romanizer_checked, _kks, _kks_checked

    if _HANGUL_RE.search(text):
        if not _romanizer_checked:
            _romanizer_checked = True
            try:
                from korean_romanizer.romanizer import Romanizer
                _romanizer_cls = Romanizer
            except ImportError:
                _romanizer_cls = None
        if _romanizer_cls is not None:
            try:
                return _romanizer_cls(text).romanize()
            except Exception:
                return text
        return text

    if _JAPANESE_RE.search(text):
        if not _kks_checked:
            _kks_checked = True
            try:
                import pykakasi
                _kks = pykakasi.kakasi()
            except ImportError:
                _kks = None
        if _kks is not None:
            try:
                result = _kks.convert(text)
                return " ".join(item["hepburn"] for item in result if item["hepburn"]).strip()
            except Exception:
                return text
        return text

    return text


def _parse_lrc(lrc_text: str) -> list:
    lines = []
    for raw in lrc_text.splitlines():
        raw = raw.strip()
        if not raw:
            continue
        try:
            tag_end = raw.index("]")
            time_str = raw[1:tag_end]
            text = raw[tag_end + 1:].strip()
            mins, secs = time_str.split(":")
            timestamp = int(mins) * 60 + float(secs)
            lines.append({"time": timestamp, "text": text})
        except Exception:
            continue
    return sorted(lines, key=lambda x: x["time"])


def _is_match(d: dict, title: str, artist: str) -> bool:
    if not d.get("syncedLyrics"):
        return False
    r_title = (d.get("trackName") or "").lower()
    r_artist = (d.get("artistName") or "").lower()
    t = title.lower()
    a = artist.lower()
    title_match = (
        t in r_title
        or r_title in t
        or any(word in r_title for word in t.split() if len(word) > 3)
    )
    artist_match = (
        a in r_artist
        or r_artist in a
        or any(word in r_artist for word in a.split() if len(word) > 3)
    )
    return title_match and artist_match


def fetch_lrclib(title: str, artist: str, duration: float) -> list:
    urls = [
        f"https://lrclib.net/api/get?track_name={urllib.parse.quote(title)}&artist_name={urllib.parse.quote(artist)}&duration={int(duration)}",
        f"https://lrclib.net/api/search?track_name={urllib.parse.quote(title)}&artist_name={urllib.parse.quote(artist)}",
        f"https://lrclib.net/api/search?q={urllib.parse.quote(title + ' ' + artist)}",
    ]
    for url in urls:
        try:
            req = urllib.request.Request(
                url,
                headers={"User-Agent": "NandoroidLyrics/1.0 (https://github.com/nandoroid)"},
            )
            with urllib.request.urlopen(req, timeout=15) as r:
                data = json.loads(r.read().decode())
            if isinstance(data, list):
                data = next((d for d in data if _is_match(d, title, artist)), None)
            if data and _is_match(data, title, artist):
                lines = _parse_lrc(data["syncedLyrics"])
                if lines:
                    return lines
        except Exception:
            continue
    return []


def _write_atomic(path: str, content: str) -> None:
    tmp = f"{path}.tmp.{os.getpid()}"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(content)
        os.replace(tmp, path)
    except Exception:
        try:
            os.remove(tmp)
        except Exception:
            pass


def main():
    if len(sys.argv) < 4:
        print("no_info", flush=True)
        sys.exit(0)
    title = sys.argv[1]
    artist = sys.argv[2]
    duration = float(sys.argv[3])
    if not title.strip() or not artist.strip():
        print("no_info", flush=True)
        sys.exit(0)

    cache_dir = os.path.expanduser("~/.cache/nandoroid/lyrics_v2")
    os.makedirs(cache_dir, exist_ok=True)

    norm_key = hashlib.md5(f"{title.strip().lower()}::{artist.strip().lower()}".encode()).hexdigest()
    legacy_key = hashlib.md5(f"{title}::{artist}".encode()).hexdigest()
    cache_file = os.path.join(cache_dir, f"{norm_key}.txt")
    legacy_file = os.path.join(cache_dir, f"{legacy_key}.txt")

    read_file = None
    if os.path.exists(cache_file):
        read_file = cache_file
    elif legacy_file != cache_file and os.path.exists(legacy_file):
        read_file = legacy_file

    if read_file:
        try:
            with open(read_file, "r", encoding="utf-8") as f:
                cached = f.read().strip()
            if cached == "not_found":
                if (time.time() - os.path.getmtime(read_file)) < NEGATIVE_TTL_SECONDS:
                    print("not_found", flush=True)
                    sys.exit(0)
            elif cached:
                print(cached, flush=True)
                sys.exit(0)
        except Exception:
            pass

    lines = fetch_lrclib(title, artist, duration)
    if not lines:
        _write_atomic(cache_file, "not_found")
        print("not_found", flush=True)
        sys.exit(0)

    parts = []
    for line in lines:
        parts.append(str(line["time"]))
        original_text = line["text"].replace("§", "").replace("¥", "")
        parts.append(original_text)
        parts.append(transliterate(original_text))

    parts.append("ok")
    final_output = "§".join(parts)
    print(final_output, flush=True)
    _write_atomic(cache_file, final_output)


if __name__ == "__main__":
    main()

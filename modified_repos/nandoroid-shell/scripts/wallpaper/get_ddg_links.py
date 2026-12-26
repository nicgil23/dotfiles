#!/usr/bin/env python3
import hashlib
import http.cookiejar
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

CACHE_ROOT = os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache"))
WP_CACHE_DIR = os.path.join(CACHE_ROOT, "nandoroid/wallpaper_picker")
QUERY_CACHE_DIR = os.path.join(WP_CACHE_DIR, "search_queries")
LOG_DIR = os.path.join(CACHE_ROOT, "nandoroid/logs")

LOG_FILE = os.path.join(LOG_DIR, "ddg_python_scraper.log")
CONTROL_FILE = os.path.join(WP_CACHE_DIR, "ddg_search_control")
QUERY_TTL_SECONDS = 3600


def log(msg):
    try:
        os.makedirs(LOG_DIR, exist_ok=True)
        with open(LOG_FILE, "a") as f:
            f.write(f"{time.strftime('%H:%M:%S')} - {msg}\n")
    except Exception:
        pass


def get_state():
    try:
        with open(CONTROL_FILE, "r") as f:
            return f.read().strip()
    except Exception:
        return "run"


def main():
    log("=== NEW SEARCH STARTING (Safe Search: OFF) ===")
    if len(sys.argv) < 2:
        log("ERROR: No query provided.")
        return

    raw_query = sys.argv[1].strip()
    if not raw_query:
        return

    os.makedirs(QUERY_CACHE_DIR, exist_ok=True)
    qhash = hashlib.sha256(raw_query.lower().encode("utf-8")).hexdigest()[:16]
    cache_file = os.path.join(QUERY_CACHE_DIR, f"{qhash}.txt")

    if os.path.isfile(cache_file) and os.path.getsize(cache_file) > 0:
        age = time.time() - os.path.getmtime(cache_file)
        if age < QUERY_TTL_SECONDS:
            log(f"Cache HIT for '{raw_query}' (age={int(age)}s)")
            with open(cache_file, "r", encoding="utf-8") as f:
                for line in f:
                    try:
                        sys.stdout.write(line)
                        sys.stdout.flush()
                    except BrokenPipeError:
                        os._exit(0)
            return

    query = raw_query + " wallpaper"
    log(f"Query: '{query}'")

    cj = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))
    urllib.request.install_opener(opener)

    headers = {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8",
        "Accept-Language": "en-US,en;q=0.5",
        "Referer": "https://duckduckgo.com/",
    }

    search_url = f"https://duckduckgo.com/?q={urllib.parse.quote(query)}&iar=images&iax=images&ia=images&kp=-1"
    vqd = None

    log(f"Fetching VQD token from: {search_url}")
    for i in range(3):
        try:
            req = urllib.request.Request(search_url, headers=headers)
            html = urllib.request.urlopen(req, timeout=10).read().decode("utf-8")
            match = re.search(r"vqd=([0-9a-zA-Z_-]+)", html) or re.search(
                r'vqd[\'"]?\s*:\s*[\'"]?([0-9a-zA-Z_-]+)', html
            )
            if match:
                vqd = match.group(1)
                log(f"Success! Found VQD token: {vqd}")
                break
        except Exception as e:
            log(f"Attempt {i + 1} Network Error: {str(e)}")
            time.sleep(1)

    if not vqd:
        log("CRITICAL ERROR: Failed to get VQD token. Exiting.")
        return

    headers["Referer"] = search_url
    headers["Accept"] = "application/json, text/javascript, */*; q=0.01"

    next_url = None
    links_found = 0
    collected_lines = []
    seen_full = set()

    for page in range(5):
        state = get_state()
        if state == "stop":
            log("Stop signal detected. Exiting cleanly.")
            break

        while state == "pause":
            time.sleep(1)
            state = get_state()

        log(f"Fetching JSON page {page + 1}...")

        params = {
            "l": "us-en",
            "o": "json",
            "q": query,
            "vqd": vqd,
            "f": ",,,",
            "p": "-1",
            "ex": "-1",
        }

        if next_url:
            url = "https://duckduckgo.com" + next_url
            if "p=-1" not in url:
                url += "&p=-1"
            if "vqd=" not in url:
                url += f"&vqd={vqd}"
        else:
            url = "https://duckduckgo.com/i.js?" + urllib.parse.urlencode(params)

        try:
            req = urllib.request.Request(url, headers=headers)
            response = urllib.request.urlopen(req, timeout=10)
            data = json.loads(response.read().decode("utf-8"))
            results = data.get("results", [])

            for res in results:
                width = int(res.get("width", 0))
                height = int(res.get("height", 0))
                if (width == 0 or width >= 600) and (height == 0 or height >= 400):
                    t, img = res.get("thumbnail"), res.get("image")
                    if t and img and img not in seen_full:
                        seen_full.add(img)
                        line = f"{t}|{img}\n"
                        collected_lines.append(line)
                        try:
                            sys.stdout.write(line)
                            sys.stdout.flush()
                            links_found += 1
                        except BrokenPipeError:
                            log("Broken pipe detected. Exiting.")
                            os._exit(0)

            next_url = data.get("next")
            if not next_url:
                break

        except BrokenPipeError:
            os._exit(0)
        except Exception as e:
            log(f"Error fetching page {page + 1}: {str(e)}")
            break

    if collected_lines:
        tmp_cache = f"{cache_file}.tmp.{os.getpid()}"
        try:
            with open(tmp_cache, "w", encoding="utf-8") as f:
                f.writelines(collected_lines)
            os.replace(tmp_cache, cache_file)
        except Exception:
            try:
                os.remove(tmp_cache)
            except Exception:
                pass

    log(f"=== SEARCH COMPLETE. Total FHD links: {links_found} ===")


if __name__ == "__main__":
    try:
        if os.path.exists(LOG_FILE):
            os.remove(LOG_FILE)
    except Exception:
        pass

    try:
        main()
        sys.stdout.flush()
    except BrokenPipeError:
        os._exit(0)
    except KeyboardInterrupt:
        os._exit(1)
    except Exception as e:
        log(f"FATAL: {str(e)}")
        os._exit(1)

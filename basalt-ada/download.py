"""Resume a Hugging Face or GitHub file into dest. Exits 0 when dest is already the expected size."""

import os
import sys
import time
import urllib.error
import urllib.request

USER_AGENT = "cyberfrost-basalt-ada/1"
CHUNK = 8 * 1024 * 1024
TRIES = 8


def _open(url, have):
    headers = {"User-Agent": USER_AGENT}
    if have:
        headers["Range"] = f"bytes={have}-"
    req = urllib.request.Request(url, headers=headers)
    return urllib.request.urlopen(req, timeout=120)


def download(url, dest, expect):
    if os.path.isfile(dest) and os.path.getsize(dest) == expect:
        print(f"already present {dest} ({expect} bytes)", flush=True)
        return
    part = dest + ".part"
    os.makedirs(os.path.dirname(dest) or ".", exist_ok=True)
    have = os.path.getsize(part) if os.path.isfile(part) else 0
    if have > expect:
        os.remove(part)
        have = 0
    attempt = 0
    while have < expect:
        attempt += 1
        try:
            with _open(url, have) as response:
                code = response.status
                if code == 200 and have:
                    print("server ignored Range; starting over", flush=True)
                    have = 0
                elif code not in (200, 206):
                    raise SystemExit(f"HTTP {code} for {url}")
                mode = "ab" if code == 206 and have else "wb"
                if mode == "wb":
                    have = 0
                last = time.monotonic()
                with open(part, mode) as out:
                    while True:
                        block = response.read(CHUNK)
                        if not block:
                            break
                        out.write(block)
                        have += len(block)
                        now = time.monotonic()
                        if now - last >= 5:
                            print(
                                f"{os.path.basename(dest)} {have / 1e9:.2f} / {expect / 1e9:.2f} GB",
                                flush=True,
                            )
                            last = now
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            if attempt >= TRIES:
                raise SystemExit(f"download failed after {attempt} tries: {exc}") from exc
            print(f"download interrupted ({exc}); retry {attempt}/{TRIES}", flush=True)
            time.sleep(min(30, 2 * attempt))
            have = os.path.getsize(part) if os.path.isfile(part) else 0
            continue
        if have < expect:
            if attempt >= TRIES:
                raise SystemExit(f"{dest} stopped at {have} bytes, expected {expect}")
            print(f"short read {have}/{expect}; retry {attempt}/{TRIES}", flush=True)
            time.sleep(min(30, 2 * attempt))
    os.replace(part, dest)
    print(f"saved {dest}", flush=True)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("usage: download.py URL DEST BYTES")
    download(sys.argv[1], sys.argv[2], int(sys.argv[3]))

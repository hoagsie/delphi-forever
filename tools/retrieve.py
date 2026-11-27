"""Fetch Efficient Games open data (EG Link output for WoW: Forever), CC BY 4.0. It is the project's only outside source.

  retrieve.py           the pinned commit (data/raw/eg-link/COMMIT); a finished download is kept, so a run can be resumed
  retrieve.py latest    move the pin to the repository's newest commit and unpack that instead

The whole repository lands under data/raw/eg-link/repo and each download is logged in data/manifest.jsonl with URL, time,
size and SHA-256. Downloads are data, never code: nothing fetched is executed, and the archive is unpacked into its own folder.
"""
import datetime
import hashlib
import json
import pathlib
import shutil
import sys
import time
import urllib.error
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1] / 'data'
RAW = ROOT / 'raw' / 'eg-link'
REPO = 'JIVESCORP/eg-link-output-wowf'
UA = 'quest-data-research/1.0'


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')


def log(record):
    with (ROOT / 'manifest.jsonl').open('a', encoding='utf-8') as f:
        f.write(json.dumps(record) + '\n')


def get(url, timeout=600):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept': '*/*'})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code in (400, 401, 403, 404, 410) or attempt == 2:
                log({'url': url, 'at': now(), 'error': f'HTTP {e.code}'})
                raise
        except OSError:
            if attempt == 2:
                raise
        time.sleep(5 * (attempt + 1))


def main(latest):
    RAW.mkdir(parents=True, exist_ok=True)
    pin = RAW / 'COMMIT'
    old = pin.read_text().strip() if pin.exists() else None
    sha = json.loads(get(f'https://api.github.com/repos/{REPO}/commits?per_page=1', 60))[0]['sha'] if latest or not old else old
    zpath = RAW / f'{sha}.zip'
    if not zpath.exists():
        url = f'https://codeload.github.com/{REPO}/zip/{sha}'
        data = get(url)
        zpath.write_bytes(data)
        log({'url': url, 'path': f'eg-link/{sha}.zip', 'at': now(), 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()})
    out = RAW / 'repo'
    if sha != old and out.exists():
        shutil.rmtree(out)                      # the unpacked copy of the previous commit; its archive stays beside it
    if not out.exists():
        n = 0
        with zipfile.ZipFile(zpath) as z:
            for info in z.infolist():
                parts = pathlib.PurePosixPath(info.filename).parts[1:]  # drop the top folder GitHub adds
                if info.is_dir() or not parts or '..' in parts or pathlib.PurePosixPath(*parts).suffix.lower() not in ('.json', '.md', '.txt'):
                    continue
                dest = out.joinpath(*parts)
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(z.read(info))
                n += 1
        print(f'unpacked {n} files')
    pin.write_text(sha)
    builds = sorted(p.name for d in (out / 'data').iterdir() if d.is_dir() for p in d.iterdir() if p.is_dir())
    print(f"Efficient Games data at commit {sha[:10]}{' (unchanged)' if sha == old else ''} | builds {len(builds)}, newest {builds[-1]}")


if __name__ == '__main__':
    main(sys.argv[1:] == ['latest'])

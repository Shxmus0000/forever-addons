"""Refresh development-only quest API references; no downloaded code is executed."""
import json
from pathlib import Path
from urllib.request import urlopen
from concurrent.futures import ThreadPoolExecutor

ROOT = Path(__file__).resolve().parents[2] / 'work/quest-reference'

def fetch(pair):
    name, url = pair
    try:
        data = urlopen(url, timeout=30).read()
        (ROOT / name).write_bytes(data)
        return f'{name}: {len(data)} bytes'
    except Exception as error:
        return f'{name}: {error}'

if __name__ == '__main__':
    urls = json.loads((ROOT / 'sources.json').read_text())
    for result in ThreadPoolExecutor(8).map(fetch, urls.items()):
        print(result)

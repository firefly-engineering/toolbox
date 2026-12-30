#!/usr/bin/env python3
"""List the evaluated derivations a consumer could not substitute.

Reads nix-eval-jobs JSON lines and walks the closure of every output through
the given substituters' narinfos. An output is only substitutable when every
path it references is too, and Cachix collects garbage per path, so checking
the outputs alone is not enough.

Prints one `<drvPath>^*` installable per incomplete derivation on stdout, ready
for `nix build --stdin`, and what is missing on stderr. Exits non-zero only when
it could not find out.
"""

import argparse
import http.client
import json
import sys
import time
import urllib.error
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor

ATTEMPTS = 4
WORKERS = 32


def read_jobs(lines):
    jobs = [json.loads(line) for line in lines]
    if not jobs:
        raise SystemExit("no evaluated jobs to check")
    for job in jobs:
        if "error" in job:
            raise SystemExit(f"{job['attr']} does not evaluate: {job['error']}")
    return jobs


def parse_references(narinfo, path, store_dir):
    fields = {}
    for line in narinfo.splitlines():
        key, _, value = line.partition(":")
        fields[key] = value.strip()
    if fields.get("StorePath") != path:
        raise ValueError(f"not the narinfo of {path}: {narinfo[:200]!r}")
    # cache.nixos.org omits the field when there are none.
    return [f"{store_dir}/{name}" for name in fields.get("References", "").split()]


def substituter_lookup(substituters, retry_delay=2):
    """A function from a store path to its references, or None if it is nowhere."""
    # Cachix's CDN serves a narinfo for up to four hours after the path was
    # collected. A query string it has not seen reaches the cache itself.
    fresh = uuid.uuid4().hex

    def fetch(url):
        # The default Python user agent is refused with a 403.
        request = urllib.request.Request(url, headers={"User-Agent": "cache-gaps"})
        for attempt in range(1, ATTEMPTS + 1):
            try:
                with urllib.request.urlopen(request, timeout=30) as response:
                    return response.read().decode()
            except urllib.error.HTTPError as error:
                error.close()
                if error.code == 404:
                    return None
                if attempt == ATTEMPTS:
                    raise
            except (OSError, http.client.HTTPException):
                if attempt == ATTEMPTS:
                    raise
            time.sleep(retry_delay * attempt)

    def lookup(path):
        store_dir, _, name = path.rpartition("/")
        digest = name.partition("-")[0]
        for substituter in substituters:
            narinfo = fetch(f"{substituter}/{digest}.narinfo?fresh={fresh}")
            if narinfo is not None:
                return parse_references(narinfo, path, store_dir)
        return None

    return lookup


def reachable(roots, references):
    seen, pending = set(), list(roots)
    while pending:
        path = pending.pop()
        if path not in seen:
            seen.add(path)
            pending.extend(references[path] or [])
    return seen


def find_gaps(jobs, lookup):
    """[(job, missing paths)] for each derivation whose closure is incomplete."""
    by_drv = {}
    for job in jobs:
        by_drv.setdefault(job["drvPath"], job)

    references = {}
    pending = {path for job in by_drv.values() for path in job["outputs"].values()}
    with ThreadPoolExecutor(WORKERS) as pool:
        while pending:
            found = dict(zip(pending, pool.map(lookup, pending)))
            references.update(found)
            pending = {r for refs in found.values() for r in refs or []}
            pending -= references.keys()

    gaps = []
    for job in by_drv.values():
        closure = reachable(job["outputs"].values(), references)
        missing = sorted(path for path in closure if references[path] is None)
        if missing:
            gaps.append((job, missing))
    return gaps


def main():
    parser = argparse.ArgumentParser(description=__doc__.partition("\n")[0])
    parser.add_argument("--substituter", action="append", required=True, metavar="URL")
    parser.add_argument("jobs", type=argparse.FileType(), help="nix-eval-jobs output")
    args = parser.parse_args()

    jobs = read_jobs(args.jobs)
    gaps = find_gaps(jobs, substituter_lookup(args.substituter))
    for job, missing in gaps:
        print(f"{job['drvPath']}^*")
        print(f"not substitutable: {job['attr'] or job['drvPath']}", file=sys.stderr)
        for path in missing:
            print(f"  missing {path}", file=sys.stderr)
    print(f"{len(jobs)} attributes, {len(gaps)} incomplete", file=sys.stderr)


if __name__ == "__main__":
    main()

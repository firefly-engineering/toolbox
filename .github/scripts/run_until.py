#!/usr/bin/env python3
"""Run a command, and stop it at a deadline saying what Nix was working on.

GitHub cancels a job at its time limit without a word on what was running, and
skips the steps that were left. Exits with the command's status, or with 124
when the deadline stopped it.
"""

import argparse
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

# For the uploads of finished builds: what is not pushed is built again.
GRACE_SECONDS = 60


def in_flight(store):
    """[(name, minutes)] of the store paths being built or fetched, longest first.

    Nix holds a lock on `<path>.lock` for as long as it works on a path. The
    file alone does not tell: a failed build leaves it behind.
    """
    locked = set()
    for line in Path("/proc/locks").read_text().splitlines():
        # 1: FLOCK  ADVISORY  WRITE 2131 fe:02:1048585 0 EOF
        fields = line.split()
        if fields[1] == "FLOCK":
            locked.add(int(fields[5].rpartition(":")[2]))

    found = []
    for lock in Path(store).glob("*.lock"):
        try:
            stat = lock.stat()
        except FileNotFoundError:  # finished since it was listed
            continue
        if stat.st_ino in locked:
            name = lock.name.removesuffix(".lock").partition("-")[2]
            found.append((name, int(time.time() - stat.st_mtime) // 60))
    return sorted(found, key=lambda path: -path[1])


def report(store):
    paths = in_flight(store)
    if paths:
        working = ", ".join(f"{name} (for {minutes} min)" for name, minutes in paths)
        working = f"Being built or fetched: {working}."
    else:
        working = "No path was being built or fetched: it was evaluating or uploading."
    print(
        f"::error::The time limit for building was reached. {working} "
        "What was already pushed is skipped when this job is run again.",
        file=sys.stderr,
    )


def stop(process):
    """End the command's process group, and with it the builds of its Nix clients.

    Its children can outlive it: the grace period lasts until all have ended.
    """
    try:
        os.killpg(process.pid, signal.SIGTERM)
        end = time.monotonic() + GRACE_SECONDS
        while time.monotonic() < end:
            time.sleep(0.1)
            process.poll()  # reaps it, or the group would never be empty
            os.killpg(process.pid, 0)
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass


def main():
    parser = argparse.ArgumentParser(description=__doc__.partition("\n")[0])
    parser.add_argument("--deadline", type=int, required=True, metavar="EPOCH")
    parser.add_argument("--store", default="/nix/store")
    parser.add_argument("command", nargs="+")
    args = parser.parse_args()

    left = args.deadline - time.time()
    if left <= 0:
        report(args.store)
        return 124
    process = subprocess.Popen(args.command, process_group=0)
    try:
        status = process.wait(left)
        return status if status >= 0 else 128 - status  # as a shell reports a signal
    except subprocess.TimeoutExpired:
        report(args.store)
        return 124
    finally:
        if process.returncode is None:
            stop(process)


if __name__ == "__main__":
    sys.exit(main())

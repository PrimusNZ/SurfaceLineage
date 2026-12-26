#!/usr/bin/env python3
"""Show or change the channel of published over-the-air updates.

New updates are labelled unstable: only tablets that opted in to unstable updates are offered them.
Label an update stable once it has been tested, and every tablet is offered it.
The newest 5 stable and 5 unstable updates are kept. Older ones leave the list and their zips are deleted.

Usage: scripts/ota_channel.py                          list the updates, newest first
       scripts/ota_channel.py stable|unstable [zip]    label an update (default: the newest)
  --dir <folder>   the folder with updates.json (default: ../out)
"""
import argparse
import json
import os
import re
import sys
import time

CHANNELS = ("stable", "unstable")
KEEP = 5  # updates per channel
# The names scripts/lineage-ota.sh gives updates: no other file is ever deleted
UPDATE_ZIP = re.compile(r"surfacelineage-[^-]+-\d{8}-\d{4}\.zip")


def load(folder):
    """The updates in the list whose files are still there, newest first."""
    try:
        with open(os.path.join(folder, "updates.json")) as f:
            updates = json.load(f)
    except FileNotFoundError:
        updates = []
    updates = [u for u in updates if os.path.exists(os.path.join(folder, u["files"][0]["filename"]))]
    for update in updates:
        if update.get("channel") not in CHANNELS:
            update["channel"] = "unstable"
    return sorted(updates, key=lambda u: u["datetime"], reverse=True)


def newest(updates):
    """The updates to keep, newest first."""
    updates = sorted(updates, key=lambda u: u["datetime"], reverse=True)
    kept = [u for c in CHANNELS for u in [u for u in updates if u["channel"] == c][:KEEP]]
    return [u for u in updates if u in kept]


def save(folder, updates):
    """Writes the list with the updates to keep, deletes the zips of all others, and returns the list."""
    updates = newest(updates)
    path = os.path.join(folder, "updates.json")
    # Replaced in one step: a tablet may read it at any time
    with open(path + ".part", "w") as f:
        f.write(json.dumps(updates, indent=2) + "\n")
    os.chmod(path + ".part", 0o644)
    os.replace(path + ".part", path)
    listed = {u["files"][0]["filename"] for u in updates}
    for name in sorted(os.listdir(folder)):
        if UPDATE_ZIP.fullmatch(name) and name not in listed:
            os.remove(os.path.join(folder, name))
            print(f"deleted   {name}")
    return updates


def main():
    top = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("channel", nargs="?", choices=CHANNELS)
    parser.add_argument("zip", nargs="?")
    parser.add_argument("--dir", default=os.path.join(top, "out"))
    args = parser.parse_args()

    updates = load(args.dir)
    if not updates:
        sys.exit(f"no updates in {os.path.realpath(args.dir)}: make one with scripts/lineage-ota.sh")
    if args.channel:
        name = os.path.basename(args.zip) if args.zip else updates[0]["files"][0]["filename"]
        chosen = [u for u in updates if u["files"][0]["filename"] == name]
        if not chosen:
            sys.exit(f"{name} is not in the list")
        chosen[0]["channel"] = args.channel
        if chosen[0] not in newest(updates):
            sys.exit(f"{name} is older than the {KEEP} {args.channel} updates that are kept: nothing changed")
        updates = save(args.dir, updates)
    for update in updates:
        built = time.strftime("%Y-%m-%d %H:%M", time.localtime(update["datetime"]))
        print(f"{update['channel']:<9} {update['files'][0]['filename']}  (built {built})")


if __name__ == "__main__":
    main()

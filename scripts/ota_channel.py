#!/usr/bin/env python3
"""Show or change the channel of published over-the-air updates.

New updates are labelled unstable: only tablets that opted in to unstable updates are offered them.
Label an update stable once it has been tested, and every tablet is offered it.
The newest 5 stable and 5 unstable updates are kept. Older ones leave the list and their zips are deleted.

Each update has a USB image, made with it by scripts/lineage-ota.sh: <zip name>.img.xz and its .sha256.
Until the update is stable, the image waits in usb-pending/ next to the list's folder, which isn't shared.
Labelling it stable moves the image into usb/ in the list's folder, where it can be downloaded; labelling it
unstable moves it back. When an update is deleted, so is its image. An update without an image can only be
labelled stable while the build files in the tree are still its own: the image is made from them then.

Each update has a change log for its channel, which the Updater app shows:
  unstable   what changed since the previous update, tested or not: "Test camera support"
  stable     what changed since the last stable update, only what is confirmed to work:
             "Fix front camera crashing on video", not "Test a fix for the front camera".
             It replaces the update's unstable change log, which is removed.

The tablets read the list in updates-signed.json.

Usage: scripts/ota_channel.py                          list the updates, newest first
       scripts/ota_channel.py stable|unstable [zip] [-c "change"]...
                                                       label an update (default: the newest)
  -c "change"      a line of the change log for that label. Give one for each change. Needed unless the
                   update already has a change log for the label; it replaces the one it had.
  --dir <folder>   the folder with the list (default: out/ota)
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

CHANNELS = ("stable", "unstable")
KEEP = 5  # updates per channel
LIST = "updates-signed.json"
# The names scripts/lineage-ota.sh gives updates: no other file is ever deleted
UPDATE_ZIP = re.compile(r"surfacelineage-[^-]+-\d{8}-\d{4}\.zip")
USB = "usb"  # the USB images of the stable updates, in the list's folder
USB_IMAGE = re.compile(r"(surfacelineage-[^-]+-\d{8}-\d{4})\.img\.xz(\.sha256)?")
REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))


def load(folder):
    """The updates in the list whose files are still there, newest first."""
    try:
        with open(os.path.join(folder, LIST)) as f:
            updates = json.load(f)
    except FileNotFoundError:
        return []
    updates = [u for u in updates if os.path.exists(os.path.join(folder, u["files"][0]["filename"]))]
    for update in updates:
        if update.get("channel") not in CHANNELS:
            update["channel"] = "unstable"
        # The app shows the version, so the build number goes with it
        if "build" not in update["version"]:
            update["version"] += f" build {build(update)}"
    return sorted(updates, key=lambda u: u["datetime"], reverse=True)


def build(update):
    """The build number that tells updates of the same version apart, from the zip's name."""
    return update["files"][0]["filename"].removesuffix(".zip").split("-", 2)[2]


def changes(lines):
    """The lines of a change log, tidied up."""
    lines = [" ".join(line.split()) for line in lines]
    if not lines or not all(lines):
        sys.exit('the change log is empty: give each change with -c "change"')
    return lines


def since_stable(updates, update):
    """The unstable change logs from after the last stable update up to this one, oldest first."""
    found = []
    for u in updates:
        if u["datetime"] > update["datetime"]:
            continue
        if u is not update and u["channel"] == "stable":
            break
        found.append(u)
    return [(build(u), line) for u in reversed(found) for line in u.get("changes", {}).get("unstable", [])]


def newest(updates):
    """The updates to keep, newest first."""
    updates = sorted(updates, key=lambda u: u["datetime"], reverse=True)
    kept = [u for c in CHANNELS for u in [u for u in updates if u["channel"] == c][:KEEP]]
    return [u for u in updates if u in kept]


def image(update):
    """The name of an update's USB image."""
    return update["files"][0]["filename"].removesuffix(".zip") + ".img.xz"


def usb(folder):
    """Where the USB images of the stable updates are: shared with the list."""
    return os.path.join(folder, USB)


def pending(folder):
    """Where the USB images of the unstable updates wait: next to the list's folder, so not shared."""
    return os.path.join(os.path.dirname(os.path.realpath(folder)), "usb-pending")


def tree_build():
    """The build time (ro.build.date.utc) of the build files in the tree, or None."""
    tree = os.environ.get("LINEAGE_DIR", os.path.join(REPO, "..", "lineage"))
    product = os.environ.get("PRODUCT_OUT", os.path.join(tree, "out", "target", "product", "surface"))
    try:
        with open(os.path.join(product, "system", "build.prop")) as f:
            for line in f:
                if line.startswith("ro.build.date.utc="):
                    return int(line.split("=", 1)[1])
    except (FileNotFoundError, ValueError):
        pass
    return None


def has_image(folder, update):
    return any(os.path.exists(os.path.join(d, image(update))) for d in (usb(folder), pending(folder)))


def check_image(folder, update):
    """Exits unless the update has a USB image or the tree still has its build files to make one."""
    if has_image(folder, update):
        return
    stamp = tree_build()
    if stamp != update["datetime"]:
        found = time.strftime("%Y%m%d-%H%M", time.localtime(stamp)) if stamp else "none"
        sys.exit(f"{update['files'][0]['filename']} has no USB image, and the build files in the tree are not "
                 f"its own (they are from build {found}), so it can't be made: nothing changed")


def make_image(folder, update):
    """Makes the update's USB image in usb-pending from the build files in the tree, unless it has one."""
    check_image(folder, update)
    if has_image(folder, update):
        return
    os.makedirs(pending(folder), exist_ok=True)
    raw = os.path.join(REPO, "out", "android", f"surfacelineage-{build(update)}.img")
    print(f"making    {os.path.join(pending(folder), image(update))}")
    try:
        subprocess.run([os.path.join(REPO, "scripts", "lineage-image.sh"), raw], check=True)
        subprocess.run([os.path.join(REPO, "scripts", "image-compress.sh"), raw,
                        os.path.join(pending(folder), image(update))], check=True)
    finally:
        if os.path.exists(raw):
            os.remove(raw)


def move_image(name, source, target):
    """Moves a USB image and its checksum, the checksum first."""
    os.makedirs(target, exist_ok=True)
    for f in (name + ".sha256", name):
        if os.path.exists(os.path.join(source, f)):
            os.replace(os.path.join(source, f), os.path.join(target, f))


def tidy_images(folder, updates):
    """Puts each listed update's USB image where its label says, and deletes the images of all others."""
    channel = {image(u): u["channel"] for u in updates}
    for here, there, label in ((usb(folder), pending(folder), "unstable"), (pending(folder), usb(folder), "stable")):
        for name in sorted(os.listdir(here)) if os.path.isdir(here) else []:
            match = USB_IMAGE.fullmatch(name)
            if not match or match[2]:
                continue
            if name not in channel:
                for f in (name, name + ".sha256"):
                    if os.path.exists(os.path.join(here, f)):
                        os.remove(os.path.join(here, f))
                        print(f"deleted   {os.path.join(os.path.basename(here), f)}")
            elif channel[name] == label:
                move_image(name, here, there)
                print(f"moved     {name} to {os.path.basename(there)}")
    # A checksum left without its image
    for here in (usb(folder), pending(folder)):
        for name in sorted(os.listdir(here)) if os.path.isdir(here) else []:
            match = USB_IMAGE.fullmatch(name)
            if match and match[2] and not os.path.exists(os.path.join(here, name.removesuffix(".sha256"))):
                os.remove(os.path.join(here, name))


def save(folder, updates):
    """Writes the list with the updates to keep, deletes the zips of all others, and returns the updates."""
    updates = newest(updates)
    for update in updates:
        if update["channel"] == "stable":
            update.get("changes", {}).pop("unstable", None)
    path = os.path.join(folder, LIST)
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
    tidy_images(folder, updates)
    return updates


def main():
    repo = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("channel", nargs="?", choices=CHANNELS)
    parser.add_argument("zip", nargs="?")
    parser.add_argument("-c", "--change", action="append", default=[])
    parser.add_argument("--dir", default=os.path.join(repo, "out", "ota"))
    args = parser.parse_args()
    if args.change and not args.channel:
        parser.error("-c needs the label it is for: stable or unstable")

    updates = load(args.dir)
    if not updates:
        sys.exit(f"no updates in {os.path.realpath(args.dir)}: make one with scripts/lineage-ota.sh")
    if args.channel:
        name = os.path.basename(args.zip) if args.zip else updates[0]["files"][0]["filename"]
        chosen = [u for u in updates if u["files"][0]["filename"] == name]
        if not chosen:
            sys.exit(f"{name} is not in the list")
        before = chosen[0]["channel"]
        chosen[0]["channel"] = args.channel
        if chosen[0] not in newest(updates):
            sys.exit(f"{name} is older than the {KEEP} {args.channel} updates that are kept: nothing changed")
        if args.change:
            chosen[0].setdefault("changes", {})[args.channel] = changes(args.change)
        elif not chosen[0].get("changes", {}).get(args.channel):
            chosen[0]["channel"] = before
            print(f"{name} needs a change log to be {args.channel}: nothing changed")
            if args.channel == "stable":
                print("Give what is confirmed to work since the last stable update, each with -c. To check:")
                for number, line in since_stable(updates, chosen[0]):
                    print(f"  {number}  {line}")
            sys.exit(1)
        if args.channel == "stable":
            make_image(args.dir, chosen[0])
        updates = save(args.dir, updates)
    for update in updates:
        built = time.strftime("%Y-%m-%d %H:%M", time.localtime(update["datetime"]))
        print(f"{update['channel']:<9} {update['files'][0]['filename']}  (built {built})")
        for line in update.get("changes", {}).get(update["channel"], []):
            print(f"          - {line}")


if __name__ == "__main__":
    main()

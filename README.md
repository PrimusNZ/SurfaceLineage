# SurfaceLineage

![SurfaceLineage boot splash: a tablet on its kickstand showing the LineageOS logo](docs/images/boot-splash.png)

## Disclaimer

**AI involvement:** This project is developed with heavy AI involvement, using Claude Code with
Claude Opus. AI is used throughout, including for code, build scripts, patches and documentation.

**Testing:** Builds are tested on real Surface Pro 3 and Surface Pro 4 hardware.

**Use at your own risk:** SurfaceLineage is experimental software, provided as is, without warranty
of any kind. You install and use it entirely at your own risk. It may be unstable, and some hardware
may not work or may behave unexpectedly. Possible consequences include data loss, a device that will
not start, and hardware damage.

- Writing the image to a drive erases everything on it. Back up your data first.
- It includes root access, and Secure Boot only covers the first part of starting up. This makes it less
  secure than a standard Android device, so don't rely on it for sensitive data.
- Installing it may affect your warranty or support from the device manufacturer.
- You are responsible for deciding whether it is suitable for your use. To the extent the law
  allows, the maintainers and contributors are not liable for any loss or damage from using it.

**No affiliation:** SurfaceLineage is an independent, unofficial project. It is not affiliated with,
endorsed by, sponsored by or supported by Microsoft, Google, Intel, Anthropic, LineageOS, the
Android Open Source Project, linux-surface, KernelSU, Mesa, systemd or any other company or project
whose work it uses or mentions. Please do not report SurfaceLineage problems to them; report them to
this project instead. All product names, logos and trademarks belong to their respective owners, and
are used only to identify the hardware and software involved.

## About

SurfaceLineage brings [LineageOS](https://lineageos.org) 24.0 (Android 17) to Microsoft Surface
tablets. The goal is a stable, up-to-date Android with full hardware support, using the
[linux-surface](https://github.com/linux-surface/linux-surface) kernel patches.

Support for other Surface models is planned.

- **Architecture:** x86_64 (64-bit Intel and AMD) only. Surface models with ARM processors are not
  supported. There is no ARM translation, so apps with native code need an x86_64 version.
- **Kernel:** the AOSP `android17-6.18` common kernel (GKI) with the linux-surface patches and a set
  of Surface vendor modules.
- **Graphics:** Mesa, using `crocus` for OpenGL ES and `hasvk` for Vulkan on the Surface Pro 3. The
  `iris` and `anv` drivers are used on the Surface Pro 4.
- **Root:** [KernelSU](https://github.com/tiann/KernelSU) is built into the kernel. Its manager app
  is installed on first boot.
- **App stores:** [F-Droid](https://f-droid.org) and [Aurora Store](https://f-droid.org/packages/com.aurora.store/) are built in.
  There are no Google Play services.
- **SELinux:** enforcing, with near complete rules. What's left to test with it is in
  [docs/deferred-tasks.md](docs/deferred-tasks.md#selinux-rules).
- **Image:** a raw `.img` that runs Android directly from a USB stick, with an installer for the
  internal drive.
- **Secure Boot:** optional, with your own key. It covers the boot loader, the kernel, the first start-up
  files and the boot options, but not Android's system partitions.
- **Updates:** installed tablets update over the network from a server you host, and go back to the old
  version if the new one doesn't start.

## Supported Devices

Each device's page lists its hardware, what works and any known issues.

| | [Surface Pro 3](docs/devices/surface-pro-3.md) | [Surface Pro 4](docs/devices/surface-pro-4.md) |
|---|:---:|:---:|
| Install to the internal drive | ✅ | ✅ |
| Updates over the network | ✅ | ✅ |
| Accelerated graphics and video playback | ✅ | ✅ |
| Multi-touch screen | ✅ | ✅ |
| Wi-Fi, Bluetooth pairing and Bluetooth audio | ✅ | ✅ |
| Speakers, microphone and headphones | ✅ | ✅ |
| Front and rear cameras | ✅ | ✅ |
| Auto-rotate and auto-brightness | ✅ | ✅ |
| Buttons and battery | ✅ | ✅ |
| Type Cover | ✅ | ❔ |
| Pen | ❔ | ❔ |
| Dock and HDMI/DisplayPort audio | ❔ | ❔ |
| Screen recording | ❌ | ❔ |
| Secure Boot | ✅ | ✅ |
| Suspend | ✅ | ✅ |

✅ working, ❌ not working, ❔ not tested yet. SurfaceLineage also runs from a USB stick without installing it.

Planned work is in [docs/deferred-tasks.md](docs/deferred-tasks.md).

## Repository layout

| Path | What |
|---|---|
| `boot/animation/` | Boot animation drawing and the messages it shows after an update, and the scripts that render them into the device tree |
| `android/patches/` | Patches to LineageOS source projects, in folders named after the project path |
| `config/target-usb.conf` | The only USB stick the scripts may write to |
| `device/microsoft/` | Android device tree. `surface-common/` holds the configuration, services, overlays and SELinux policy shared by all Surface models |
| `docs/` | A hardware page for each device, planned work, and the images used in this README |
| `graphics/mesa/` | Build container, configuration and patches for Mesa |
| `kernel/manifest.txt` | Pinned kernel, linux-surface and KernelSU versions |
| `kernel/patches/linux-surface/` | The linux-surface `patches/6.18` series, unchanged |
| `kernel/patches/surfacelineage/` | SurfaceLineage's own kernel patches |
| `kernel/devices/surfacelineage/` | Vendor module build: module list and kernel options |
| `camera/libcamera/` | Patches for libcamera, which runs the built-in cameras of the Surface Pro 4 |
| `touch/iptsd/` | Android build files for iptsd, and the service that starts it |
| `scripts/` | Sync, build, image, signing key, update, USB and test scripts |
| `keys/` | Your private signing keys, made by `scripts/make-keys.sh` and `scripts/make-secure-boot-key.sh`. Empty in the repository, and Git ignores what you put there. Set `KEYS_DIR` to keep them elsewhere |
| `out/` | Finished kernels, images and updates. Empty in the repository, and Git ignores what the scripts put there |

## Requirements

- A Debian or Ubuntu x86_64 host. The scripts download some packages with `apt-get download` without
  installing them.
- `git`, `git-lfs`, `curl`, `python3`, [`repo`](https://storage.googleapis.com/git-repo-downloads/repo)
  and Docker (for Mesa).
- `cpio`, `zstd`, `kmod`, `binutils`, `fdisk` and `dosfstools` for the images, and `wireless-regdb` for
  the Wi-Fi regulatory database.
- `openssl`, `rsync` and `python3-venv` for libcamera.
- QEMU with KVM, and OVMF, for the virtual machine tests.
- About 100 GB of free disk space for the kernel, plus space for the LineageOS source and build output.
- A full Android build peaks at about 43 GB of memory.

Sources and temporary files are kept next to this repository, and finished builds in its `out` folder. The
scripts create these folders:

| Folder | Contents | Override |
|---|---|---|
| `../kernel-src` | Kernel source | `KERNEL_SRC` |
| `../lineage` | LineageOS source and build output | `LINEAGE_DIR` |
| `out/ota` | Updates for installed tablets: the update zips and the list tablets read (`updates-signed.json`) | Folder name after the `lineage-ota.sh` options, `--dir` for `ota_channel.py` |
| `out/ota/usb` | Compressed USB images, if you make them there | |
| `out/kernel-<date>` | Finished kernels and their modules | `KERNEL_OUT` |
| `out/android` | The Android disk image, and the results of its virtual machine test | |
| `out/test-usb` | The kernel test image | `TEST_USB_OUT` |
| `out/logs` | Boot logs copied off a USB stick | |
| `../work` | Temporary files and downloads, with a folder for each step: `firmware`, `iptsd`, `libcamera`, `lineage-image`, `lineage-ota`, `mesa`, `qemu-test`, `secure-boot` and `test-usb`. Keep `test-usb` and `libcamera`: later builds use the tools in them | |

## Building

### 1. Kernel

```sh
scripts/kernel-sync.sh       # download the kernel source at the pinned version
scripts/kernel-apply.sh      # apply the linux-surface and SurfaceLineage patches and KernelSU
scripts/kernel-build.sh      # build the kernel and Surface modules into out/kernel-<date>/
scripts/kernel-test-usb.sh   # build the kernel test image
```

Run `kernel-test-usb.sh` at least once, even if you don't use its image: it also downloads the Marvell
firmware and mtools that the Android steps need. `lineage-stage-kernel.sh` downloads the
Skylake display and camera firmware from [linux-firmware](https://gitlab.com/kernel-firmware/linux-firmware).

### 2. Signing keys

Make your own signing keys once, before the first Android build. The name says who made the image, and
anyone who has the image can read it.

```sh
scripts/make-keys.sh <your-name>      # for example your GitHub name; needs openssl
```

This writes the keys to the `keys` folder. Git ignores everything you put there, so they are never pushed to
GitHub. To keep them somewhere else, set `KEYS_DIR` to that folder for all scripts. `lineage-build.sh`
signs Android and its apps with them, and `lineage-ota.sh` signs updates.

- **Keep them private.** The `.pk8` files have no password. Anyone who has them can make updates that your
  tablets accept.
- **Back up the folder** on another drive or computer. Deleting the repository folder, or running
  `git clean -x`, deletes the keys and everything in `out` too. A tablet only installs updates signed with
  the key its current system has. If you lose the keys, or make new ones, installed tablets have to be
  reinstalled from USB, which erases them.

For the same reason, a tablet with someone else's build can't take updates from yours: install yours from USB.

SurfaceLineage doesn't build without your own keys, or with Android's test keys: those are public, so anyone
can sign with them.

Make a Secure Boot key too, also once. Images and updates can't be made without it, even if you leave
Secure Boot off:

```sh
scripts/make-secure-boot-key.sh <your-name>
```

This adds `secureboot.key` (private) and `secureboot.crt` to the same folder. `lineage-image.sh` and
`lineage-ota.sh` sign the boot files with it. Keep it private and back it up like the others. If you replace
it, a tablet with Secure Boot on refuses updates signed with the new one: turn Secure Boot off, install the
update, then turn it on again and [accept the new key](#secure-boot).

### 3. Android

```sh
scripts/lineage-sync.sh           # download LineageOS 24.0
scripts/lineage-stage-kernel.sh   # copy the newest kernel, modules, firmware and device tree into it
scripts/mesa-build.sh             # build Mesa and copy it in
scripts/kernelsu-stage.sh         # download the KernelSU manager app and copy it in
scripts/app-stores-stage.sh       # download the F-Droid and Aurora Store apps and copy them in
scripts/iptsd-stage.sh            # download iptsd (multi-touch on the Surface Pro 4 and newer) and copy it in
scripts/libcamera-stage.sh        # download libcamera (built-in cameras on the Surface Pro 4) and copy it in
scripts/lineage-build.sh          # apply android/patches and build Android (userdebug)
scripts/lineage-image.sh          # create the disk image in out/android/ and print its path
```

For later builds, only repeat the steps whose inputs changed, then run `lineage-build.sh` and
`lineage-image.sh`. After a kernel rebuild, run `lineage-stage-kernel.sh` first. Edit the device tree in
this repository, not in the LineageOS tree: `lineage-build.sh` copies it over on every build.

Gboard is optional. It is Google's own app, so it isn't in this repository. To make it the default keyboard,
download the version named in `scripts/gboard-stage.sh` in a browser, and run
`scripts/gboard-stage.sh <gboard.apk>` before `lineage-build.sh`. Without it, the build has the standard
keyboard. Don't share images or updates that contain Gboard: it isn't licensed for redistribution.

`scripts/image-compress.sh` makes an optional `.img.xz` copy for sharing. balenaEtcher and Rufus write it to a
stick as it is; for `dd`, use `xz -dc <file>.img.xz | sudo dd of=/dev/<stick> bs=4M status=progress`. To offer it
next to the updates, give the output as well:

```sh
scripts/image-compress.sh out/android/surfacelineage.img out/ota/usb/surfacelineage-24.0-<build>.img.xz
```

### 4. USB stick

```sh
scripts/write-usb.sh <image>
```

This erases the stick. The script only writes to the stick named in `config/target-usb.conf`, checking
its ID, serial number and size, and then verifies what it wrote. To use a different stick, change that
file.

## Booting on a Surface

Turn Secure Boot off, or [set it up](#secure-boot), then hold Volume Down while pressing Power to boot from
the stick. Android starts straight away: the boot loader (systemd-boot) shows no menu. The stick has four
boot entries, and starts the normal one unless you change it:

| Entry | Use |
|---|---|
| `intel` | Normal start with Intel graphics |
| `safe` | Software rendering, for virtual machines and unsupported GPUs |
| `debug` | Intel graphics with a detailed kernel log |
| `permissive` | Normal start, but SELinux only logs what it would block |

These scripts are for a written stick, from the build computer:

```sh
scripts/usb-set-entry.sh <intel|safe|debug|permissive>  # choose which entry starts
scripts/usb-read-bootlog.sh                             # copy the boot logs off the stick
```

SELinux is enforcing. To make a stick image or an update that only logs what SELinux would block, set
`SURFACELINEAGE_SELINUX=permissive` when you run `scripts/lineage-image.sh` or `scripts/lineage-ota.sh`.
The `safe` and `debug` entries are always permissive.

Userdebug builds save logs of the last four starts. On a stick they are on its metadata partition, with
the first start's, as far as they fit. On an installed system they are in `/data/surfacelineage-bootlog`,
and a short log of the current and the previous start is in `/metadata/bootlog`. The full logs include
a detailed Bluetooth log and the Bluetooth packet log (`btsnoop_hci.log`, which opens in Wireshark).
Snapshots of the system's state are saved for the first hour of each start; the Android log is saved for
as long as the tablet is on.


### Secure Boot

Secure Boot is optional: with it off, everything works the same, and there is nothing to set up. With it on,
the tablet only starts boot files that are signed with your Secure Boot key and haven't been changed.

You need a keyboard for the key screens: a Type Cover, a USB keyboard or, on the Surface Pro 4, the on-screen
keyboard.

1. In the Surface's UEFI settings (hold Volume Up while pressing Power), turn Secure Boot on. Choose the
   option that allows Microsoft **and** third-party certificates.
2. The tablet shows **Verification failed: Security Violation**. Press Enter, then any key within 10 seconds.
   If you miss it, the message comes back.
3. Choose **Enroll key from disk**, then **SLBOOT**, then **surfacelineage.cer**. With the USB stick plugged
   in there can be two called SLBOOT; both have the certificate.
4. Choose **Continue**, then **Yes**, then **Reboot**.

The tablet remembers the key, for the internal drive and for sticks, and later updates signed with it start
without asking. If the tablet doesn't start, turn Secure Boot off again: nothing is lost.

**Settings > About tablet > Model** shows whether Secure Boot is on and whether the key is enrolled.

- **What starts:** the firmware starts [shim](https://github.com/rhboot/shim), which Microsoft has signed. Shim
  checks systemd-boot and `system.efi`, one signed file with the kernel, the first start-up files and the
  boot options.
- **What isn't covered:** Android's system partitions and root access. Shim also trusts Ubuntu's own key,
  because it is Ubuntu's build. Someone holding the tablet can turn Secure Boot off or accept another key, so
  set a UEFI password as well.
- The kernel test image isn't signed: turn Secure Boot off to use it.

### Installing to the internal drive

The live system on the stick includes an **Install SurfaceLineage** app (it only appears when running
from the stick). It erases the chosen internal drive, including Windows or any other operating
system on it, copies SurfaceLineage from the stick, lets the data partition use the rest of the
drive, installs the boot loader with a fallback copy, and adds both to the firmware's boot list:
"SurfaceLineage" first, then "SurfaceLineage (previous)". It is tested on the Surface Pro 3 and 4. Boot
entries of operating systems on that drive are removed; other drives' entries are kept. Android sets up
the data partition on the first start from the drive.

If Secure Boot is off, the last screen offers to set it up: tick the box, and **Restart** opens the UEFI
settings once, so you can turn it on. Then follow the steps under [Secure Boot](#secure-boot).

### Updating an installed tablet

An installed tablet can update itself over the network. SurfaceLineage has no update server: you build the
updates and share them from any web server.

```sh
scripts/lineage-build.sh             # build the newer version
scripts/lineage-ota.sh -c "Test camera support"     # make the update in out/ota, labelled unstable
scripts/ota_channel.py stable -c "Fix the camera"   # once it's tested, offer it to every tablet
```

`out/ota` then holds the update zip and `updates-signed.json`, the list the tablet reads. Share that folder,
not the whole repository, with a web server that supports range requests, such as nginx, Apache or Caddy
(Python's `http.server` doesn't). The Updater app is only in the build if you set the folder's web address
before building. To do that, create `config.local.mk` in `device/microsoft/surface-common/` with the line
below. Git ignores the file, so the address stays on your computer. Keep it for later builds too: an update
made without it removes the app.

```make
SURFACELINEAGE_UPDATE_ADDRESS := https://example.com/updates
```

The tablet checks that address once a day and after starting up, once it's connected, and shows a
notification when there is a new update; it installs when you tap it. **Check every** and **Check on boot**
in Settings > System > Updater > System update preferences change that.
To use a different address, change **Update address** in Settings > System > Updater > System update
preferences. An address set on the tablet always takes priority and never goes back to the default, even
after an update.

New updates are labelled **unstable**. Only tablets with **Unstable updates** turned on in the Updater's
System update preferences are offered them; it's off by default. Labelling an update **stable** offers it to
every tablet, without building it again. `scripts/ota_channel.py` alone lists the updates and their labels,
and `scripts/ota_channel.py stable|unstable <zip>` changes an older one. A tablet that already runs an
unstable version keeps it until it's offered a newer update.

The Updater shows each update's build number, such as `20261226-0652` (the date and time it was built, in
the build computer's time zone), and what's new in it. **View Change Log** shows the same for the version that is running, from a copy
on the tablet. **Channel** in the panel says whether that version is stable or unstable. Give a `-c` for each change:

- **Unstable:** what changed since the previous update, stable or unstable, tested or not.
- **Stable:** what changed since the last stable update, and only what is confirmed to work.
  `scripts/ota_channel.py stable` without `-c` lists the unstable changes to choose from. This change log
  replaces the update's unstable one, which is removed.

The folder keeps the newest 5 stable and 5 unstable updates. When a new update or a changed label makes
more than that, the oldest leave the list and their zips are deleted.

Every stable update has a USB image to go with it, in `out/ota/usb`: `<update name>.img.xz` and its
`.sha256`, to write to a stick for a new install. `scripts/lineage-ota.sh` makes the image with each update.
While the update is unstable, the image waits in `out/usb-pending`, which isn't shared. Labelling the update
stable moves its image into `out/ota/usb`, and labelling it unstable moves the image back. When an update is
deleted, its image is deleted too. An update without an image can only be labelled stable while the build
files in the tree are still its own, because the image is made from them then.

Updates are signed with your key, so a changed update, or one made by anyone else, is refused. Use `https://`
for anything outside your own network, so that nobody can see or block your updates.

The internal drive has room for two copies of the system. An update goes to the unused copy while you
keep using the tablet, and restarting tries it. If it crashes, or doesn't start fully within 5 minutes, the
tablet goes back to the old copy, undoes what the update changed in your data, and shows a notification
that the update failed. The restart screen and the boot animation say when an update is being finished or
undone; the logo before the animation can't.

Updates also bring the boot loader (shim and systemd-boot). If it differs from the one on the tablet, it is
installed with the update, before the restart. Each system copy only runs with the boot loader it came with:
if the new boot loader or the new system doesn't start, the tablet goes back to the old ones together. A
fallback boot loader is next in the firmware's boot list, in case the firmware can't start the first one.

## Time and time zone

The clock is set from the network (NTP), as on any Android device. Surface tablets have no phone
network or location source for Android's automatic time zone, so SurfaceLineage looks the zone up
from the tablet's public IP address over HTTPS (ipapi.co, or ipinfo.io if that fails) when it
connects, and about every 6 hours. The request sends nothing else. While a VPN is in use the zone
follows the VPN server. Choosing a time zone by hand in Settings stops the automatic lookup.

## Development defaults

While hardware support is being developed, images are built with development defaults, so nothing has
to be switched on again after every write:

- Developer options and adb debugging are switched on at every boot, once the setup wizard is finished.
  Android turns adb off when the tablet joins a Wi-Fi network, so it is switched back on each time.
- adb works over Wi-Fi on port 5555 (`adb connect <tablet-ip>:5555`) without pairing, for the build
  computer's key in `device/microsoft/surface-common/dev/adb_keys`. Other computers are refused.
- KernelSU gives the adb shell root without asking, from the first boot (the development defaults
  script installs KernelSU's `ksud` helper, which `su` needs, instead of waiting for the KernelSU app). The Shell entry is also written into KernelSU's saved list
  (`/data/adb/ksu/.allowlist`, format version 4), so the KernelSU app shows it as granted and `su`
  works from the second boot of a freshly written stick. If KernelSU changes that format the step is skipped.

While developing, `scripts/dev-push.sh` tries a changed file on a running tablet without a build: it
lays the file over the system file until the next restart (`scripts/dev-push.sh <ip> <file>
<path-on-tablet>`), or installs an app update (`scripts/dev-push.sh <ip> --apk <app.apk>`).

These are not safe for a release. Turn them off with `SURFACELINEAGE_DEV_DEFAULTS := false` in
`device/microsoft/surface-common/surface_common.mk`, and run `lineage-image.sh` with
`SURFACELINEAGE_DEV_DEFAULTS=false`.

## Testing

```sh
scripts/kernel-test-qemu.sh    # load every Surface module in a virtual machine and check for errors
scripts/lineage-test-qemu.sh   # boot the Android image in a virtual machine and report how far it gets
```

The virtual machine has no display the kernel can use, so the second test checks startup, not the
interface.

`scripts/kernel-test-usb.sh` builds `out/test-usb/surfacelineage-kernel-test.img`, which tests the kernel
on a Surface without Android. It shows a touch test pattern, plays a tone, scans for Wi-Fi and
Bluetooth, and checks the sensors, battery, input devices and dock. It writes its results to
`reports/<n>/` on the stick and powers off. It never writes to the internal drive.

## Adding a device

- Add a hardware page in `docs/devices/`.
- The built-in screen must always be a touchscreen in Android, never a mouse or touchpad. Add an input
  configuration (`.idc`) file for its digitiser in `device/microsoft/surface-common/input/`. The kernel
  test image records the ids and flags needed for it.
- Intel touch controllers (IPTS and ITHC) also need `iptsd`, which starts by itself where one is found. To
  change its settings on a tablet, put a `.conf` file in `/data/vendor/iptsd` (the options are in iptsd's
  [sample](https://github.com/linux-surface/iptsd/blob/master/etc/iptsd.conf)) and restart. Two more
  options in `[Contacts]` smooth slow touches: `PositionSmoothing` (0 is off, up to 0.95) and
  `PositionSmoothingSpeed` (the speed, in cm per frame, where smoothing ends). It logs to logcat as
  `iptsd`.

## Kernel patches

`kernel-apply.sh` applies the linux-surface series first. Parts of patches 0005, 0010, 0013 and 0016 do
not apply to the AOSP kernel and are expected to be rejected; `0100` supplies what is missing. The script
stops if anything else is rejected. It then applies SurfaceLineage's own patches:

| Patch | Why |
|---|---|
| `0100-surfacelineage-fixups.patch` | Adds the rejected linux-surface parts, fixes an uninitialised variable in the camera power driver (`int3472`), and keeps the linux-surface IOMMU options out of AOSP's pKVM hypervisor build |
| `0101-surfacelineage-kmi-symbol-list.patch` | Lists the kernel symbols the Surface modules use, so the kernel keeps exporting them |
| `0102-i915-gki-denied-symbols.patch` | Stops the Intel graphics driver using kernel functions that GKI modules may not call |
| `0103-gki-i915-core-deps.patch` | Builds the core kernel features the Intel graphics driver needs into the kernel |
| `0104-gki-x86-dmabuf-system-heap.patch` | Adds the memory heap Android's software video codecs need for playback and screen recording |
| `0105-ov8865-program-mode-on-stream-start.patch` | Fixes the Surface Pro 4's rear camera stopping after one picture when an app changes the picture size |
| `0106-ov5693-program-mode-on-stream-start.patch` | The same for the front camera |
| `0107-ipts-restart-after-sensor-reset.patch` | Starts the Intel touch sensor again after it has reset itself, and lets `surface_touch` restart one that has gone quiet |
| `0108-ipts-reconnect-after-failed-start.patch` | Makes a new connection to the Intel touch sensor when it can't be started, so a stuck answer doesn't leave the tablet without touch |
| `0109-ipts-send-messages-without-signals.patch` | Stops the Intel touch driver from hanging, and keeping the tablet awake, when Android goes to sleep while the sensor is being restarted |
| `0110-ipts-keep-touch-device-during-suspend.patch` | Keeps the Surface Pro 4's touchscreen in place during suspend, because Android takes its removal as a reason to wake up |
| `0111-mwifiex-scan-results-with-several-networks.patch` | Stops the Wi-Fi driver from crashing the tablet when a search with the screen off finds more than one network |
| `0112-i2c-hid-wake-after-interrupted-suspend.patch` | Wakes the Surface Pro 4's motion and light sensors when a suspend is called off halfway |
| `0113-surface-button-report-the-press-that-wakes.patch` | Turns the screen on with the same power button press that wakes the tablet from suspend |
| `0114-ipts-stop-the-sensor-before-suspend.patch` | Stops the Intel touch sensor before the tablet goes to sleep, so touch isn't lost afterwards |
| `0115-mwifiex-overlapping-host-sleep-cancels.patch` | Stops the Wi-Fi driver from refusing every suspend after two of its wake-up commands overlap |

After adding or changing kernel modules or options, run `scripts/kernel-update-kmi.sh`. It updates the
module list and symbol list and regenerates the patches from `0101` on. Then run
`scripts/kernel-build.sh` and `scripts/kernel-test-qemu.sh`.

## Credits and licences

- **[PrimusNZ](https://github.com/PrimusNZ)** started SurfaceLineage and directs it: setting the
  requirements, choosing between the design options, and deciding what goes into each build. PrimusNZ
  also provides the build machine and the tablets, tests builds on real Surface Pro 3 and Surface Pro 4
  hardware, and reports what doesn't work.
- **[Anthropic's Claude Code](https://claude.com/claude-code)**, running the Claude Opus model, did the
  heavy lifting: writing most of the project's code and documentation, and tracking down and fixing
  faults, under PrimusNZ's direction and testing.
- Kernel patches and `surface-6.18.config` are from the
  [linux-surface](https://github.com/linux-surface/linux-surface) project, licensed GPL-2.0.
  Thank you to the linux-surface contributors.
- Multi-touch and pen on Intel touch controllers come from linux-surface's
  [iptsd](https://github.com/linux-surface/iptsd), GPL-2.0-or-later.
- Built-in cameras (Intel IPU3) use [libcamera](https://libcamera.org), LGPL-2.1-or-later, with Android
  patches from [LineageOS for PCs](https://github.com/mateusseiboth/android_device_pc_x86_64), and
  [aospext](https://github.com/mateusseiboth/android_glodroid_aospext), Apache-2.0.
- The kernel is the [Android Common Kernel](https://android.googlesource.com/kernel/common), GPL-2.0.
- Secure Boot uses [shim](https://github.com/rhboot/shim) (BSD-2-Clause) in Ubuntu's build, and
  [systemd-boot](https://systemd.io) (LGPL-2.1-or-later), both downloaded when an image is made.
- Android is built from [LineageOS](https://github.com/LineageOS), graphics drivers from
  [Mesa](https://mesa3d.org), and root from [KernelSU](https://github.com/tiann/KernelSU), each under its
  own licence.
- The built-in app stores are [F-Droid](https://gitlab.com/fdroid/fdroidclient) and
  [Aurora Store](https://gitlab.com/AuroraOSS/AuroraStore), both GPL-3.0-or-later, included unmodified.

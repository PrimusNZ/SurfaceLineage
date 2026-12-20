# SurfaceLineage

SurfaceLineage (formerly SurfaceDroid) is [LineageOS](https://lineageos.org) 24.0 (Android 17) for
Microsoft Surface tablets, starting with the Surface Pro 3 and expanding to later models. It runs
the AOSP `android17-6.18` common kernel (GKI) with the
[linux-surface](https://github.com/linux-surface/linux-surface) patch set and a set of
Surface vendor modules, with the goal of full hardware support: fully accelerated
graphics, Wi-Fi, Bluetooth, touch screen and pen, sound, sensors and docks. It ships as a
live USB `.img` that boots straight into Android and includes a graphical installer, which
wipes the selected drive and installs SurfaceLineage using all of its space. Root is provided
by KernelSU, with its manager app as the root UI. It is built from the LineageOS sources with its
own Surface device tree; it is not based on BlissOS or other x86 Android forks.

Status (2026-12-20): the device tree was brought up on plain AOSP 17 QPR2 first (boots to the UI on
the Surface Pro 3 with GPU acceleration, touch and Bluetooth); it is being ported to LineageOS 24.0.
The Android side lives in `device/microsoft/{surface-common,sp3}` (product `lineage_sp3`); kernel-side names
(`kernel/devices/surfacedroid`, the KMI symbol list) still say "surfacedroid" and will be renamed later.

## Repository layout

| Path | What |
|---|---|
| `kernel/manifest.txt` | Kernel source pins: AOSP manifest branch, `common` commit, linux-surface commit |
| `kernel/patches/linux-surface/` | linux-surface `patches/6.18` series, unchanged |
| `kernel/patches/surfacedroid/` | SurfaceDroid kernel patches (fix-ups for applying linux-surface on AOSP, KMI symbol list) |
| `kernel/devices/surfacedroid/` | Kleaf mixed build (`BUILD.bazel`), linux-surface config, Surface Pro 3 fragment |
| `scripts/` | Sync, patch and build scripts |

## Building the kernel

You need about 100 GB of free disk space. Kleaf brings its own clang, rust and bazel, so
the host only needs `git`, `curl`, `python3` and
[`repo`](https://storage.googleapis.com/git-repo-downloads/repo).

The kernel source tree is kept outside this repository, in `../kernel-src` by default
(set `KERNEL_SRC` to change it).

```sh
scripts/kernel-sync.sh     # repo init/sync common-android17-6.18, check out the pinned common commit
scripts/kernel-apply.sh    # apply linux-surface + SurfaceDroid patches on branch surfacedroid-6.18,
                           # install devices/surfacedroid into the kernel tree
scripts/kernel-build.sh    # build the GKI, then the Surface vendor modules; dist goes to ../out/kernel-<date>/
```

Each script can be run again safely. `kernel-build.sh gki`, `kernel-build.sh surfacedroid` and
`kernel-build.sh abi-update` run one step at a time. `abi-update` refreshes the KMI symbol list
for the vendor modules.

Four linux-surface patch sets (0005, 0010, 0013, 0016) have rejected hunks on the AOSP 6.18 base,
because AOSP lacks some later stable context. `kernel-apply.sh` stops if any other hunk is rejected.

SurfaceDroid's own kernel patches (`kernel/patches/surfacedroid/`), applied in order, one commit each:

| Patch | Why |
|---|---|
| `0100-surfacedroid-fixups.patch` | Adds the hunks missing after the known linux-surface rejects, fixes an uninitialised `ret` in int3472 (rejected by `-Werror`), and keeps the linux-surface IOMMU switches out of AOSP's pKVM hypervisor build of `intel/iommu.c` |
| `0101-surfacedroid-kmi-symbol-list.patch` | KMI symbol list `gki/x86_64/symbols/surfacedroid` (symbols the vendor modules import), so the trimmed GKI keeps exporting them |
| `0102-i915-gki-denied-symbols.patch` | i915 may not import `kernel_write`, `__symbol_get` or `__symbol_put` as a GKI vendor module (`build/kernel/abi/symbols.deny`): fill shmem objects through a CPU mapping, and only look up `intel_ips` (Ironlake only) when it is enabled |
| `0103-gki-i915-core-deps.patch` | i915 selects `RELAY` and `VMAP_PFN`, which are core kernel code. `DRM_I915_GKI_CORE_DEPS` builds them into the GKI |

### Updating the KMI symbol list

After you add or change vendor modules:

```sh
cd ../kernel-src
tools/bazel run --notrim //devices/surfacedroid:surfacedroid_x86_64_abi_update_symbol_list
```

Then commit the change to `common/gki/x86_64/symbols/surfacedroid` and regenerate `0101` with
`git format-patch`. The update needs `--notrim`, because the trimmed GKI does not export the new
symbols yet.

### Output

`scripts/kernel-build.sh` copies the dist to `../out/kernel-<date>/`: `bzImage`, `boot.img`, `System.map`,
`vmlinux`, the GKI `.config` (`kernel_x86_64_dot_config`), the vendor `.config` (`surfacedroid_x86_64_dot_config`),
the vendor modules (`*.ko`, listed in `vendor_modules.list`/`.load`), and `system_dlkm` images holding the GKI modules.

## Testing the kernel

Two test stages run before there is any Android userspace:

```sh
scripts/kernel-test-qemu.sh   # boots the kernel in QEMU (q35, KVM, OVMF) and loads every vendor module
                              # against the GKI; fails on unknown symbols or version mismatches
scripts/kernel-test-usb.sh    # builds ../out/test-usb/surfacedroid-kernel-test.img for the Surface Pro 3
```

The USB image is a raw GPT disk image. Write it to a stick with `dd`, Rufus or balenaEtcher. Boot the SP3 from it
(Secure Boot off; hold Volume Down while pressing Power). systemd-boot starts the kernel with a busybox
initramfs, which loads all vendor modules and then tests the hardware:

- a colour test pattern on the panel (touch and drag on it with your fingers, and the pen if you have one, while it shows)
- a test tone
- Wi-Fi scan and Bluetooth discovery
- sensors, battery and AC, input devices, and the dock (USB Ethernet, DisplayPort)

It writes `reports/<n>/` (`report.txt`, `dmesg.txt`, `modules.txt`, `init.log`, evtest captures) back to the stick,
then powers off. It only mounts the stick's own partition and never writes to the internal SSD. The image
downloads its userspace tools and the Marvell 88W8897 firmware from Debian (nothing is installed on the build host).

## Credits and licences

- Kernel patches and `surface-6.18.config` are from the
  [linux-surface](https://github.com/linux-surface/linux-surface) project, licensed GPL-2.0.
  Thank you to the linux-surface contributors.
- The kernel is the [Android Common Kernel](https://android.googlesource.com/kernel/common), GPL-2.0.

# SurfaceDroid

SurfaceDroid is Android built from the latest AOSP (Android 17 QPR2) for Microsoft
Surface tablets, starting with the Surface Pro 3 and expanding to later models. It runs
the AOSP `android17-6.18` common kernel (GKI) with the
[linux-surface](https://github.com/linux-surface/linux-surface) patch set and a set of
Surface vendor modules, with the goal of full hardware support: fully accelerated
graphics, Wi-Fi, Bluetooth, touch screen and pen, sound, sensors and docks. It ships as a
live USB `.img` that boots straight into Android and includes a graphical installer, which
wipes the selected drive and installs SurfaceDroid using all of its space. Root is provided
by KernelSU, with its manager app as the root UI. SurfaceDroid is built from AOSP directly
and is not based on BlissOS or other x86 Android forks.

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
because AOSP lacks some later stable context. `0100-surfacedroid-fixups.patch` adds the
missing hunks and fixes an uninitialised variable in the int3472 driver, which AOSP's `-Werror`
rejects. `kernel-apply.sh` stops if any other hunk is rejected.

## Credits and licences

- Kernel patches and `surface-6.18.config` are from the
  [linux-surface](https://github.com/linux-surface/linux-surface) project, licensed GPL-2.0.
  Thank you to the linux-surface contributors.
- The kernel is the [Android Common Kernel](https://android.googlesource.com/kernel/common), GPL-2.0.

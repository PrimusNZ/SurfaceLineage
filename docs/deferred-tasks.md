# Deferred tasks

Work that is planned but postponed. Remove an item when it is done.

## Wi-Fi Direct (peer-to-peer Wi-Fi)
Wi-Fi Direct is off in Android (no Wi-Fi Direct feature or interface) and in wpa_supplicant
(`p2p_disabled=1` in its overlay config). The Marvell Wi-Fi driver cannot create a
separate Wi-Fi Direct interface, so wpa_supplicant would use the main Wi-Fi interface (mlan0) for it
and stop offering mlan0 as normal Wi-Fi. To bring it back, wpa_supplicant's Android interface code
needs to register mlan0 as both a normal Wi-Fi and a Wi-Fi Direct interface.

## Wi-Fi during suspend
The Marvell Wi-Fi driver fails to suspend, so a wake lock keeps the tablet awake (the screen still
turns off). Fix suspend and resume in the kernel driver, then remove the wake lock.

## SELinux enforcing
SELinux is permissive: it only logs what it would block. The rules cover what the Surface Pro 3 and
Surface Pro 4 logged in normal use, apart from a few harmless entries, and compile without exceptions
to Android's own limits. They also run on both, in permissive mode. Before switching to enforcing:
- Collect the log again on both models with these rules. Not covered yet: early start-up, installing an
  update, its first start and its fallback, a USB stick, screen recording, the pen, the Type Cover and
  the dock.
- Test running from the USB stick and installing to the internal drive. Those rules come from reading
  the scripts (`installer/installer.sh`, `init/surface-live-ram.sh`), not from a log.
- Make the installer ask Android whether the charger is connected (`power_ok`): with SELinux enforcing
  it can't read the battery's files, and would refuse to install.
- The fallback after a failed update restarts the tablet a minute later than now, because the boot
  control service may not ask init for the restart and restarts by itself instead.
- Check that a virtual machine and the USB stick start with SELinux enforcing before the installed
  system does.

## HDMI/DisplayPort audio and dock
Test sound over HDMI/DisplayPort, and the dock's Ethernet and display outputs.

## Smaller stick image
Reduce the size of the super and userdata partitions in the stick image (the installer gives an
installed system's userdata the whole drive).

## Surface Pro 4 support
Test the items that are still untested: see its [hardware page](devices/surface-pro-4.md).

## Screen recording
Screen recordings have choppy video and garbled sound. Recording at 1080x720 and a fix for the lost
microphone sound are in the code but untested. Test them, and fix what remains.

## Virtual machine boot test
`scripts/lineage-test-qemu.sh` can't show a full Android start: the virtual machine has no
graphics memory service the build can use, so the display service and Android keep restarting.
Give it a working graphics setup, and keep kernel messages off its console, so the test can
report `sys.boot_completed` before an image is written to a stick.

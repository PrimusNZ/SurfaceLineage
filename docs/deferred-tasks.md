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

## SELinux rules
SELinux is enforcing. The rules cover normal use, start-up and updates on the Surface Pro 3 and Surface
Pro 4. Still to test with it:
- Cancelling an update part-way, and going back after an update that doesn't start. Going back restarts
  the tablet about a minute later than with SELinux permissive, because the boot control service may
  not ask init for the restart and restarts by itself instead.
- A real USB stick, and installing from it with the Install SurfaceLineage app (a virtual machine
  passes both, without the app and its charger check).
- The Type Cover, the pen, the dock and Bluetooth audio.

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
